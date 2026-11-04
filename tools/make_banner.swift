// SPDX-License-Identifier: GPL-2.0
// Draws the README banner from the app icon. Usage:
//   swift tools/make_icon.swift build/AppIcon.iconset
//   swift tools/make_banner.swift build/AppIcon.iconset/icon_512x512@2x.png docs/banner.png
import AppKit

let W: CGFloat = 2400, H: CGFloat = 900

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current!.imageInterpolation = .high

NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: W, height: H), xRadius: 40, yRadius: 40).addClip()
NSGradient(starting: NSColor(srgbRed: 0.04, green: 0.07, blue: 0.13, alpha: 1),
           ending: NSColor(srgbRed: 0.07, green: 0.13, blue: 0.23, alpha: 1))!
    .draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: 20)

// A faint grid of dots
NSColor(white: 1, alpha: 0.07).setFill()
for x in stride(from: CGFloat(30), to: W, by: 60) {
    for y in stride(from: CGFloat(30), to: H, by: 60) {
        NSBezierPath(ovalIn: NSRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)).fill()
    }
}

// The logo, on a glow of its own blue
let logo = NSRect(x: 170, y: 170, width: 560, height: 560)
NSGradient(starting: NSColor(srgbRed: 0.24, green: 0.68, blue: 0.96, alpha: 0.5),
           ending: NSColor(srgbRed: 0.24, green: 0.68, blue: 0.96, alpha: 0))!
    .draw(fromCenter: NSPoint(x: logo.midX, y: logo.midY), radius: 0,
          toCenter: NSPoint(x: logo.midX, y: logo.midY), radius: 620, options: [])
NSImage(contentsOfFile: CommandLine.arguments[1])!.draw(in: logo)

func text(_ string: String, size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, y: CGFloat) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(white: 1, alpha: alpha),
    ]
    NSAttributedString(string: string, attributes: attributes).draw(at: NSPoint(x: 800, y: y))
}
text("MHelper", size: 230, weight: .semibold, alpha: 1, y: 400)
text("G-Helper for macOS", size: 84, weight: .medium, alpha: 0.95, y: 300)
text("Modes, fans, RGB and mice for ASUS laptops", size: 56, weight: .regular, alpha: 0.65, y: 205)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
