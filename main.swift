// Sidecar Toggle: one click to use your iPad as a second display.
// The first launch asks which iPad to use. After that, left-click the menu bar icon
// (or press Control-Option-Command-I) to connect or disconnect; right-click for the menu.
// While "Keep Connected" is on, a dropped connection is retried once, after the Mac is
// awake and unlocked. If a connect fails, or a connection drops within 2 minutes (the iPad
// was locked or turned off), it stops retrying until you click, so a sleeping iPad doesn't
// produce a stream of "Unable to Connect" alerts.
// Uses Apple's private SidecarCore framework (selectors checked on macOS 27.2).
import AppKit
import Carbon.HIToolbox
import ServiceManagement

let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/SidecarToggle.log")

func logLine(_ msg: String) {
    let line = Data("\(ISO8601DateFormatter().string(from: Date())) \(msg)\n".utf8)
    if let h = try? FileHandle(forWritingTo: logURL) {
        h.seekToEndOfFile()
        h.write(line)
        try? h.close()
    } else {
        try? line.write(to: logURL)
    }
}

final class Sidecar {
    private let manager: NSObject

    init?() {
        guard dlopen("/System/Library/PrivateFrameworks/SidecarCore.framework/SidecarCore", RTLD_LAZY) != nil,
              let cls = NSClassFromString("SidecarDisplayManager") as? NSObject.Type,
              let m = cls.perform(NSSelectorFromString("sharedManager"))?.takeUnretainedValue() as? NSObject
        else { return nil }
        manager = m
    }

    var devices: [NSObject] { list("devices") }
    var connected: [NSObject] { list("connectedDevices") }

    static func name(_ d: NSObject) -> String {
        d.perform(NSSelectorFromString("name"))?.takeUnretainedValue() as? String ?? "iPad"
    }

    static func id(_ d: NSObject) -> String {
        (d.perform(NSSelectorFromString("identifier"))?.takeUnretainedValue() as? NSUUID)?.uuidString ?? name(d)
    }

    func connect(_ d: NSObject, done: @escaping (NSError?) -> Void) { call("connectToDevice:completion:", d, done) }
    func disconnect(_ d: NSObject, done: @escaping (NSError?) -> Void) { call("disconnectFromDevice:completion:", d, done) }

    private func list(_ sel: String) -> [NSObject] {
        manager.perform(NSSelectorFromString(sel))?.takeUnretainedValue() as? [NSObject] ?? []
    }

    private func call(_ sel: String, _ d: NSObject, _ done: @escaping (NSError?) -> Void) {
        let block: @convention(block) (NSError?) -> Void = { e in DispatchQueue.main.async { done(e) } }
        manager.perform(NSSelectorFromString(sel), with: d, with: block)
    }
}

final class App: NSObject, NSApplicationDelegate {
    let sidecar: Sidecar
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let prefs = UserDefaults.standard
    var busySince: Date?
    var nextAttempt = Date.distantPast
    var connectedAt: Date?
    var wasConnected: Bool?
    var lastError: String?
    var hotKey: EventHotKeyRef?

    init(sidecar: Sidecar) { self.sidecar = sidecar }

    // Both default to true so the app connects as soon as an iPad has been chosen.
    var wantConnected: Bool {
        get { prefs.object(forKey: "wantConnected") as? Bool ?? true }
        set { prefs.set(newValue, forKey: "wantConnected") }
    }
    var keepConnected: Bool {
        get { prefs.object(forKey: "keepConnected") as? Bool ?? true }
        set { prefs.set(newValue, forKey: "keepConnected") }
    }

    // The chosen iPad, saved by its Sidecar identifier. Nil until the first-run picker.
    var deviceID: String? { prefs.string(forKey: "deviceID") }
    var deviceName: String { prefs.string(forKey: "deviceName") ?? "Your iPad" }
    var chosen: NSObject? { sidecar.devices.first { Sidecar.id($0) == deviceID } }

    var screenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        item.button?.image = NSImage(systemSymbolName: "ipad.landscape", accessibilityDescription: "Sidecar")
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        registerHotKey()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            logLine("Mac woke")
            self?.nextAttempt = Date().addingTimeInterval(5) // let Wi-Fi and Bluetooth come back first
        }
        Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.tick() }
        logLine("started")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            let w = self.item.button?.window
            logLine("menu bar icon frame=\(w?.frame ?? .zero) onscreen=\(w?.occlusionState.contains(.visible) ?? false)")
        }
        if deviceID == nil { DispatchQueue.main.async { self.welcome() } }
        tick()
    }

    // Opening the app again while it runs (say, from Applications) explains where it lives.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        logLine("opened again")
        if deviceID == nil { welcome(); return false }
        let a = NSAlert()
        a.messageText = "Sidecar Toggle is running"
        a.informativeText = "Click the iPad icon in the menu bar, or press Control-Option-Command-I, to connect or disconnect. Right-click the icon for settings.\n\nIf you can't see the icon, your menu bar is probably full. Hiding a few other menu bar icons makes room."
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
        return false
    }

    func welcome() {
        let all = sidecar.devices
        let a = NSAlert()
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
        for d in all { popup.menu?.addItem(withTitle: Sidecar.name(d), action: nil, keyEquivalent: "") }
        if all.isEmpty {
            a.messageText = "No iPad found"
            a.informativeText = "Wake your iPad and keep it nearby. It needs to be signed in to the same Apple Account as this Mac, with Wi-Fi and Bluetooth on."
            a.addButton(withTitle: "Try Again")
        } else {
            a.messageText = all.count == 1 ? "Use \(Sidecar.name(all[0])) as a second display?" : "Which iPad do you want to use?"
            a.informativeText = "From now on, click the iPad icon in the menu bar or press Control-Option-Command-I to connect or disconnect. Right-click the icon for settings."
            if all.count > 1 { a.accessoryView = popup }
            a.addButton(withTitle: "Connect")
            a.showsSuppressionButton = true
            a.suppressionButton?.title = "Open Sidecar Toggle at login"
            a.suppressionButton?.state = .on
        }
        a.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        logLine(all.isEmpty ? "setup: no iPad found" : "setup: showing \(all.count) iPad(s)")
        guard a.runModal() == .alertFirstButtonReturn else { return logLine("setup: later") }
        if all.isEmpty { return welcome() }
        if a.suppressionButton?.state == .on { setLogin(true) }
        choose(all[all.count > 1 ? popup.indexOfSelectedItem : 0])
    }

    func choose(_ d: NSObject) {
        prefs.set(Sidecar.id(d), forKey: "deviceID")
        prefs.set(Sidecar.name(d), forKey: "deviceName")
        logLine("chose \(Sidecar.name(d))")
        wantConnected = true
        lastError = nil
        if let cur = sidecar.connected.first {
            guard Sidecar.id(cur) != Sidecar.id(d) else { return refresh() }
            connectedAt = nil // switching iPads is not a drop; tick() connects the new one
            run("disconnect", cur) { self.sidecar.disconnect(cur, done: $0) }
        } else {
            connect()
        }
    }

    @objc func chooseItem(_ sender: NSMenuItem) {
        if let d = sender.representedObject as? NSObject { choose(d) }
    }

    @objc func clicked() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true {
            item.menu = menu()
            item.button?.performClick(nil)
            item.menu = nil
        } else {
            toggle()
        }
    }

    @objc func toggle() {
        if let d = sidecar.connected.first {
            wantConnected = false
            run("disconnect", d) { self.sidecar.disconnect(d, done: $0) }
        } else if deviceID == nil {
            welcome()
        } else {
            wantConnected = true
            connect()
        }
    }

    @objc func toggleKeep() { keepConnected.toggle() }

    @objc func toggleLogin() { setLogin(SMAppService.mainApp.status != .enabled) }

    func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            logLine("open at login \(on ? "on" : "off")")
        } catch {
            logLine("open at login \(on ? "on" : "off") failed: \(error.localizedDescription)")
        }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func connect() {
        guard busySince == nil else { return }
        guard let d = chosen else {
            lastError = "\(deviceName) isn't nearby"
            nextAttempt = Date().addingTimeInterval(5)
            return refresh()
        }
        run("connect", d) { self.sidecar.connect(d, done: $0) }
    }

    func run(_ what: String, _ d: NSObject, _ op: (@escaping (NSError?) -> Void) -> Void) {
        busySince = Date()
        logLine("\(what) \(Sidecar.name(d))")
        refresh()
        op { e in
            self.busySince = nil
            if let e {
                self.lastError = e.localizedDescription
                logLine("\(what) failed: \(e.domain) \(e.code) \(e.localizedDescription)")
                if what == "connect" {
                    self.wantConnected = false
                    logLine("not reconnecting until you click")
                }
            } else {
                self.lastError = nil
                logLine("\(what) ok")
            }
            self.refresh()
        }
    }

    func tick() {
        let connected = !sidecar.connected.isEmpty
        if connected != wasConnected {
            if wasConnected != nil { logLine(connected ? "display connected" : "display disconnected") }
            if connected {
                wantConnected = true
                connectedAt = Date()
            } else if wantConnected, let t = connectedAt, Date().timeIntervalSince(t) < 120 {
                wantConnected = false
                logLine("dropped within 2 min of connecting; not reconnecting until you click")
            }
            wasConnected = connected
        }
        if let s = busySince, Date().timeIntervalSince(s) > 45 {
            busySince = nil
            logLine("no answer from Sidecar after 45 s")
        }
        if !connected && wantConnected && keepConnected && deviceID != nil && busySince == nil
            && Date() >= nextAttempt && !screenLocked {
            connect()
        }
        refresh()
    }

    func refresh() {
        let connected = !sidecar.connected.isEmpty
        item.button?.appearsDisabled = !connected
        item.button?.toolTip = busySince != nil ? "Sidecar: working…"
            : connected ? "Sidecar: connected" : "Sidecar: off" + (lastError.map { " (\($0))" } ?? "")
    }

    func menu() -> NSMenu {
        let m = NSMenu()
        let current = sidecar.connected.first
        m.addItem(withTitle: current.map { "Connected to \(Sidecar.name($0))" }
                  ?? (busySince != nil ? "Connecting…" : deviceID == nil ? "No iPad chosen" : "Not connected"),
                  action: nil, keyEquivalent: "")
        if current == nil, deviceID != nil, let e = lastError { m.addItem(withTitle: e, action: nil, keyEquivalent: "") }
        let t = m.addItem(withTitle: current == nil ? "Connect" : "Disconnect", action: #selector(toggle), keyEquivalent: "i")
        t.keyEquivalentModifierMask = [.control, .option, .command]
        t.target = self

        let pick = NSMenu()
        let all = sidecar.devices
        for d in all {
            let i = pick.addItem(withTitle: Sidecar.name(d), action: #selector(chooseItem), keyEquivalent: "")
            i.target = self
            i.representedObject = d
            i.state = Sidecar.id(d) == deviceID ? .on : .off
        }
        if deviceID != nil, !all.contains(where: { Sidecar.id($0) == deviceID }) {
            pick.addItem(withTitle: "\(deviceName) (not nearby)", action: nil, keyEquivalent: "").state = .on
        }
        if pick.items.isEmpty { pick.addItem(withTitle: "No iPad nearby", action: nil, keyEquivalent: "") }
        m.addItem(withTitle: "iPad", action: nil, keyEquivalent: "").submenu = pick

        let k = m.addItem(withTitle: "Keep Connected", action: #selector(toggleKeep), keyEquivalent: "")
        k.target = self
        k.state = keepConnected ? .on : .off
        let l = m.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        l.target = self
        l.state = SMAppService.mainApp.status == .enabled ? .on : .off
        m.addItem(.separator())
        m.addItem(withTitle: "Quit Sidecar Toggle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return m
    }

    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, ctx in
            Unmanaged<App>.fromOpaque(ctx!).takeUnretainedValue().toggle()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_I), UInt32(cmdKey | optionKey | controlKey),
                                         EventHotKeyID(signature: 0x5343_4152, id: 1),
                                         GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { logLine("hotkey Control-Option-Command-I unavailable (\(status))") }
    }
}

let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
    .filter { $0.processIdentifier != getpid() }
if !others.isEmpty { exit(0) }
let app = NSApplication.shared
guard let sidecar = Sidecar() else {
    logLine("SidecarCore not available")
    let a = NSAlert()
    a.messageText = "Sidecar isn't available on this Mac"
    a.informativeText = "Sidecar Toggle needs a Mac that supports Sidecar (macOS 13 or later)."
    a.runModal()
    exit(1)
}
let delegate = App(sidecar: sidecar)
app.delegate = delegate
app.run()
