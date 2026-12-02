import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case home, apps, camera, shelf, airdrop, clipboard, tools

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Home"
        case .apps: "Apps"
        case .camera: "Mirror"
        case .shelf: "Shelf"
        case .airdrop: "AirDrop"
        case .clipboard: "Clipboard"
        case .tools: "Tools"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .apps: "square.grid.2x2.fill"
        case .camera: "camera.fill"
        case .shelf: "tray.full.fill"
        case .airdrop: "dot.radiowaves.up.forward"
        case .clipboard: "doc.on.clipboard.fill"
        case .tools: "slider.horizontal.3"
        }
    }
}

/// What the collapsed notch shows on either side of the camera housing.
enum LiveActivity: Equatable {
    case none, media, timer

    /// The app whose playback the tile shows: Music, Spotify or another app playing sound.
    struct Playback: Equatable {
        var bundleID: String
        var isPlaying: Bool
    }

    /// Picks the closed notch's activity. A running timer wins over playback.
    ///
    /// An app's own playback isn't shown while that app is in full screen, for example a video in a full-screen
    /// browser: it would only repeat what's already on screen. Everything else still shows, including music from
    /// another app.
    static func resolve(playback: Playback?, timerRunning: Bool, enabled: Bool, fullScreenApps: Set<String>) -> LiveActivity {
        guard enabled else { return .none }
        if timerRunning { return .timer }
        if let playback, playback.isPlaying, !fullScreenApps.contains(playback.bundleID) { return .media }
        return .none
    }
}

/// A short notification that grows out of the collapsed notch.
struct Peek: Equatable {
    let id = UUID()
    var symbol: String
    var title: String
    var subtitle: String?
    var tint: Color = Theme.accent
    var glyph: Color = .black
}

@MainActor
final class NotchModel: ObservableObject {
    @Published var isExpanded = false
    @Published var tab: NotchTab {
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: Keys.tab) }
    }
    @Published var isPinned = false
    @Published var isDropTargeted = false
    /// True while files dragged from another app are held over the screen; the expanded
    /// notch then shows Shelf / AirDrop drop zones instead of the current tab.
    @Published var isFileDragActive = false
    @Published var liveActivity: LiveActivity = .none
    @Published var peek: Peek?

    /// Size of the black shape when idle: the physical notch plus its small "ears".
    @Published var notchSize = CGSize(width: 200, height: 32)
    @Published var hasPhysicalNotch = true

    @Published var openOnHover: Bool {
        didSet { UserDefaults.standard.set(openOnHover, forKey: Keys.openOnHover) }
    }
    @Published var showLiveActivity: Bool {
        didSet { UserDefaults.standard.set(showLiveActivity, forKey: Keys.liveActivity) }
    }
    @Published var appearance: NotchAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Keys.appearance) }
    }
    @Published var meltPalette: MeltPalette {
        didSet { UserDefaults.standard.set(meltPalette.rawValue, forKey: Keys.meltPalette) }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != LoginItem.isEnabled else { return }
            if !LoginItem.setEnabled(launchAtLogin) {
                // Reflect reality if macOS refused (for example, the app isn't in /Applications).
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated { self?.launchAtLogin = LoginItem.isEnabled }
                }
            }
        }
    }

    /// Opens the Settings window; set by the app delegate.
    var openSettings: (@MainActor () -> Void)?
    /// False when another app already owns the ⌃⌥N shortcut.
    @Published var hotKeyAvailable = true

    let expandedSize = CGSize(width: 680, height: 254)

    private var peekDismissal: DispatchWorkItem?

    private enum Keys {
        static let tab = "selectedTab"
        static let openOnHover = "openOnHover"
        static let liveActivity = "showLiveActivity"
        static let appearance = "appearance"
        static let meltPalette = "meltPalette"
    }

    init() {
        let defaults = UserDefaults.standard
        tab = NotchTab(rawValue: defaults.string(forKey: Keys.tab) ?? "") ?? .home
        openOnHover = defaults.object(forKey: Keys.openOnHover) as? Bool ?? true
        showLiveActivity = defaults.object(forKey: Keys.liveActivity) as? Bool ?? true
        appearance = NotchAppearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .liquidGlass
        meltPalette = MeltPalette(rawValue: defaults.string(forKey: Keys.meltPalette) ?? "") ?? .molten
        launchAtLogin = LoginItem.isEnabled
    }

    var collapsedSize: CGSize {
        if peek != nil {
            return CGSize(width: max(notchSize.width + 170, 350), height: notchSize.height + 40)
        }
        switch liveActivity {
        case .none:
            return notchSize
        case .media:
            return CGSize(width: notchSize.width + 2 * (notchSize.height + 10), height: notchSize.height)
        case .timer:
            return CGSize(width: notchSize.width + 2 * (notchSize.height + 26), height: notchSize.height)
        }
    }

    func showPeek(_ peek: Peek, duration: TimeInterval = 3) {
        guard !isExpanded else { return }
        peekDismissal?.cancel()
        self.peek = peek
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                if self?.peek?.id == peek.id { self?.peek = nil }
            }
        }
        peekDismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}
