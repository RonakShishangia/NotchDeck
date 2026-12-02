import AppKit
import Combine

/// One on-screen window as the window server reports it: its owner, level and frame. Window titles aren't read, so
/// this needs no Screen Recording permission.
struct ScreenWindow: Equatable {
    var ownerPID: pid_t
    var layer: Int
    /// Global display coordinates, with the origin at the top left of the main display (as `CGDisplayBounds`).
    var bounds: CGRect

    /// The visible windows on the current Space, front to back.
    static func onScreen() -> [ScreenWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                let layer = info[kCGWindowLayer as String] as? Int,
                let boundsInfo = info[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsInfo),
                (info[kCGWindowAlpha as String] as? Double ?? 1) > 0
            else { return nil }
            return ScreenWindow(ownerPID: pid, layer: layer, bounds: bounds)
        }
    }
}

/// Works out which apps are in full screen on a display, from the windows on screen.
///
/// macOS has no public API for another app's full-screen state, so this relies on what a full-screen Space looks
/// like: only the full-screen app's windows (or the two apps' in Split View) are on screen, and they fill the
/// display below the menu bar. On a regular desktop, other apps' windows are on screen as well, even when a
/// maximized window hides them. Apps with their own full-screen mode, like some games and players, cover the menu
/// bar instead.
enum FullScreenDetector {
    /// Smaller windows are tooltips, status bubbles and toolbar strips. They don't count.
    static let minimumSide: CGFloat = 64
    /// Slack for rounding in window frames.
    static let tolerance: CGFloat = 4

    /// - Parameters:
    ///   - display: the display's bounds, in the same coordinates as the windows.
    ///   - topInset: the menu bar's height, or the camera housing's on a display with a notch. Full-screen apps on
    ///     a display with a notch start below it.
    ///   - frontmostPID: the app in front.
    ///   - ownPID: NotchDeck's own process, whose windows are ignored.
    /// - Returns: the processes of the apps filling the display, or an empty set.
    static func fullScreenApps(
        windows: [ScreenWindow], display: CGRect, topInset: CGFloat, frontmostPID: pid_t?, ownPID: pid_t
    ) -> Set<pid_t> {
        // Each window clipped to the display, ignoring other displays and NotchDeck itself.
        let onDisplay: [ScreenWindow] = windows.compactMap { window in
            guard window.ownerPID != ownPID else { return nil }
            let visible = window.bounds.intersection(display)
            guard !visible.isNull, visible.width >= minimumSide, visible.height >= minimumSide else { return nil }
            return ScreenWindow(ownerPID: window.ownerPID, layer: window.layer, bounds: visible)
        }

        // An app's own full-screen mode: the app in front covers the whole display, menu bar included.
        if let front = frontmostPID, front != ownPID,
            onDisplay.contains(where: { $0.ownerPID == front && $0.layer >= 0 && fills($0.bounds, display, top: display.minY) })
        {
            return [front]
        }

        // A full-screen Space: at most two apps (Split View), each as tall as the display below the menu bar,
        // together as wide as the display.
        let apps = Dictionary(grouping: onDisplay.filter { $0.layer == 0 }, by: \.ownerPID)
            .mapValues { $0.map(\.bounds).reduce(CGRect.null) { $0.union($1) } }
        guard (1...2).contains(apps.count) else { return [] }
        let top = display.minY + topInset
        let everyAppIsFullHeight = apps.values.allSatisfy { $0.minY <= top + tolerance && $0.maxY >= display.maxY - tolerance }
        let together = apps.values.reduce(CGRect.null) { $0.union($1) }
        guard everyAppIsFullHeight, fills(together, display, top: top) else { return [] }
        return Set(apps.keys)
    }

    private static func fills(_ rect: CGRect, _ display: CGRect, top: CGFloat) -> Bool {
        rect.minX <= display.minX + tolerance && rect.maxX >= display.maxX - tolerance
            && rect.minY <= top + tolerance && rect.maxY >= display.maxY - tolerance
    }
}

/// Publishes which apps are in full screen on the notch's display, so the closed notch can leave out their own
/// playback while you watch it.
///
/// It reads the window list only when that can change: when the Space, the app in front or the displays change.
/// Nothing runs in between.
@MainActor
final class FullScreenMonitor: ObservableObject {
    /// Bundle IDs of the apps in full screen on the notch's display. Empty on a regular desktop.
    @Published private(set) var bundleIDs: Set<String> = []

    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var followUps: [DispatchWorkItem] = []

    func start() {
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let events: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.activeSpaceDidChangeNotification),
            (workspace, NSWorkspace.didActivateApplicationNotification),
            (workspace, NSWorkspace.didTerminateApplicationNotification),
            (NotificationCenter.default, NSApplication.didChangeScreenParametersNotification),
        ]
        for (center, name) in events {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshSoon() }
            }
            observers.append((center, token))
        }
        refresh()
    }

    func stop() {
        observers.forEach { $0.center.removeObserver($0.token) }
        observers.removeAll()
        followUps.forEach { $0.cancel() }
        followUps.removeAll()
    }

    /// Checks now, then again once the Space animation has settled and the windows have their final frames.
    private func refreshSoon() {
        followUps.forEach { $0.cancel() }
        refresh()
        followUps = [0.4, 1.2].map { delay in
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.refresh() } }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }

    func refresh() {
        var found: Set<String> = []
        if let screen = NSScreen.notchHost, let displayID = screen.displayID {
            let pids = FullScreenDetector.fullScreenApps(
                windows: ScreenWindow.onScreen(),
                display: CGDisplayBounds(displayID),
                topInset: max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY),
                frontmostPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                ownPID: ProcessInfo.processInfo.processIdentifier
            )
            found = Set(pids.compactMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier })
        }
        guard found != bundleIDs else { return }
        bundleIDs = found
        Log.notch.debug("Full screen on the notch's display: \(found.sorted().joined(separator: ", "), privacy: .public)")
    }
}

extension NSScreen {
    /// The display the notch panel lives on: the one with a camera housing, else the main display.
    static var notchHost: NSScreen? {
        screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? main ?? screens.first
    }

    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
