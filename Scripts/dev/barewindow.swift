import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let frame = NSRect(x: 335, y: 636, width: 800, height: 320)
let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
panel.isOpaque = false
panel.backgroundColor = .clear
panel.level = NSWindow.Level(rawValue: 27)
panel.setFrame(frame, display: true)
panel.orderFrontRegardless()
DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    let me = ProcessInfo.processInfo.processIdentifier
    for w in list where (w[kCGWindowOwnerPID as String] as? Int32) == me {
        print("bare window: layer", w[kCGWindowLayer as String] ?? "?", "bounds", (w[kCGWindowBounds as String] as? [String: Any]) ?? [:])
    }
    print("NSWindow frame:", panel.frame)
    exit(0)
}
app.run()
