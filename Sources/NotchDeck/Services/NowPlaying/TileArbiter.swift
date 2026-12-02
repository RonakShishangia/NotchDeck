import Foundation

/// Decides what the Home tile shows when music and other apps play: one item at a time, newest wins.
///
/// Pure logic with no clock or system calls of its own, so every rule is unit-tested. The starting values live
/// here so they're easy to tune.
struct TileArbiter {
    /// Something new must play this long, with sound, before it takes the tile.
    static let switchDelay: TimeInterval = 2
    /// How long an app that stopped playing keeps the tile, in case you resume it.
    static let pausedExpiry: TimeInterval = 10 * 60

    /// Calls and meetings never take the tile. Any app using the microphone counts as well.
    static let callApps: Set<String> = [
        "com.apple.FaceTime", "us.zoom.xos", "com.microsoft.teams2", "com.microsoft.teams", "Cisco-Systems.Spark",
        "com.webex.meetingmanager", "com.tinyspeck.slackmacgap", "com.hnc.Discord", "com.skype.skype",
        "net.whatsapp.WhatsApp", "ru.keepcoder.Telegram",
    ]
    /// Read directly over AppleScript with full detail, so their sound never shows as a plain app.
    static let musicApps: Set<String> = [MediaSource.music.bundleID, MediaSource.spotify.bundleID]

    struct Music: Equatable {
        var source: MediaSource
        var isPlaying: Bool
    }

    enum Decision: Equatable {
        case nothing
        case music
        /// Another app, playing or recently stopped.
        case app(AudioApp)
    }

    private(set) var decision: Decision = .nothing
    /// The music shown behind an app that holds the tile, offered as "Back to …".
    private(set) var backTo: MediaSource?

    private var appStarts: [String: Date] = [:]
    private var musicStartedAt: Date?
    private var musicWasPlaying = false
    private var held: AudioApp?
    private var heldStoppedAt: Date?
    private var pinnedAt: Date?

    /// `running` is the bundle IDs of running apps, so a stopped app that quits lets go at once.
    mutating func update(music: Music?, apps: [AudioApp], running: Set<String>, enabled: Bool, now: Date) {
        let musicPlaying = music?.isPlaying ?? false
        if musicPlaying && !musicWasPlaying { musicStartedAt = now }
        musicWasPlaying = musicPlaying

        guard enabled else {
            appStarts = [:]
            held = nil
            heldStoppedAt = nil
            pinnedAt = nil
            backTo = nil
            decision = music == nil ? .nothing : .music
            return
        }

        // Apps playing with sound, outside calls, timed from when each started.
        let candidates = apps.filter {
            $0.isPlaying && !$0.isRecording && !Self.callApps.contains($0.bundleID) && !Self.musicApps.contains($0.bundleID)
        }
        let playingIDs = Set(candidates.map(\.bundleID))
        appStarts = appStarts.filter { playingIDs.contains($0.key) }
        for app in candidates where appStarts[app.bundleID] == nil { appStarts[app.bundleID] = now }

        let eligible = candidates.filter { app in
            guard let start = appStarts[app.bundleID], now.timeIntervalSince(start) >= Self.switchDelay else { return false }
            return pinnedAt.map { start > $0 } ?? true
        }
        let newest = eligible.max { appStarts[$0.bundleID]! < appStarts[$1.bundleID]! }

        if let app = newest, !musicPlaying || (musicStartedAt ?? .distantPast) < appStarts[app.bundleID]! {
            held = app
            heldStoppedAt = nil
            pinnedAt = nil
            decision = .app(app)
        } else if musicPlaying {
            held = nil
            heldStoppedAt = nil
            decision = .music
        } else if var app = held, running.contains(app.bundleID) {
            // The app stopped making sound: keep it for a while so it can be resumed from the tile.
            let stoppedAt = heldStoppedAt ?? now
            if now.timeIntervalSince(stoppedAt) < Self.pausedExpiry {
                heldStoppedAt = stoppedAt
                app.isPlaying = playingIDs.contains(app.bundleID)
                held = app
                decision = .app(app)
            } else {
                held = nil
                heldStoppedAt = nil
                decision = music == nil ? .nothing : .music
            }
        } else {
            held = nil
            heldStoppedAt = nil
            decision = music == nil ? .nothing : .music
        }

        if case .app = decision { backTo = music?.source } else { backTo = nil }
    }

    /// "Back to Spotify": shows the music until another app starts playing with sound.
    mutating func pinMusic(now: Date) {
        pinnedAt = now
        held = nil
        heldStoppedAt = nil
        if decision != .nothing { decision = .music }
        backTo = nil
    }

    /// When the decision could next change with no new input: an app reaching the switch delay, or a stopped app
    /// expiring. Nil when nothing is pending.
    func nextDeadline(now: Date) -> Date? {
        var deadlines = appStarts.values.map { $0.addingTimeInterval(Self.switchDelay) }.filter { $0 > now }
        if let stopped = heldStoppedAt { deadlines.append(stopped.addingTimeInterval(Self.pausedExpiry)) }
        return deadlines.min()
    }
}
