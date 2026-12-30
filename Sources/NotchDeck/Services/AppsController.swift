import AppKit

struct RunningApp: Identifiable, Equatable {
    let id: pid_t
    let name: String
    let icon: NSImage?
    let bundleURL: URL?
    let isActive: Bool
    let isHidden: Bool
    let app: NSRunningApplication

    static func == (lhs: RunningApp, rhs: RunningApp) -> Bool {
        lhs.id == rhs.id && lhs.isActive == rhs.isActive && lhs.isHidden == rhs.isHidden
    }
}

/// Running apps (switch, hide, quit) and a user-editable row of pinned launchers.
@MainActor
final class AppsController: ObservableObject {
    @Published private(set) var running: [RunningApp] = []
    @Published private(set) var favorites: [URL] = []

    private var observers: [NSObjectProtocol] = []
    private let favoritesKey = "pinnedApps"
    private let defaultFavorites = [
        "com.apple.finder",
        "com.apple.Safari",
        "com.apple.iCal",
        "com.apple.Music",
        "com.apple.Notes",
        "com.apple.Terminal",
        "com.apple.systempreferences",
    ]

    init() {
        loadFavorites()
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
        ]
        for name in names {
            observers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.refresh() }
                })
        }
    }

    func refresh() {
        let ownID = Bundle.main.bundleIdentifier
        running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != ownID }
            .map {
                RunningApp(
                    id: $0.processIdentifier,
                    name: $0.localizedName ?? String(localized: "App"),
                    icon: $0.icon,
                    bundleURL: $0.bundleURL,
                    isActive: $0.isActive,
                    isHidden: $0.isHidden,
                    app: $0
                )
            }
    }

    // MARK: - Running apps

    func activate(_ item: RunningApp) {
        item.app.unhide()
        NSApp.yieldActivation(to: item.app)
        item.app.activate()
        // Re-opening behaves like a Dock click: brings windows forward, or opens one if there are none.
        if let url = item.bundleURL { launch(url) }
    }

    func hide(_ item: RunningApp) {
        item.app.hide()
    }

    func quit(_ item: RunningApp) {
        item.app.terminate()
    }

    func forceQuit(_ item: RunningApp) {
        item.app.forceTerminate()
    }

    func reveal(_ item: RunningApp) {
        guard let url = item.bundleURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func hideOthers() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        for item in running where item.app != frontmost {
            item.app.hide()
        }
    }

    // MARK: - Pinned apps

    func launch(_ url: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    func isRunning(_ url: URL) -> Bool {
        running.contains { $0.bundleURL?.standardizedFileURL == url.standardizedFileURL }
    }

    func isPinned(_ item: RunningApp) -> Bool {
        guard let url = item.bundleURL?.standardizedFileURL else { return false }
        return favorites.contains { $0.standardizedFileURL == url }
    }

    func togglePin(_ item: RunningApp) {
        guard let url = item.bundleURL else { return }
        if isPinned(item) { unpin(url) } else { pin([url]) }
    }

    func pin(_ urls: [URL]) {
        for url in urls where url.pathExtension == "app" {
            let standardized = url.standardizedFileURL
            if !favorites.contains(where: { $0.standardizedFileURL == standardized }) {
                favorites.append(standardized)
            }
        }
        saveFavorites()
    }

    func unpin(_ url: URL) {
        favorites.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        saveFavorites()
    }

    private func loadFavorites() {
        if let paths = UserDefaults.standard.stringArray(forKey: favoritesKey) {
            favorites = paths.map { URL(fileURLWithPath: $0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        } else {
            favorites = defaultFavorites.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        }
    }

    private func saveFavorites() {
        UserDefaults.standard.set(favorites.map(\.path), forKey: favoritesKey)
    }
}
