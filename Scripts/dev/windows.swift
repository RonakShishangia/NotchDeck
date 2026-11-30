import AppKit
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list where (w[kCGWindowOwnerName as String] as? String) == "NotchDeck" {
    print("layer:", w[kCGWindowLayer as String] ?? "?", "bounds:", w[kCGWindowBounds as String] ?? "?", "alpha:", w[kCGWindowAlpha as String] ?? "?")
}
for s in NSScreen.screens {
    print("screen:", s.localizedName, s.frame, "safeTop:", s.safeAreaInsets.top, "left:", s.auxiliaryTopLeftArea ?? .zero, "right:", s.auxiliaryTopRightArea ?? .zero)
}
