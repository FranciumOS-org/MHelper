// SPDX-License-Identifier: GPL-2.0
// Draws the app icon: a white rounded M on blue. Usage:
//   swift tools/make_icon.swift AppIcon.iconset && iconutil -c icns AppIcon.iconset
import AppKit

let radius: CGFloat = 185   // of 1024; Apple's icon grid leaves a 100 margin around it

func draw(pixels: Int, to path: String) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.imageInterpolation = .high
    let scale = CGFloat(pixels) / 1024
    NSAffineTransform(transform: AffineTransform(scale: scale)).concat()

    NSColor(srgbRed: 0.24, green: 0.68, blue: 0.96, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                 xRadius: radius, yRadius: radius).fill()

    let m = NSBezierPath()
    m.move(to: NSPoint(x: 302, y: 322))
    m.line(to: NSPoint(x: 302, y: 702))
    m.line(to: NSPoint(x: 512, y: 452))
    m.line(to: NSPoint(x: 722, y: 702))
    m.line(to: NSPoint(x: 722, y: 322))
    m.lineWidth = 74
    m.lineCapStyle = .round
    m.lineJoinStyle = .round
    NSColor.white.setStroke()
    m.stroke()

    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let out = CommandLine.arguments[1]
try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    draw(pixels: size, to: "\(out)/icon_\(size)x\(size).png")
    draw(pixels: size * 2, to: "\(out)/icon_\(size)x\(size)@2x.png")
}
