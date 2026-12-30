import AppKit
import ApplicationServices
import Combine

enum MediaSource: String {
    case spotify, music

    var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    var displayName: String { self == .spotify ? "Spotify" : String(localized: "Music") }
    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) }
    var icon: NSImage? { appURL.map { NSWorkspace.shared.icon(forFile: $0.path) } }
}

struct NowPlaying: Equatable {
    var source: MediaSource
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var position: Double
    var isPlaying: Bool
    var artworkURL: String?
    var fetchedAt: Date

    var trackKey: String { "\(source.rawValue)|\(title)|\(artist)|\(album)" }

    /// Interpolates the playhead between polls so the progress bar moves smoothly.
    func position(at date: Date) -> Double {
        guard isPlaying else { return position }
        let current = position + date.timeIntervalSince(fetchedAt)
        return duration > 0 ? min(current, duration) : current
    }
}

enum MediaCommand {
    case playPause, next, previous
}

/// Reads and controls Music and Spotify through AppleScript (Automation permission), and shows which other app is
/// playing sound, from Core Audio (no permission). Other apps are controlled with system media keys
/// (Accessibility permission).
@MainActor
final class MediaController: ObservableObject {
    @Published private(set) var nowPlaying: NowPlaying?
    @Published private(set) var artwork: NSImage?
    @Published private(set) var volume: Double = 0.5
    @Published private(set) var isMuted = false
    @Published private(set) var deniedSource: MediaSource?

    /// Another app holding the tile: playing sound, or stopped a moment ago. Nil when the tile shows music.
    @Published private(set) var otherApp: AudioApp?
    @Published private(set) var otherAppIcon: NSImage?
    /// Music behind the other app, offered as "Back to …".
    @Published private(set) var backToMusic: MediaSource?
    /// False once the play/pause key was seen not to reach the other app, so the tile stops offering it.
    @Published private(set) var otherAppCanPlayPause = true
    @Published var showsOtherApps: Bool = UserDefaults.standard.object(forKey: "showsOtherApps") as? Bool ?? true {
        didSet {
            guard showsOtherApps != oldValue else { return }
            UserDefaults.standard.set(showsOtherApps, forKey: "showsOtherApps")
            if showsOtherApps { audio.start() } else { audio.stop() }
            arbitrate()
        }
    }
    var otherAppsAvailable: Bool { audio.isAvailable }
    /// The other app's window, live in the tile (opt-in, Screen Recording).
    let liveVideo = LiveVideo()

    var isAdjustingVolume = false
    var isHomeVisible = false {
        didSet {
            guard isHomeVisible != oldValue else { return }
            audio.isFast = isHomeVisible
            liveVideo.update(app: otherApp, visible: isHomeVisible)
            if isHomeVisible {
                refreshVolume()
                poll()
            }
            schedulePolling()
        }
    }
    var onTrackChange: (@MainActor (NowPlaying) -> Void)?

    private var pollTimer: Timer?
    private var pollInFlight = false
    private var hasPolledOnce = false
    private var lastTrackKey: String?
    private var artworkKey: String?
    private var tick = 0
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    private let audio = AudioActivityMonitor()
    private var arbiter = TileArbiter()
    private var deadlineTimer: Timer?
    /// Apps the play/pause key didn't reach; their tile shows "Open" only.
    private var keyMisses: Set<String> = []

    init() {
        schedulePolling()
        observePlayers()
        poll()
        refreshVolume()
        audio.onChange = { [weak self] in self?.arbitrate() }
        if showsOtherApps { audio.start() }
    }

    // MARK: - Music or another app

    /// Applies the tile rules to the latest music state and Core Audio's list of apps making sound.
    private func arbitrate() {
        let music = nowPlaying.map { TileArbiter.Music(source: $0.source, isPlaying: $0.isPlaying) }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        arbiter.update(
            music: music, apps: audio.apps, running: running, enabled: showsOtherApps && audio.isAvailable, now: Date())
        publishDecision()
    }

    private func publishDecision() {
        var app: AudioApp?
        if case .app(let current) = arbiter.decision { app = current }
        if app?.bundleID != otherApp?.bundleID {
            otherAppIcon = app.flatMap { NSRunningApplication(processIdentifier: $0.pid)?.icon }
            if let previous = otherApp?.bundleID { keyMisses.remove(previous) }
        }
        if app != otherApp { otherApp = app }
        liveVideo.update(app: app, visible: isHomeVisible)
        if arbiter.backTo != backToMusic { backToMusic = arbiter.backTo }
        let canPlayPause = app.map { !keyMisses.contains($0.bundleID) } ?? true
        if canPlayPause != otherAppCanPlayPause { otherAppCanPlayPause = canPlayPause }
        scheduleDeadline()
    }

    /// Re-runs the rules when something becomes due with no new input: an app reaching the switch delay, or a
    /// stopped app expiring.
    private func scheduleDeadline() {
        deadlineTimer?.invalidate()
        deadlineTimer = nil
        guard let deadline = arbiter.nextDeadline(now: Date()) else { return }
        let timer = Timer(fire: deadline.addingTimeInterval(0.05), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.arbitrate() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        deadlineTimer = timer
    }

    /// "Back to Spotify": shows the music until another app starts playing with sound.
    func showMusicInstead() {
        arbiter.pinMusic(now: Date())
        publishDecision()
    }

    func openOtherApp() {
        guard let app = otherApp, let running = NSRunningApplication(processIdentifier: app.pid) else { return }
        running.activate()
    }

    /// The play/pause key goes wherever macOS sends it, which may not be the app on the tile. Watch that app's sound
    /// for a few seconds; if it never changes, stop offering a button that doesn't reach it.
    private func togglePlayback(of app: AudioApp) {
        // Without Accessibility no key is sent (macOS asks instead), so there's nothing to check yet. Judging the
        // key then would wrongly remove the button.
        guard MediaKeys.post(.playPause) else { return }
        verifyKey(reached: app.bundleID, wasPlaying: app.isPlaying, attempt: 1)
    }

    private func verifyKey(reached bundleID: String, wasPlaying: Bool, attempt: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            self?.audio.refresh { [weak self] in
                guard let self else { return }
                let isPlaying = self.audio.apps.first { $0.bundleID == bundleID }?.isPlaying ?? false
                if isPlaying != wasPlaying {
                    self.arbitrate()
                } else if attempt < 6 {
                    self.verifyKey(reached: bundleID, wasPlaying: wasPlaying, attempt: attempt + 1)
                } else {
                    Log.media.info("The play/pause key didn't reach \(bundleID, privacy: .public)")
                    self.keyMisses.insert(bundleID)
                    self.arbitrate()
                }
            }
        }
    }

    // MARK: - Polling

    /// Home shows a live progress bar, so it polls every second. Elsewhere the players' own change
    /// notifications drive updates and a slow timer is only a safety net, which saves energy.
    private func schedulePolling() {
        pollTimer?.invalidate()
        let interval: TimeInterval = isHomeVisible ? 1 : 5
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.timerFired() }
        }
        timer.tolerance = interval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    /// Music and Spotify broadcast a notification on every play, pause and track change; react to
    /// those (and to the players launching or quitting) immediately instead of waiting for a poll.
    private func observePlayers() {
        let distributed = DistributedNotificationCenter.default()
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            let token = distributed.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
            observers.append((distributed, token))
        }

        let workspace = NSWorkspace.shared.notificationCenter
        let players: Set<String> = [MediaSource.spotify.bundleID, MediaSource.music.bundleID]
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] notification in
                let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard let id = app?.bundleIdentifier, players.contains(id) else { return }
                MainActor.assumeIsolated { self?.poll() }
            }
            observers.append((workspace, token))
        }
    }

    private func timerFired() {
        tick += 1
        poll()
        if isHomeVisible && tick % 2 == 0 { refreshVolume() }
    }

    private func runningSources() -> [MediaSource] {
        let ids = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return [MediaSource.spotify, .music].filter { ids.contains($0.bundleID) }
    }

    func poll() {
        guard !pollInFlight else { return }
        // Never send Apple Events to a player that isn't running: that would launch it.
        let sources = runningSources()
        guard !sources.isEmpty else {
            apply(nil, denied: nil)
            return
        }
        pollInFlight = true
        AppleScript.queue.async { [weak self] in
            var found: [NowPlaying] = []
            var denied: MediaSource?
            for source in sources {
                switch MediaController.fetch(source) {
                case .success(let track?): found.append(track)
                case .success(nil): break
                case .failure(let error): if error.isNotAuthorized { denied = source }
                }
            }
            let best = found.first(where: \.isPlaying) ?? found.first
            Task { @MainActor in
                self?.pollInFlight = false
                self?.apply(best, denied: denied)
            }
        }
    }

    nonisolated private static func fetch(_ source: MediaSource) -> Result<NowPlaying?, ScriptError> {
        let script: String
        switch source {
        case .spotify:
            script = """
                tell application id "com.spotify.client"
                    set st to player state as string
                    if st is "stopped" then return {st}
                    set t to current track
                    return {st, name of t, artist of t, album of t, (duration of t) / 1000, player position, artwork url of t}
                end tell
                """
        case .music:
            script = """
                tell application id "com.apple.Music"
                    set st to player state as string
                    if st is "stopped" then return {st}
                    set t to current track
                    set n to ""
                    set a to ""
                    set al to ""
                    set d to 0
                    try
                        set n to name of t
                        set a to artist of t
                        set al to album of t
                        set d to duration of t
                    end try
                    return {st, n, a, al, d, player position}
                end tell
                """
        }

        switch AppleScript.run(script) {
        case .failure(let error):
            return .failure(error)
        case .success(let list):
            guard let state = list.item(1)?.stringValue, state != "stopped", list.numberOfItems >= 6 else {
                return .success(nil)
            }
            let title = list.item(2)?.stringValue ?? ""
            guard !title.isEmpty else { return .success(nil) }
            return .success(
                NowPlaying(
                    source: source,
                    title: title,
                    artist: list.item(3)?.stringValue ?? "",
                    album: list.item(4)?.stringValue ?? "",
                    duration: list.item(5)?.doubleValue ?? 0,
                    position: list.item(6)?.doubleValue ?? 0,
                    isPlaying: state == "playing",
                    artworkURL: list.item(7)?.stringValue,
                    fetchedAt: Date()
                ))
        }
    }

    private func apply(_ track: NowPlaying?, denied: MediaSource?) {
        let isFirstPoll = !hasPolledOnce
        hasPolledOnce = true
        if deniedSource != denied { deniedSource = denied }
        nowPlaying = track
        arbitrate()

        guard let track else {
            lastTrackKey = nil
            artworkKey = nil
            if artwork != nil { artwork = nil }
            return
        }

        if track.trackKey != lastTrackKey {
            lastTrackKey = track.trackKey
            if !isFirstPoll && track.isPlaying { onTrackChange?(track) }
        }
        if track.trackKey != artworkKey {
            artworkKey = track.trackKey
            loadArtwork(for: track)
        }
    }

    private func loadArtwork(for track: NowPlaying) {
        artwork = nil
        let key = track.trackKey
        switch track.source {
        case .spotify:
            guard let string = track.artworkURL, let url = URL(string: string), url.scheme == "https" else { return }
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data, let image = NSImage(data: data) else { return }
                Task { @MainActor in
                    if self?.artworkKey == key { self?.artwork = image }
                }
            }.resume()
        case .music:
            AppleScript.queue.async { [weak self] in
                let source = "tell application id \"com.apple.Music\" to get raw data of artwork 1 of current track"
                guard case .success(let descriptor) = AppleScript.run(source),
                    let image = NSImage(data: descriptor.data)
                else { return }
                Task { @MainActor in
                    if self?.artworkKey == key { self?.artwork = image }
                }
            }
        }
    }

    // MARK: - Commands

    func send(_ command: MediaCommand) {
        if let app = otherApp {
            // Another app holds the tile; it only gets play/pause, and only while the key is known to reach it.
            if command == .playPause && otherAppCanPlayPause { togglePlayback(of: app) }
            return
        }
        guard let track = nowPlaying else {
            MediaKeys.post(command)
            return
        }
        let verb: String
        switch command {
        case .playPause: verb = "playpause"
        case .next: verb = "next track"
        case .previous: verb = "previous track"
        }
        if command == .playPause {
            // Optimistic update so the button flips instantly.
            var updated = track
            updated.position = track.position(at: Date())
            updated.fetchedAt = Date()
            updated.isPlaying.toggle()
            nowPlaying = updated
        }
        let bundleID = track.source.bundleID
        AppleScript.queue.async { [weak self] in
            _ = AppleScript.run("tell application id \"\(bundleID)\" to \(verb)")
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                self?.poll()
            }
        }
    }

    func seek(to seconds: Double) {
        guard var track = nowPlaying else { return }
        track.position = seconds
        track.fetchedAt = Date()
        nowPlaying = track
        let bundleID = track.source.bundleID
        let value = String(format: "%.2f", seconds)
        AppleScript.runDetached("tell application id \"\(bundleID)\" to set player position to \(value)", cache: false)
    }

    func openPlayer() {
        if otherApp != nil {
            openOtherApp()
            return
        }
        let url = nowPlaying?.source.appURL ?? MediaSource.music.appURL
        guard let url else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    // MARK: - Volume

    func refreshVolume() {
        guard !isAdjustingVolume else { return }
        AppleScript.queue.async { [weak self] in
            guard case .success(let list) = AppleScript.run("set s to get volume settings\nreturn {output volume of s, output muted of s}")
            else { return }
            let level = Double(list.item(1)?.int32Value ?? 50) / 100
            let muted = list.item(2)?.booleanValue ?? false
            Task { @MainActor in
                guard let self, !self.isAdjustingVolume else { return }
                self.volume = level
                self.isMuted = muted
            }
        }
    }

    func setVolume(_ level: Double) {
        volume = level
        if isMuted { isMuted = false }
        let percent = Int((level * 100).rounded())
        AppleScript.runDetached("set volume output volume \(percent)", cache: false)
    }

    func toggleMute() {
        isMuted.toggle()
        AppleScript.runDetached("set volume output muted \(isMuted)", cache: false)
    }
}

#if DEBUG
    extension MediaController {
        /// Sample track for `--snapshot` renders.
        func debugShowSample() {
            pollTimer?.invalidate()
            // Renders must not pick up whatever this Mac happens to be playing.
            audio.onChange = nil
            audio.stop()
            otherApp = nil
            backToMusic = nil
            nowPlaying = NowPlaying(
                source: .music, title: "Low Tide", artist: "Saltwater Radio", album: "Harbour Lights",
                duration: 217, position: 84, isPlaying: true, artworkURL: nil, fetchedAt: Date()
            )
            volume = 0.62
        }

        /// Another app playing, with Music paused behind it, for `--snapshot` renders.
        func debugShowOtherApp(name: String, bundleID: String, appPath: String) {
            audio.stop()
            deadlineTimer?.invalidate()
            nowPlaying?.isPlaying = false
            otherApp = AudioApp(bundleID: bundleID, name: name, pid: 0, isPlaying: true, isRecording: false)
            // Resolve the symlink first, or the icon gets an alias arrow.
            otherAppIcon = NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: appPath).resolvingSymlinksInPath().path)
            backToMusic = .music
        }

        /// The tile with Live video on, for `--snapshot` renders (a stand-in frame; nothing is captured).
        func debugShowLiveVideo() {
            liveVideo.debugShowLive()
        }
    }
#endif

/// Posts the hardware play/next/previous keys, which macOS routes to whatever is playing.
enum MediaKeys {
    private static let play: Int32 = 16
    private static let next: Int32 = 17
    private static let previous: Int32 = 18

    /// Returns false when nothing was sent because NotchDeck doesn't have Accessibility yet (macOS asks then).
    @discardableResult
    static func post(_ command: MediaCommand) -> Bool {
        guard isTrusted(prompt: true) else { return false }
        let key: Int32
        switch command {
        case .playPause: key = play
        case .next: key = next
        case .previous: key = previous
        }
        for isDown in [true, false] {
            let state: Int32 = isDown ? 0xA : 0xB
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state) << 8),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: Int((key << 16) | (state << 8)),
                data2: -1
            )
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
        return true
    }

    @discardableResult
    static func isTrusted(prompt: Bool) -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
