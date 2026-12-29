import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = NotchModel()
    let media = MediaController()
    let apps = AppsController()
    let camera = CameraController()
    let shelf = ShelfStore()
    let clipboard = ClipboardStore()
    let timer = TimerController()
    let stats = SystemStats()
    let actions = QuickActions()
    let airdrop = AirDropService()
    let pointer = PointerTracker()
    let melt = MeltDriver()
    let updates = UpdateController()
    let fullScreen = FullScreenMonitor()
    let power = PowerMonitor()
    let calendar = CalendarService()
    let bluetooth = BluetoothMonitor()
    let agents = AgentController()
    let desk = DeskStore()
    let look = LookStore()
    let standby = StandbyMonitor()
    let levels = LevelMonitor()
    private let party = PartyStage()

    private var notch: NotchWindowController?
    private var settings: SettingsWindowController?
    private var statusItem: NSStatusItem?
    private var updateItem: NSMenuItem?
    private var tabItems: [NotchTab: NSMenuItem] = [:]
    private var hotKey: HotKey?
    private var cancellables = Set<AnyCancellable>()

    private static let hasLaunchedKey = "hasLaunchedBefore"

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
            if DebugSnapshot.runIfRequested(self) {
                NSApp.terminate(nil)
                return
            }
        #endif

        let root = NotchRootView()
            .environmentObject(model)
            .environmentObject(media)
            .environmentObject(apps)
            .environmentObject(camera)
            .environmentObject(shelf)
            .environmentObject(clipboard)
            .environmentObject(timer)
            .environmentObject(stats)
            .environmentObject(actions)
            .environmentObject(airdrop)
            .environmentObject(pointer)
            .environmentObject(melt)
            .environmentObject(calendar)
            .environmentObject(agents)
            .environmentObject(desk)
            .environmentObject(look)

        notch = NotchWindowController(model: model, pointer: pointer, rootView: root)
        settings = SettingsWindowController { [unowned self] in
            AnyView(
                SettingsView()
                    .environmentObject(self.model)
                    .environmentObject(self.clipboard)
                    .environmentObject(self.updates)
                    .environmentObject(self.media)
                    .environmentObject(self.power)
                    .environmentObject(self.calendar)
                    .environmentObject(self.bluetooth)
                    .environmentObject(self.agents)
                    .environmentObject(self.desk)
                    .environmentObject(self.look)
                    .environmentObject(self.standby)
                    .environmentObject(self.levels)
                    .environmentObject(self.shelf)
            )
        }
        model.openSettings = { [weak self] in self?.showSettings() }
        model.joinMeeting = { [weak self] url in self?.join(url) }
        bindServices()
        installStatusItem()
        updates.start()

        // ⌃⌥N toggles the notch from anywhere.
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(controlKey | optionKey)) { [weak self] in
            MainActor.assumeIsolated { self?.notch?.toggle() }
        }
        if hotKey == nil {
            model.hotKeyAvailable = false
            Log.app.notice("⌃⌥N is already registered by another app")
        }

        showFirstLaunchHint()
        Log.app.info("NotchDeck \(AppInfo.version, privacy: .public) (\(AppInfo.build, privacy: .public)) launched")
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Leave nothing behind: no display-sleep assertion, no running camera.
        actions.releaseKeepAwake()
        camera.setActive(false)
        agents.stopListening()
        desk.saveNow()
    }

    /// On the very first launch, a short pop-up points at the notch so people know where the app lives.
    private func showFirstLaunchHint() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.hasLaunchedKey) else { return }
        defaults.set(true, forKey: Self.hasLaunchedKey)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            MainActor.assumeIsolated {
                self?.model.showPeek(
                    Peek(
                        symbol: "hand.point.up.left.fill", title: "Hover the notch to open NotchDeck", subtitle: "or press ⌃⌥N",
                        duration: 7))
            }
        }
    }

    private func showSettings() {
        notch?.collapse()
        settings?.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        notch?.expand(manual: true)
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        urls.filter { $0.scheme == "notchdeck" }.forEach(handle)
    }

    // MARK: - Wiring

    private func bindServices() {
        // Music, or another app that holds the tile. A stopped app keeps the tile but not the closed notch, and an
        // app in full screen doesn't put its own playback beside the notch.
        let playback = media.$nowPlaying.combineLatest(media.$otherApp)
            .map { nowPlaying, otherApp -> LiveActivity.Playback? in
                if let otherApp { return LiveActivity.Playback(bundleID: otherApp.bundleID, isPlaying: otherApp.isPlaying) }
                return nowPlaying.map { LiveActivity.Playback(bundleID: $0.source.bundleID, isPlaying: $0.isPlaying) }
            }
        let meetingSoon = calendar.$plan.map { $0.countdown != nil }
        Publishers.CombineLatest4(playback, timer.$isRunning, model.$showLiveActivity, fullScreen.$bundleIDs)
            .combineLatest(meetingSoon, agents.$board.map { $0.featured?.phase })
            .map { basics, meetingSoon, agent in
                let (playback, timerRunning, enabled, fullScreenApps) = basics
                return LiveActivity.resolve(
                    playback: playback, timerRunning: timerRunning, meetingSoon: meetingSoon, agent: agent, enabled: enabled,
                    fullScreenApps: fullScreenApps)
            }
            .removeDuplicates()
            .assign(to: &model.$liveActivity)
        fullScreen.start()

        // Melt the notch open and closed. Reduce Motion keeps the plain spring and fade.
        model.$isExpanded
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] expanded in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
                        self.melt.cancel()
                        return
                    }
                    // `$isExpanded` fires before the value changes, so this is the collapsed shape
                    // the melt starts from (opening) or returns to (closing).
                    let collapsed = self.model.collapsedSize
                    if expanded {
                        self.melt.open(collapsed: collapsed)
                    } else {
                        self.melt.close(collapsed: collapsed)
                    }
                }
            }
            .store(in: &cancellables)

        // The camera only runs while the Mirror tab is actually on screen.
        Publishers.CombineLatest(model.$isExpanded, model.$tab)
            .map { $0 && $1 == .camera }
            .removeDuplicates()
            .sink { [weak self] active in MainActor.assumeIsolated { self?.camera.setActive(active) } }
            .store(in: &cancellables)

        Publishers.CombineLatest(model.$isExpanded, model.$tab)
            .map { $0 && $1 == .home }
            .removeDuplicates()
            .sink { [weak self] visible in MainActor.assumeIsolated { self?.media.isHomeVisible = visible } }
            .store(in: &cancellables)

        // CPU, memory and battery are only shown in the open notch, so only sample them then.
        model.$isExpanded
            .removeDuplicates()
            .sink { [weak self] expanded in MainActor.assumeIsolated { self?.stats.isVisible = expanded } }
            .store(in: &cancellables)

        media.onTrackChange = { [weak self] track in
            // No pop-up over the player itself while it's in full screen.
            guard let self, !self.fullScreen.bundleIDs.contains(track.source.bundleID) else {
                return
            }
            self.model.showPeek(Peek(symbol: "music.note", title: track.title, subtitle: track.artist, duration: 2.6))
        }

        airdrop.onFinish = { [weak self] record in
            switch record.outcome {
            case .sent:
                self?.model.showPeek(
                    Peek(
                        symbol: "checkmark", title: "Sent with AirDrop", subtitle: record.summary, tint: Theme.airdrop, glyph: .white,
                        priority: .important))
            case .failed(let message):
                self?.model.showPeek(
                    Peek(
                        symbol: "exclamationmark", title: "AirDrop didn't send", subtitle: message,
                        tint: Theme.failure, glyph: .white, priority: .important, duration: 4))
            case .sending, .cancelled:
                break
            }
        }

        shelf.onConversionFailed = { [weak self] url, error in
            self?.model.showPeek(
                Peek(
                    symbol: "exclamationmark", title: "\(url.lastPathComponent) wasn't converted", subtitle: error.localizedDescription,
                    tint: Theme.failure, glyph: .white, priority: .important, duration: 5))
        }

        shelf.onDownloadFailed = { [weak self] error in
            self?.model.showPeek(
                Peek(
                    symbol: "exclamationmark", title: "Nothing was downloaded", subtitle: error.localizedDescription,
                    tint: Theme.failure, glyph: .white, priority: .important, duration: 5))
        }

        // The Desk tab is only there while one of its tools is on.
        desk.$enabled
            .map(\.isEmpty)
            .removeDuplicates()
            .sink { [weak self] isEmpty in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.model.tabLayout.unavailable = isEmpty ? [.desk] : []
                    if isEmpty, self.model.tab == .desk { self.model.tab = .home }
                }
            }
            .store(in: &cancellables)

        timer.onFinish = { [weak self] mode in
            NSSound(named: "Glass")?.play()
            self?.model.showPeek(mode.finishedPeek)
        }

        levels.onPeek = { [weak self] peek in self?.model.showPeek(peek) }
        levels.start()

        standby.isBusy = { [weak self] in
            guard let self else { return true }
            // Never over a full-screen film, or while the notch or Party Mode is in use.
            return self.model.isExpanded || !self.fullScreen.bundleIDs.isEmpty || self.party.isShowing
        }
        standby.onChange = { [weak self] showing in self?.model.isStandby = showing }
        model.pointerMoved = { [weak self] in self?.standby.wake() }
        standby.start()

        // Another app's sound has no album art, so it glows in the accent colour.
        media.$artwork.combineLatest(media.$otherApp.map { $0 != nil }.removeDuplicates())
            .map { image, isOtherApp in isOtherApp ? nil : image.flatMap(RGB.average) }
            .removeDuplicates()
            .sink { [weak self] color in MainActor.assumeIsolated { self?.look.artworkColor = color } }
            .store(in: &cancellables)
        model.openPartyMode = { [weak self] in
            guard let self else { return }
            self.model.isPinned = false
            self.notch?.collapse()
            self.party.show(
                PartyView().environmentObject(self.media).environmentObject(self.look), hiddenFromCapture: self.model.hidesFromScreenSharing
            )
        }

        power.onAlert = { [weak self] alert in self?.model.showPeek(alert.peek) }
        power.start()

        bluetooth.onAlert = { [weak self] peek in self?.model.showPeek(peek) }
        bluetooth.start()

        agents.canShowRequests = { [weak self] in self?.model.showLiveActivity ?? false }
        agents.onPeek = { [weak self] peek in self?.model.showPeek(peek) }
        agents.onSettled = { [weak self] topic in self?.model.removePeeks(topic: topic) }
        agents.refresh()
        // With pop-ups off nobody would see a request, so hand any that are waiting back to the terminal.
        model.$showLiveActivity
            .filter { !$0 }
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.agents.releaseAll() } }
            .store(in: &cancellables)

        calendar.onHeadsUp = { [weak self] event in
            guard let self else { return }
            self.model.showPeek(event.peek(title: self.calendar.displayTitle(event)))
        }
        calendar.onHeadsUpOver = { [weak self] in self?.model.removePeeks(topic: UpcomingEvent.topic) }
        calendar.start()

        model.performPeekAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .startBreak: self.timer.startBreak()
            case .startFocus: self.timer.startFocus()
            case .join(let url): self.join(url)
            case .openApp(let host): self.agents.open(host)
            }
        }
    }

    private func join(_ url: URL) {
        NSWorkspace.shared.open(url)
        model.isPinned = false
        notch?.collapse()
    }

    private func handle(_ url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let tab = items.first(where: { $0.name == "tab" })?.value.flatMap(NotchTab.init(rawValue:))
        let pin = items.first(where: { $0.name == "pin" })?.value == "1"

        switch url.host {
        case "open":
            notch?.expand(tab: tab, manual: true)
            if pin { model.isPinned = true }
        case "close":
            model.isPinned = false
            notch?.collapse()
        case "toggle":
            notch?.toggle()
        default:
            break
        }
    }

    // MARK: - Menu bar item

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "NotchDeck")

        let menu = NSMenu()
        let open = NSMenuItem(title: "Open NotchDeck", action: #selector(openFromMenu), keyEquivalent: "n")
        open.keyEquivalentModifierMask = [.control, .option]
        open.target = self
        menu.addItem(open)
        menu.addItem(.separator())

        for tab in NotchTab.allCases {
            let entry = NSMenuItem(title: tab.title, action: #selector(openTab(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = tab.rawValue
            entry.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil)
            menu.addItem(entry)
            tabItems[tab] = entry
        }
        model.$tabLayout
            .map(\.unavailable)
            .removeDuplicates()
            .sink { [weak self] unavailable in
                MainActor.assumeIsolated { self?.tabItems.forEach { $0.value.isHidden = unavailable.contains($0.key) } }
            }
            .store(in: &cancellables)

        menu.addItem(.separator())
        let hide = NSMenuItem(title: "Hide from Screen Sharing", action: #selector(toggleScreenSharing), keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        let about = NSMenuItem(title: "About NotchDeck", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)
        let update = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdatesFromMenu), keyEquivalent: "")
        update.target = self
        menu.addItem(update)
        updateItem = update
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit NotchDeck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item

        // A background check that found an update doesn't steal focus; the menu offers it instead.
        updates.$hasPendingUpdate
            .removeDuplicates()
            .sink { [weak self] pending in
                MainActor.assumeIsolated {
                    self?.updateItem?.title = pending ? "Update Available…" : "Check for Updates…"
                }
            }
            .store(in: &cancellables)
    }

    @objc private func checkForUpdatesFromMenu() {
        updates.checkForUpdates()
    }

    @objc private func toggleScreenSharing() {
        model.hidesFromScreenSharing.toggle()
    }

    @objc private func openSettingsFromMenu() {
        showSettings()
    }

    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(
                string: "Your MacBook notch, made liquid.",
                attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
            )
        ])
    }

    @objc private func openFromMenu() {
        notch?.expand(manual: true, takesKeys: true)
    }

    @objc private func openTab(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let tab = NotchTab(rawValue: raw) else { return }
        notch?.expand(tab: tab, manual: true, takesKeys: true)
    }
}

extension AppDelegate: NSMenuItemValidation {
    /// "Check for Updates…" is disabled while a check is running, and in builds without an update feed.
    /// "Update Available…" stays enabled: it brings the update Sparkle already found to the front.
    /// "Hide from Screen Sharing" gets its checkmark here, each time the menu opens.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(toggleScreenSharing) {
            menuItem.state = model.hidesFromScreenSharing ? .on : .off
            return true
        }
        guard menuItem.action == #selector(checkForUpdatesFromMenu) else { return true }
        return updates.canCheckForUpdates || updates.hasPendingUpdate
    }
}
