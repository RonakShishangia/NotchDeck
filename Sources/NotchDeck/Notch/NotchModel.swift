import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case home, apps, camera, shelf, airdrop, clipboard, tools
    /// Notes, to-do, countdown and teleprompter. Only there while one of them is on.
    case desk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: String(localized: "Home")
        case .apps: String(localized: "Apps")
        case .camera: String(localized: "Mirror")
        case .shelf: String(localized: "Shelf")
        case .airdrop: "AirDrop"
        case .clipboard: String(localized: "Clipboard")
        case .tools: String(localized: "Tools")
        case .desk: String(localized: "Desk")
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
        case .desk: "note.text"
        }
    }
}

/// What the collapsed notch shows on either side of the camera housing.
enum LiveActivity: Equatable {
    case none, media, timer, meeting, download
    /// A coding agent at work, or waiting for you.
    case agentWorking, agentWaiting

    /// The app whose playback the tile shows: Music, Spotify or another app playing sound.
    struct Playback: Equatable {
        var bundleID: String
        var isPlaying: Bool
    }

    /// Picks the closed notch's activity: an agent waiting for you, a meeting about to start,
    /// a running timer, a download, playback, and last an agent that's just working.
    ///
    /// An app's own playback isn't shown while that app is in full screen, for example a video in a full-screen
    /// browser: it would only repeat what's already on screen. Everything else still shows, including music from
    /// another app.
    static func resolve(
        playback: Playback?, timerRunning: Bool, meetingSoon: Bool = false, agent: AgentBoard.Phase? = nil, downloading: Bool = false,
        enabled: Bool,
        fullScreenApps: Set<String>
    ) -> LiveActivity {
        guard enabled else { return .none }
        if agent == .waiting { return .agentWaiting }
        if meetingSoon { return .meeting }
        if timerRunning { return .timer }
        if downloading { return .download }
        if let playback, playback.isPlaying, !fullScreenApps.contains(playback.bundleID) { return .media }
        return agent == .working ? .agentWorking : .none
    }
}

@MainActor
final class NotchModel: ObservableObject {
    @Published var isExpanded = false
    @Published var tab: NotchTab {
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: Keys.tab) }
    }
    @Published var tabLayout: TabLayout {
        didSet {
            UserDefaults.standard.set(tabLayout.order.map(\.rawValue), forKey: Keys.tabOrder)
            UserDefaults.standard.set(tabLayout.hidden.map(\.rawValue).sorted(), forKey: Keys.hiddenTabs)
        }
    }
    @Published var isPinned = false
    /// True while a text field in the notch is being typed in. The notch then has the keyboard and stays open.
    @Published var isEditingText = false
    @Published var isDropTargeted = false
    /// True while files dragged from another app are held over the screen; the expanded
    /// notch then shows Shelf / AirDrop drop zones instead of the current tab.
    @Published var isFileDragActive = false
    @Published var liveActivity: LiveActivity = .none
    /// The song playing has lyrics, which show under the closed notch.
    @Published var showsLyrics = false
    /// The clock shows because the Mac has been left alone.
    @Published var isStandby = false
    /// The pop-up on screen: below the closed notch, or a banner in the open one.
    @Published private(set) var peek: Peek?

    /// Size of the black shape when idle: the physical notch plus its small "ears".
    @Published var notchSize = CGSize(width: 200, height: 32)
    @Published var hasPhysicalNotch = true

    @Published var openOnHover: Bool {
        didSet { UserDefaults.standard.set(openOnHover, forKey: Keys.openOnHover) }
    }
    @Published var showLiveActivity: Bool {
        didSet {
            UserDefaults.standard.set(showLiveActivity, forKey: Keys.liveActivity)
            if !showLiveActivity {
                peeks.removeAll()
                showCurrentPeek()
            }
        }
    }
    /// Keeps the notch out of screen sharing, recordings and screenshots, while you still see it.
    @Published var hidesFromScreenSharing: Bool {
        didSet { UserDefaults.standard.set(hidesFromScreenSharing, forKey: Keys.hidesFromScreenSharing) }
    }
    /// Off keeps the notch to one display: the one with a camera housing, or the main one.
    @Published var showsOnEveryDisplay: Bool {
        didSet { UserDefaults.standard.set(showsOnEveryDisplay, forKey: Keys.everyDisplay) }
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
    /// Opens a call and closes the notch; set by the app delegate.
    var joinMeeting: (@MainActor (URL) -> Void)?
    /// Fills the screen with the music; set by the app delegate.
    var openPartyMode: (@MainActor () -> Void)?
    /// Called when the pointer moves; set by the app delegate.
    var pointerMoved: (@MainActor () -> Void)?
    /// Runs a banner's button; set by the app delegate.
    var performPeekAction: (@MainActor (Peek.Action) -> Void)?
    /// False when another app already owns the ⌃⌥N shortcut.
    @Published var hotKeyAvailable = true

    let expandedSize = CGSize(width: 680, height: 254)

    private var peeks = PeekQueue()
    private var peekDismissal: DispatchWorkItem?
    /// In the open notch a banner stays long enough to reach its button.
    private static let bannerDuration: TimeInterval = 8

    private enum Keys {
        static let tab = "selectedTab"
        static let tabOrder = "tabOrder"
        static let hiddenTabs = "hiddenTabs"
        static let openOnHover = "openOnHover"
        static let liveActivity = "showLiveActivity"
        static let hidesFromScreenSharing = "hidesFromScreenSharing"
        static let appearance = "appearance"
        static let everyDisplay = "showsOnEveryDisplay"
        static let meltPalette = "meltPalette"
    }

    init() {
        let defaults = UserDefaults.standard
        tab = NotchTab(rawValue: defaults.string(forKey: Keys.tab) ?? "") ?? .home
        tabLayout = TabLayout(
            savedOrder: defaults.stringArray(forKey: Keys.tabOrder) ?? [], savedHidden: defaults.stringArray(forKey: Keys.hiddenTabs) ?? [])
        openOnHover = defaults.object(forKey: Keys.openOnHover) as? Bool ?? true
        showLiveActivity = defaults.object(forKey: Keys.liveActivity) as? Bool ?? true
        hidesFromScreenSharing = defaults.bool(forKey: Keys.hidesFromScreenSharing)
        showsOnEveryDisplay = defaults.bool(forKey: Keys.everyDisplay)
        appearance = NotchAppearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .liquidGlass
        meltPalette = MeltPalette(rawValue: defaults.string(forKey: Keys.meltPalette) ?? "") ?? .molten
        launchAtLogin = LoginItem.isEnabled
    }

    var collapsedSize: CGSize { collapsedSize(notch: notchSize, showsPeek: true) }

    /// The closed notch's size on a display whose notch is `notchSize`.
    func collapsedSize(notch notchSize: CGSize, showsPeek: Bool) -> CGSize {
        if peek != nil && showsPeek {
            return CGSize(width: max(notchSize.width + 170, 350), height: notchSize.height + 40)
        }
        if isStandby { return CGSize(width: max(notchSize.width + 170, 350), height: notchSize.height + 84) }
        switch liveActivity {
        case .none:
            return notchSize
        case .media where showsLyrics:
            return CGSize(width: max(notchSize.width + 170, 350), height: notchSize.height + 24)
        case .media, .agentWorking, .agentWaiting:
            return CGSize(width: notchSize.width + 2 * (notchSize.height + 10), height: notchSize.height)
        case .timer, .meeting, .download:
            return CGSize(width: notchSize.width + 2 * (notchSize.height + 26), height: notchSize.height)
        }
    }

    /// Shows a pop-up, or queues it. Turning off live activity turns off every pop-up.
    func showPeek(_ peek: Peek) {
        guard showLiveActivity else { return }
        peeks.add(peek, isOpen: isExpanded)
        showCurrentPeek()
    }

    func dismissPeek() {
        guard let peek else { return }
        peeks.finish(peek.id)
        showCurrentPeek()
    }

    func removePeeks(topic: String) {
        peeks.remove(topic: topic)
        showCurrentPeek()
    }

    /// Called just before the notch opens.
    func prepareToOpen() {
        guard !isExpanded else { return }
        peeks.notchOpened()
        showCurrentPeek()
        if let peek { scheduleDismissal(of: peek, after: Self.bannerDuration) }
    }

    private func showCurrentPeek() {
        guard peeks.current != peek else { return }
        peek = peeks.current
        peekDismissal?.cancel()
        guard let peek else { return }
        scheduleDismissal(of: peek, after: isExpanded ? max(peek.duration, Self.bannerDuration) : peek.duration)
        if peek.priority == .important { AccessibilityNotification.Announcement(peek.announcement).post() }
    }

    private func scheduleDismissal(of peek: Peek, after duration: TimeInterval) {
        peekDismissal?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.peeks.finish(peek.id)
                self.showCurrentPeek()
            }
        }
        peekDismissal = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    #if DEBUG
        /// Shows a pop-up without a queue or a timer, for `--snapshot` renders and layout tests.
        func debugShowPeek(_ peek: Peek?) {
            self.peek = peek
        }
    #endif
}
