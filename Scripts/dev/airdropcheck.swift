import AppKit
for name in ["airdrop", "dot.radiowaves.left.and.right", "dot.radiowaves.up.forward", "wave.3.right.circle.fill"] {
    print(name, NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil)
}
let service = NSSharingService(named: .sendViaAirDrop)
print("service:", service != nil)
print("canPerform string:", service?.canPerform(withItems: ["hello" as NSString]) ?? false)
print("canPerform url:", service?.canPerform(withItems: [URL(string: "https://apple.com")! as NSURL]) ?? false)
print("canPerform file:", service?.canPerform(withItems: [URL(fileURLWithPath: "/etc/hosts") as NSURL]) ?? false)
for path in ["/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app", "/System/Library/CoreServices/Finder.app/Contents/Applications"] {
    print(path, FileManager.default.fileExists(atPath: path))
}
print(NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder.Open-AirDrop")?.path ?? "no Open-AirDrop bundle")
