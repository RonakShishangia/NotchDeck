import CoreGraphics
import Testing

@testable import NotchDeck

/// Frames as a 1470×956 MacBook display with a notch reports them; the menu bar is 33 pt tall.
@Suite("Full-screen detection")
struct FullScreenDetectorTests {
    private let display = CGRect(x: 0, y: 0, width: 1470, height: 956)
    private let topInset: CGFloat = 33
    private let notchDeck: pid_t = 1
    private let chrome: pid_t = 100
    private let whatsApp: pid_t = 200
    private let notes: pid_t = 300

    private func window(_ pid: pid_t, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, layer: Int = 0) -> ScreenWindow {
        ScreenWindow(ownerPID: pid, layer: layer, bounds: CGRect(x: x, y: y, width: width, height: height))
    }

    private func detect(_ windows: [ScreenWindow], front: pid_t? = 100) -> Set<pid_t> {
        FullScreenDetector.fullScreenApps(windows: windows, display: display, topInset: topInset, frontmostPID: front, ownPID: notchDeck)
    }

    @Test func fullScreenSpaceBelowTheNotch() {
        // A full-screen Space measured on macOS 27: the app's window and its toolbar strip, nothing else.
        let windows = [window(chrome, 0, 33, 1470, 32), window(chrome, 0, 33, 1470, 923)]
        #expect(detect(windows) == [chrome])
    }

    @Test func fullScreenSpaceOnADisplayWithoutANotch() {
        #expect(detect([window(chrome, 0, 0, 1470, 956)]) == [chrome])
    }

    @Test func maximizedWindowOnTheDesktopIsNotFullScreen() {
        // Same frame as full screen, but other apps' windows are on screen behind it.
        let windows = [window(chrome, 0, 33, 1470, 923), window(whatsApp, 300, 200, 800, 600)]
        #expect(detect(windows).isEmpty)
    }

    @Test func regularWindowIsNotFullScreen() {
        #expect(detect([window(chrome, 200, 424, 500, 332)]).isEmpty)
    }

    @Test func splitViewCountsBothApps() {
        let windows = [window(chrome, 0, 33, 731, 923), window(notes, 739, 33, 731, 923)]
        #expect(detect(windows) == [chrome, notes])
    }

    @Test func twoAppsThatDontTileAreNotSplitView() {
        let windows = [window(chrome, 0, 33, 1470, 923), window(notes, 739, 300, 600, 400)]
        #expect(detect(windows).isEmpty)
    }

    @Test func threeAppsAreNeverFullScreen() {
        let windows = [window(chrome, 0, 33, 500, 923), window(notes, 500, 33, 500, 923), window(whatsApp, 1000, 33, 470, 923)]
        #expect(detect(windows).isEmpty)
    }

    @Test func ownFullScreenModeCoversTheMenuBar() {
        // A player or game with its own full-screen window, over a desktop with other windows on it.
        let windows = [window(chrome, 0, 0, 1470, 956, layer: 25), window(whatsApp, 300, 200, 800, 600)]
        #expect(detect(windows) == [chrome])
        #expect(detect(windows, front: whatsApp).isEmpty, "only the app in front can take over the display")
    }

    @Test func notchDecksOwnWindowsAreIgnored() {
        let windows = [window(chrome, 0, 33, 1470, 923), window(notchDeck, 300, 200, 600, 400)]
        #expect(detect(windows) == [chrome])
        #expect(detect([window(notchDeck, 0, 0, 1470, 956)], front: notchDeck).isEmpty)
    }

    @Test func smallWindowsDontCount() {
        // Tooltips and status bubbles from other apps don't make a full-screen Space look like a desktop.
        let windows = [window(chrome, 0, 33, 1470, 923), window(whatsApp, 600, 900, 220, 22)]
        #expect(detect(windows) == [chrome])
    }

    @Test func windowsOnOtherDisplaysAreIgnored() {
        let external = [window(whatsApp, 1470, 0, 1920, 1080)]
        #expect(detect([window(chrome, 0, 33, 1470, 923)] + external) == [chrome])
        #expect(detect([window(chrome, 1470, 0, 1920, 1080)]).isEmpty)
    }
}

@Suite("Closed-notch activity")
struct LiveActivityTests {
    private let chrome = LiveActivity.Playback(bundleID: "com.google.Chrome", isPlaying: true)
    private let spotify = LiveActivity.Playback(bundleID: "com.spotify.client", isPlaying: true)

    @Test func playbackShowsBesideTheNotch() {
        #expect(LiveActivity.resolve(playback: chrome, timerRunning: false, enabled: true, fullScreenApps: []) == .media)
    }

    @Test func fullScreenAppsOwnPlaybackIsHidden() {
        #expect(LiveActivity.resolve(playback: chrome, timerRunning: false, enabled: true, fullScreenApps: ["com.google.Chrome"]) == .none)
    }

    @Test func otherAppsPlaybackStillShowsInFullScreen() {
        #expect(
            LiveActivity.resolve(playback: spotify, timerRunning: false, enabled: true, fullScreenApps: ["com.google.Chrome"]) == .media)
    }

    @Test func timerStillShowsInFullScreen() {
        #expect(LiveActivity.resolve(playback: chrome, timerRunning: true, enabled: true, fullScreenApps: ["com.google.Chrome"]) == .timer)
        #expect(LiveActivity.resolve(playback: nil, timerRunning: true, enabled: true, fullScreenApps: ["com.google.Chrome"]) == .timer)
    }

    @Test func pausedPlaybackAndTheSettingHideIt() {
        let paused = LiveActivity.Playback(bundleID: "com.spotify.client", isPlaying: false)
        #expect(LiveActivity.resolve(playback: paused, timerRunning: false, enabled: true, fullScreenApps: []) == .none)
        #expect(LiveActivity.resolve(playback: spotify, timerRunning: true, enabled: false, fullScreenApps: []) == .none)
    }
}
