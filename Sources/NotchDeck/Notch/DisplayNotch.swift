import AppKit

/// Where the notch goes on one display: around the camera housing, or as a pill in the middle of the menu bar.
struct DisplayNotch: Equatable {
    var centerX: CGFloat
    var top: CGFloat
    /// The camera housing, or the pill, with its small "ears".
    var size: CGSize
    var hasHousing: Bool

    /// - Parameter housing: the camera housing's left edge, width and height, if the display has one.
    init(frame: CGRect, menuBarHeight: CGFloat, housing: (minX: CGFloat, width: CGFloat, height: CGFloat)?) {
        top = frame.maxY
        hasHousing = housing != nil
        centerX = housing.map { $0.minX + $0.width / 2 } ?? frame.midX
        // +12 for the 6pt concave "ears" on each side.
        size = CGSize(width: (housing?.width ?? 190).rounded() + 12, height: housing?.height ?? min(max(menuBarHeight, 24), 34))
    }

    @MainActor
    init(_ screen: NSScreen) {
        var housing: (minX: CGFloat, width: CGFloat, height: CGFloat)?
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            housing = (screen.frame.minX + left.width, screen.frame.width - left.width - right.width, screen.safeAreaInsets.top)
        }
        self.init(frame: screen.frame, menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY, housing: housing)
    }

    /// The area that opens the notch, for its size when closed.
    func hoverZone(closed: CGSize) -> CGRect {
        CGRect(x: centerX - closed.width / 2 - 2, y: top - closed.height - 3, width: closed.width + 4, height: closed.height + 6)
    }

    func windowFrame(size: CGSize) -> CGRect {
        CGRect(x: (centerX - size.width / 2).rounded(), y: top - size.height, width: size.width, height: size.height)
    }
}
