// Draws the app icon: a Mac and an iPad side by side, with one window spanning both screens.
// Usage: icon <output.iconset>   (build.sh turns the iconset into AppIcon.icns)
// Drawn on Apple's 1024 pt macOS icon grid: an 824 pt rounded square with a soft shadow.
import CoreGraphics
import Foundation
import ImageIO

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// Superellipse close to the macOS icon shape.
func squircle(_ c: CGPoint, _ r: CGFloat) -> CGPath {
    let p = CGMutablePath()
    for i in 0...720 {
        let t = Double(i) * .pi / 360, n = 5.0
        let x = c.x + r * CGFloat(copysign(pow(abs(cos(t)), 2 / n), cos(t)))
        let y = c.y + r * CGFloat(copysign(pow(abs(sin(t)), 2 / n), sin(t)))
        i == 0 ? p.move(to: CGPoint(x: x, y: y)) : p.addLine(to: CGPoint(x: x, y: y))
    }
    p.closeSubpath()
    return p
}

func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
}

func fill(_ ctx: CGContext, _ path: CGPath, _ top: CGColor, _ bottom: CGColor) {
    let box = path.boundingBox
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(g, start: CGPoint(x: box.midX, y: box.maxY), end: CGPoint(x: box.midX, y: box.minY), options: [])
    ctx.restoreGState()
}

func draw(_ ctx: CGContext) {
    // Body with drop shadow.
    let body = squircle(CGPoint(x: 512, y: 512), 412)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0x000000, 0.35))
    ctx.addPath(body)
    ctx.setFillColor(rgb(0x3A3FD0))
    ctx.fillPath()
    ctx.restoreGState()
    fill(ctx, body, rgb(0x6A8CFF), rgb(0x2E2A9E))

    // Devices cast a soft shadow on the body.
    let macFrame = rounded(176, 384, 432, 292, 28)
    let macBase = rounded(146, 342, 492, 30, 15)
    let ipadFrame = rounded(654, 342, 224, 334, 36)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: rgb(0x0B0B3A, 0.45))
    for p in [macFrame, macBase, ipadFrame] { ctx.addPath(p) }
    ctx.setFillColor(rgb(0xFFFFFF))
    ctx.fillPath()
    ctx.restoreGState()
    for p in [macFrame, macBase, ipadFrame] { fill(ctx, p, rgb(0xFFFFFF), rgb(0xDDE3F5)) }

    // Screens, each showing its part of one window that spans both displays.
    for screen in [rounded(194, 402, 396, 256, 12), rounded(668, 356, 196, 306, 22)] {
        fill(ctx, screen, rgb(0x23286E), rgb(0x161A4A))
        ctx.saveGState()
        ctx.addPath(screen)
        ctx.clip()
        fill(ctx, rounded(420, 460, 400, 150, 18), rgb(0x6FF0FF), rgb(0x2F9BFF))
        ctx.setFillColor(rgb(0xFFFFFF, 0.55))
        ctx.addPath(rounded(438, 584, 364, 12, 6))
        ctx.fillPath()
        ctx.restoreGState()
    }
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    draw(ctx)
    let dest = CGImageDestinationCreateWithURL(out.appendingPathComponent("icon_\(name).png") as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
}
