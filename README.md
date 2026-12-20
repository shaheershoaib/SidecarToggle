# Sidecar Toggle

A menu bar app that turns your iPad into a second display with one click or one keyboard shortcut, and brings it back after a dropped connection.

macOS can already do this from Control Center, but it has no keyboard shortcut, it doesn't reconnect after the connection drops, and it doesn't reconnect after a restart. Sidecar Toggle covers those gaps and nothing else.

## Install

1. Download `SidecarToggle.zip` from [Releases](../../releases) and unzip it.
2. Move **Sidecar Toggle** to your Applications folder and open it.
3. The first time, macOS may say it can't verify the app. Open **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to Sidecar Toggle. You only do this once.
4. Pick your iPad and click **Connect**. Leave "Open Sidecar Toggle at login" checked if you want it running all the time.

## Use

- **Click the iPad icon** in the menu bar, or press **Control-Option-Command-I**, to connect or disconnect.
- **Right-click the icon** for the menu: connection status, the iPad to use, **Keep Connected**, **Open at Login**, and Quit.
- The icon is dimmed while the iPad isn't connected.

If you can't see the icon, your menu bar is probably full (on MacBooks the notch hides icons that don't fit). Hide a few other menu bar icons, or just use the keyboard shortcut. Opening the app again from Applications shows a reminder of where it is.

## How reconnecting works

With **Keep Connected** on:

- If the connection drops after it has been up for a while, Sidecar Toggle reconnects once, as soon as your Mac is awake and unlocked.
- If that attempt fails, or the connection drops again within 2 minutes, it assumes the iPad was locked or turned off and stops. Click the icon to connect again. This keeps a sleeping iPad from setting off a stream of "Unable to Connect" alerts.
- If your iPad was connected when you shut down or restarted, it reconnects after you log in.

Disconnecting from the icon or the shortcut always stays disconnected until you connect again.

## Requirements and limits

- macOS 13 or later, on a Mac and iPad that support Sidecar, signed in to the same Apple Account, with Wi-Fi and Bluetooth on. So far it has only been tested on macOS 27.2 with an iPad Pro (M4).
- Sidecar Toggle uses Apple's private SidecarCore framework, the same one Control Center uses. That's why it can't be on the Mac App Store, and why a macOS update could break it. If that happens, please open an issue.
- It uses Apple's own Sidecar connection, so it can't make the connection itself faster or more stable. It makes connecting quicker and recovers from drops.

## Troubleshooting

Sidecar Toggle writes what it does to `~/Library/Logs/SidecarToggle.log`: every connect, disconnect, drop and error. Include the last few lines when you open an issue.

## Build from source

Requires Xcode or the Xcode command line tools.

```bash
./build.sh install
```

This builds a universal app (Apple silicon and Intel) into `build/`, copies it to `~/Applications`, and opens it. `./build.sh` alone builds `build/SidecarToggle.zip` for a release. To sign and notarize a release with your Developer ID, set `DEVELOPER_ID` and `NOTARY_PROFILE` as described at the top of `build.sh`.

## Uninstall

Quit Sidecar Toggle from its menu, then delete it from Applications. To remove its settings and log too:

```bash
defaults delete io.github.shaheershoaib.SidecarToggle; rm -f ~/Library/Logs/SidecarToggle.log
```

## License

MIT
