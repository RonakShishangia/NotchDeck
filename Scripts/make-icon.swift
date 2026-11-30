// Renders the 1024×1024 app icon: an expanded notch with a now-playing card, on a dark squircle.
// Usage: swift Scripts/make-icon.swift <output.png>
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let pixels = 1024

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { fatalError("Could not allocate bitmap") }
rep.size = NSSize(width: pixels, height: pixels)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

// Squircle background (macOS icon grid: 824pt body inside 1024).
let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
NSGradient(colors: [color(0x3A4462), color(0x1B2133)])!.draw(in: body, angle: -90)
body.addClip()

// Menu bar strip.
color(0x4A5677).setFill()
NSRect(x: 100, y: 868, width: 824, height: 56).fill()

// Expanded notch (y-up coordinates).
let left: CGFloat = 172, right: CGFloat = 852, top: CGFloat = 924, bottom: CGFloat = 470
let ear: CGFloat = 34, corner: CGFloat = 96
let notch = NSBezierPath()
notch.move(to: NSPoint(x: left, y: top))
notch.curve(to: NSPoint(x: left + ear, y: top - ear), controlPoint1: NSPoint(x: left + ear * 0.6, y: top), controlPoint2: NSPoint(x: left + ear, y: top - ear * 0.4))
notch.line(to: NSPoint(x: left + ear, y: bottom + corner))
notch.curve(to: NSPoint(x: left + ear + corner, y: bottom), controlPoint1: NSPoint(x: left + ear, y: bottom + corner * 0.45), controlPoint2: NSPoint(x: left + ear + corner * 0.45, y: bottom))
notch.line(to: NSPoint(x: right - ear - corner, y: bottom))
notch.curve(to: NSPoint(x: right - ear, y: bottom + corner), controlPoint1: NSPoint(x: right - ear - corner * 0.45, y: bottom), controlPoint2: NSPoint(x: right - ear, y: bottom + corner * 0.45))
notch.line(to: NSPoint(x: right - ear, y: top - ear))
notch.curve(to: NSPoint(x: right, y: top), controlPoint1: NSPoint(x: right - ear, y: top - ear * 0.4), controlPoint2: NSPoint(x: right - ear * 0.6, y: top))
notch.close()

NSGraphicsContext.saveGraphicsState()
let glow = NSShadow()
glow.shadowColor = color(0xFF9F43, 0.45)
glow.shadowBlurRadius = 70
glow.shadowOffset = NSSize(width: 0, height: -10)
glow.set()
NSColor.black.setFill()
notch.fill()
NSGraphicsContext.restoreGraphicsState()

// Now-playing card inside the notch.
let artwork = NSBezierPath(roundedRect: NSRect(x: 252, y: 640, width: 170, height: 170), xRadius: 36, yRadius: 36)
color(0xE8743B).setFill()
artwork.fill()
NSGraphicsContext.saveGraphicsState()
artwork.addClip()
color(0xF6C177).setFill()
NSBezierPath(ovalIn: NSRect(x: 300, y: 720, width: 70, height: 70)).fill()
color(0x2E4A62).setFill()
NSRect(x: 252, y: 640, width: 170, height: 62).fill()
NSGraphicsContext.restoreGraphicsState()

color(0xFFFFFF, 0.92).setFill()
NSBezierPath(roundedRect: NSRect(x: 456, y: 760, width: 240, height: 30), xRadius: 15, yRadius: 15).fill()
color(0xFFFFFF, 0.42).setFill()
NSBezierPath(roundedRect: NSRect(x: 456, y: 712, width: 168, height: 24), xRadius: 12, yRadius: 12).fill()

// Equalizer bars.
color(0xFF9F43).setFill()
let heights: [CGFloat] = [64, 110, 84, 46]
for (index, height) in heights.enumerated() {
    let x = 700 + CGFloat(index) * 28
    NSBezierPath(roundedRect: NSRect(x: x, y: 700 - height / 2 + 40, width: 18, height: height), xRadius: 9, yRadius: 9).fill()
}

// Progress bar.
color(0xFFFFFF, 0.18).setFill()
NSBezierPath(roundedRect: NSRect(x: 252, y: 572, width: 560, height: 14), xRadius: 7, yRadius: 7).fill()
NSColor.white.setFill()
NSBezierPath(roundedRect: NSRect(x: 252, y: 572, width: 300, height: 14), xRadius: 7, yRadius: 7).fill()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("PNG encoding failed") }
try png.write(to: URL(fileURLWithPath: output))
print("Wrote \(output)")
