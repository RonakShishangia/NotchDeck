import AppKit
// Usage: montage out.png in1.png in2.png ... (stacks images vertically)
let args = Array(CommandLine.arguments.dropFirst())
let out = args[0]
let images = args.dropFirst().compactMap { NSImage(contentsOfFile: $0) }
let width = images.map(\.size.width).max() ?? 1
let height = images.map(\.size.height).reduce(0, +)
let canvas = NSImage(size: NSSize(width: width, height: height))
canvas.lockFocus()
var y = height
for image in images { y -= image.size.height; image.draw(at: NSPoint(x: 0, y: y), from: .zero, operation: .copy, fraction: 1) }
canvas.unlockFocus()
let rep = NSBitmapImageRep(data: canvas.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
