import CoreVideo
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

@Suite("Live video")
struct LiveVideoTests {
    /// A grid where only the cells inside `box` (in grid cells) change between frames.
    private func frames(changing box: (x: Range<Int>, y: Range<Int>), count: Int) -> [[UInt8]] {
        (0..<count).map { frame in
            (0..<(MotionCrop.rows * MotionCrop.columns)).map { index in
                let x = index % MotionCrop.columns
                let y = index / MotionCrop.columns
                return box.x.contains(x) && box.y.contains(y) ? UInt8((frame * 40) % 256) : 100
            }
        }
    }

    @Test func theCropFindsTheMovingVideo() throws {
        var motion = MotionCrop()
        // A 16:9-ish video in the left two-thirds of a browser window, below the toolbar.
        for (index, grid) in frames(changing: (2..<32, 4..<21), count: 60).enumerated() {
            motion.add(grid)
            if index % 15 == 14 { motion.evaluate() }
        }
        let crop = try #require(motion.crop)
        #expect(abs(crop.minX - 2.0 / 48) < 0.001)
        #expect(abs(crop.maxX - 32.0 / 48) < 0.001)
        #expect(abs(crop.minY - 4.0 / 27) < 0.001)
        #expect(abs(crop.maxY - 21.0 / 27) < 0.001)
    }

    @Test func noMotionOrTinyMotionKeepsTheWholeWindow() {
        var motion = MotionCrop()
        for grid in frames(changing: (0..<0, 0..<0), count: 30) { motion.add(grid) }
        motion.evaluate()
        motion.evaluate()
        #expect(motion.crop == nil)

        // A small spinner is not a video.
        for (index, grid) in frames(changing: (20..<23, 10..<13), count: 60).enumerated() {
            motion.add(grid)
            if index % 15 == 14 { motion.evaluate() }
        }
        #expect(motion.crop == nil)
    }

    @Test func aFullScreenVideoShowsTheWholeWindow() {
        var motion = MotionCrop()
        for (index, grid) in frames(changing: (0..<48, 0..<27), count: 60).enumerated() {
            motion.add(grid)
            if index % 15 == 14 { motion.evaluate() }
        }
        #expect(motion.crop == nil)
    }

    @Test func gridSamplesBrightnessFromAFrame() throws {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, 96, 54, kCVPixelFormatType_32BGRA, nil, &buffer)
        let pixelBuffer = try #require(buffer)
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        let base = try #require(CVPixelBufferGetBaseAddress(pixelBuffer)).assumingMemoryBound(to: UInt8.self)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        for y in 0..<54 {
            for x in 0..<96 {
                // White left half, black right half.
                let value: UInt8 = x < 48 ? 255 : 0
                let pixel = base + y * bytesPerRow + x * 4
                pixel[0] = value
                pixel[1] = value
                pixel[2] = value
                pixel[3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        let grid = try #require(MotionCrop.grid(from: pixelBuffer))
        #expect(grid.count == MotionCrop.rows * MotionCrop.columns)
        #expect(grid[0] > 250)
        #expect(grid[MotionCrop.columns - 1] < 5)
    }

    @Test func theLargestNormalWindowOnScreenIsChosen() {
        let chrome = "com.google.Chrome"
        let windows = [
            LiveVideo.WindowCandidate(
                id: 1, bundleID: chrome, frame: CGRect(x: 0, y: 0, width: 1400, height: 900), layer: 0, isOnScreen: false),
            LiveVideo.WindowCandidate(
                id: 2, bundleID: chrome, frame: CGRect(x: 0, y: 0, width: 1000, height: 700), layer: 0, isOnScreen: true),
            LiveVideo.WindowCandidate(
                id: 3, bundleID: chrome, frame: CGRect(x: 0, y: 0, width: 300, height: 30), layer: 0, isOnScreen: true),
            LiveVideo.WindowCandidate(
                id: 4, bundleID: chrome, frame: CGRect(x: 0, y: 0, width: 1600, height: 1000), layer: 3, isOnScreen: true),
            LiveVideo.WindowCandidate(
                id: 5, bundleID: "com.apple.Safari", frame: CGRect(x: 0, y: 0, width: 1800, height: 1100), layer: 0, isOnScreen: true),
        ]
        #expect(LiveVideo.bestWindow(windows, bundleID: chrome)?.id == 2)
        #expect(LiveVideo.bestWindow(windows, bundleID: "org.videolan.vlc") == nil)
    }

    @Test func theCropIsFlippedForCoreAnimation() {
        // Core Animation measures contentsRect from the bottom of the image.
        let top = CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.3)
        #expect(LiveVideo.layerContentsRect(forTopLeft: top) == CGRect(x: 0.1, y: 0.5, width: 0.5, height: 0.3))
    }
}
