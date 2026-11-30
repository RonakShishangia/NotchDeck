import Foundation
import Testing

@testable import NotchDeck

@Suite("Tile rules: music and other apps")
struct TileArbiterTests {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let running: Set<String> = ["com.google.Chrome", "com.apple.Safari", "com.apple.FaceTime", "com.spotify.client"]

    private func app(_ bundleID: String, playing: Bool = true, recording: Bool = false) -> AudioApp {
        AudioApp(bundleID: bundleID, name: bundleID, pid: 1, isPlaying: playing, isRecording: recording)
    }

    private let chrome = "com.google.Chrome"
    private let spotifyPlaying = TileArbiter.Music(source: .spotify, isPlaying: true)
    private let spotifyPaused = TileArbiter.Music(source: .spotify, isPlaying: false)

    @Test func anAppNeedsTwoSecondsOfSoundBeforeItTakesTheTile() {
        var arbiter = TileArbiter()
        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: true, now: t0)
        #expect(arbiter.decision == .nothing)
        #expect(arbiter.nextDeadline(now: t0) == t0.addingTimeInterval(TileArbiter.switchDelay))

        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: true, now: t0 + 2)
        #expect(arbiter.decision == .app(app(chrome)))
    }

    @Test func aQuickPlayThenStopNeverTakesTheTile() {
        var arbiter = TileArbiter()
        arbiter.update(music: spotifyPlaying, apps: [], running: running, enabled: true, now: t0)
        arbiter.update(music: spotifyPlaying, apps: [app(chrome)], running: running, enabled: true, now: t0 + 1)
        arbiter.update(music: spotifyPlaying, apps: [], running: running, enabled: true, now: t0 + 2)
        arbiter.update(music: spotifyPlaying, apps: [], running: running, enabled: true, now: t0 + 5)
        #expect(arbiter.decision == .music)
    }

    @Test func theNewestPlaybackWins() {
        var arbiter = TileArbiter()
        arbiter.update(music: spotifyPlaying, apps: [], running: running, enabled: true, now: t0)
        #expect(arbiter.decision == .music)

        // A video starts while the music keeps playing: it takes the tile once it's played for two seconds.
        arbiter.update(music: spotifyPlaying, apps: [app(chrome)], running: running, enabled: true, now: t0 + 10)
        arbiter.update(music: spotifyPlaying, apps: [app(chrome)], running: running, enabled: true, now: t0 + 12)
        #expect(arbiter.decision == .app(app(chrome)))
        #expect(arbiter.backTo == .spotify)

        // The music is paused, then started again: now it's the newest.
        arbiter.update(music: spotifyPaused, apps: [app(chrome)], running: running, enabled: true, now: t0 + 20)
        arbiter.update(music: spotifyPlaying, apps: [app(chrome)], running: running, enabled: true, now: t0 + 30)
        #expect(arbiter.decision == .music)
        #expect(arbiter.backTo == nil)
    }

    @Test func callsAndMeetingsNeverTakeTheTile() {
        var arbiter = TileArbiter()
        arbiter.update(music: spotifyPaused, apps: [app("com.apple.FaceTime")], running: running, enabled: true, now: t0)
        arbiter.update(music: spotifyPaused, apps: [app("com.apple.FaceTime")], running: running, enabled: true, now: t0 + 30)
        #expect(arbiter.decision == .music)

        // Any app using the microphone counts as a call, such as a meeting in a browser.
        arbiter.update(music: spotifyPaused, apps: [app(chrome, recording: true)], running: running, enabled: true, now: t0 + 40)
        arbiter.update(music: spotifyPaused, apps: [app(chrome, recording: true)], running: running, enabled: true, now: t0 + 60)
        #expect(arbiter.decision == .music)
    }

    @Test func musicAppsShowInFullDetailNotAsPlainApps() {
        var arbiter = TileArbiter()
        arbiter.update(music: spotifyPlaying, apps: [app("com.spotify.client")], running: running, enabled: true, now: t0)
        arbiter.update(music: spotifyPlaying, apps: [app("com.spotify.client")], running: running, enabled: true, now: t0 + 5)
        #expect(arbiter.decision == .music)
    }

    @Test func aStoppedAppKeepsTheTileForTenMinutes() {
        var arbiter = TileArbiter()
        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: true, now: t0)
        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: true, now: t0 + 3)

        arbiter.update(music: nil, apps: [], running: running, enabled: true, now: t0 + 60)
        #expect(arbiter.decision == .app(app(chrome, playing: false)))
        #expect(arbiter.nextDeadline(now: t0 + 60) == t0.addingTimeInterval(60 + TileArbiter.pausedExpiry))

        arbiter.update(music: nil, apps: [], running: running, enabled: true, now: t0 + 60 + TileArbiter.pausedExpiry)
        #expect(arbiter.decision == .nothing)
    }

    @Test func aStoppedAppLetsGoWhenItQuits() {
        var arbiter = TileArbiter()
        arbiter.update(music: spotifyPaused, apps: [app(chrome)], running: running, enabled: true, now: t0)
        arbiter.update(music: spotifyPaused, apps: [app(chrome)], running: running, enabled: true, now: t0 + 3)
        arbiter.update(music: spotifyPaused, apps: [], running: running.subtracting([chrome]), enabled: true, now: t0 + 4)
        #expect(arbiter.decision == .music)
    }

    @Test func resumingAStoppedAppShowsItPlayingAtOnce() {
        var arbiter = TileArbiter()
        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: true, now: t0)
        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: true, now: t0 + 3)
        arbiter.update(music: nil, apps: [], running: running, enabled: true, now: t0 + 10)
        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: true, now: t0 + 11)
        #expect(arbiter.decision == .app(app(chrome)))
    }

    @Test func backToMusicHoldsUntilAnotherAppStarts() {
        var arbiter = TileArbiter()
        arbiter.update(music: spotifyPaused, apps: [app(chrome)], running: running, enabled: true, now: t0)
        arbiter.update(music: spotifyPaused, apps: [app(chrome)], running: running, enabled: true, now: t0 + 3)
        #expect(arbiter.backTo == .spotify)

        arbiter.pinMusic(now: t0 + 4)
        #expect(arbiter.decision == .music)
        // Chrome keeps playing, but it started before the tap, so the music stays.
        arbiter.update(music: spotifyPaused, apps: [app(chrome)], running: running, enabled: true, now: t0 + 30)
        #expect(arbiter.decision == .music)

        // Chrome stops, then starts again: that's new, so it takes the tile after two seconds.
        arbiter.update(music: spotifyPaused, apps: [], running: running, enabled: true, now: t0 + 40)
        arbiter.update(music: spotifyPaused, apps: [app(chrome)], running: running, enabled: true, now: t0 + 50)
        arbiter.update(music: spotifyPaused, apps: [app(chrome)], running: running, enabled: true, now: t0 + 52)
        #expect(arbiter.decision == .app(app(chrome)))
    }

    @Test func turnedOffItShowsMusicOnly() {
        var arbiter = TileArbiter()
        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: false, now: t0)
        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: false, now: t0 + 10)
        #expect(arbiter.decision == .nothing)
        arbiter.update(music: spotifyPaused, apps: [app(chrome)], running: running, enabled: false, now: t0 + 20)
        #expect(arbiter.decision == .music)
        #expect(arbiter.nextDeadline(now: t0 + 20) == nil)
    }

    @Test func twoAppsTheOneThatStartedLastWins() {
        var arbiter = TileArbiter()
        let safari = "com.apple.Safari"
        arbiter.update(music: nil, apps: [app(chrome)], running: running, enabled: true, now: t0)
        arbiter.update(music: nil, apps: [app(chrome), app(safari)], running: running, enabled: true, now: t0 + 5)
        arbiter.update(music: nil, apps: [app(chrome), app(safari)], running: running, enabled: true, now: t0 + 6)
        #expect(arbiter.decision == .app(app(chrome)))
        arbiter.update(music: nil, apps: [app(chrome), app(safari)], running: running, enabled: true, now: t0 + 7)
        #expect(arbiter.decision == .app(app(safari)))
    }
}

@Suite("Audio activity")
struct AudioActivityTests {
    @Test func helperProcessesBelongToTheirApp() {
        #expect(AudioActivityMonitor.appBundleID(forHelper: "com.google.Chrome.helper") == "com.google.Chrome")
        #expect(AudioActivityMonitor.appBundleID(forHelper: "com.google.Chrome.helper.renderer") == "com.google.Chrome")
        #expect(AudioActivityMonitor.appBundleID(forHelper: "com.microsoft.edgemac.helper") == "com.microsoft.edgemac")
        #expect(AudioActivityMonitor.appBundleID(forHelper: "com.anthropic.claudefordesktop.Helper") == "com.anthropic.claudefordesktop")
        #expect(AudioActivityMonitor.appBundleID(forHelper: "com.apple.Safari") == nil)
        #expect(AudioActivityMonitor.appBundleID(forHelper: ".helper") == nil)
    }
}
