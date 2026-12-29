import AppKit
import CoreGraphics
import Foundation
import Testing

@testable import NotchDeck

@Suite("Notch model")
@MainActor
struct NotchModelTests {
    private func makeModel() -> NotchModel {
        let model = NotchModel()
        model.notchSize = CGSize(width: 191, height: 32)
        return model
    }

    @Test func idleNotchIsJustTheHardwareNotch() {
        let model = makeModel()
        model.liveActivity = .none
        #expect(model.collapsedSize == CGSize(width: 191, height: 32))
    }

    @Test func hidingFromScreenSharingIsRemembered() {
        let key = "hidesFromScreenSharing"
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }

        UserDefaults.standard.removeObject(forKey: key)
        #expect(!NotchModel().hidesFromScreenSharing)
        NotchModel().hidesFromScreenSharing = true
        #expect(NotchModel().hidesFromScreenSharing)
    }

    @Test func hiddenPanelIsLeftOutOfCaptures() {
        let panel = NotchPanel(size: CGSize(width: 100, height: 40))
        #expect(!panel.isHiddenFromCapture)
        panel.isHiddenFromCapture = true
        #expect(panel.sharingType == .none)
        panel.isHiddenFromCapture = false
        #expect(panel.sharingType == .readOnly)
    }

    @Test func liveActivitiesWidenTheNotch() {
        let model = makeModel()
        model.liveActivity = .media
        #expect(model.collapsedSize == CGSize(width: 191 + 2 * (32 + 10), height: 32))
        model.liveActivity = .timer
        #expect(model.collapsedSize == CGSize(width: 191 + 2 * (32 + 26), height: 32))
    }

    @Test func peekDropsBelowTheNotch() {
        let model = makeModel()
        model.debugShowPeek(Peek(symbol: "music.note", title: "Title", subtitle: nil))
        #expect(model.collapsedSize.height == 72)
        #expect(model.collapsedSize.width == 361)
    }

    @Test func passingPeeksAreSuppressedWhileOpen() {
        let model = makeModel()
        model.isExpanded = true
        model.showPeek(Peek(symbol: "music.note", title: "Low Tide"))
        #expect(model.peek == nil)
        model.showPeek(Peek(symbol: "timer", title: "Time's up", priority: .important))
        #expect(model.peek?.title == "Time's up")
    }

    @Test func everyTabHasATitleAndASymbol() {
        for tab in NotchTab.allCases {
            #expect(!tab.title.isEmpty)
            #expect(NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil) != nil, "missing SF Symbol \(tab.symbol)")
        }
    }
}

@Suite("Timer")
@MainActor
struct TimerControllerTests {
    @Test func formatsMinutesAndHours() {
        #expect(TimerController.format(0) == "0:00")
        #expect(TimerController.format(65) == "1:05")
        #expect(TimerController.format(59.2) == "1:00", "rounds up so the display never shows 0:00 early")
        #expect(TimerController.format(3_725) == "1:02:05")
    }

    @Test func presetsResetTheCountdown() {
        let timer = TimerController()
        timer.set(minutes: 25)
        #expect(timer.duration == 1_500)
        #expect(timer.remaining == 1_500)
        #expect(timer.progress == 0)
        #expect(!timer.isRunning)
    }

    @Test func addingTimeExtendsTheDuration() {
        let timer = TimerController()
        timer.set(minutes: 5)
        timer.add(minutes: 1)
        #expect(timer.remaining == 360)
        #expect(timer.duration == 360)
    }

    @Test func startPauseAndReset() {
        let timer = TimerController()
        timer.set(minutes: 1)
        timer.start()
        #expect(timer.isRunning)
        timer.pause()
        #expect(!timer.isRunning)
        #expect(timer.remaining > 59 && timer.remaining <= 60)
        timer.reset()
        #expect(timer.remaining == 60)
    }
}

@Suite("Now playing")
struct NowPlayingTests {
    private func track(playing: Bool, position: Double = 30, duration: Double = 200, at date: Date) -> NowPlaying {
        NowPlaying(
            source: .music, title: "Low Tide", artist: "Saltwater Radio", album: "Harbour Lights",
            duration: duration, position: position, isPlaying: playing, artworkURL: nil, fetchedAt: date
        )
    }

    @Test func playheadAdvancesWhilePlaying() {
        let fetched = Date(timeIntervalSinceReferenceDate: 0)
        let playing = track(playing: true, at: fetched)
        #expect(playing.position(at: fetched.addingTimeInterval(10)) == 40)
    }

    @Test func playheadNeverPassesTheEnd() {
        let fetched = Date(timeIntervalSinceReferenceDate: 0)
        let playing = track(playing: true, position: 195, at: fetched)
        #expect(playing.position(at: fetched.addingTimeInterval(60)) == 200)
    }

    @Test func pausedPlayheadStaysPut() {
        let fetched = Date(timeIntervalSinceReferenceDate: 0)
        let paused = track(playing: false, at: fetched)
        #expect(paused.position(at: fetched.addingTimeInterval(60)) == 30)
    }

    @Test func trackKeyIdentifiesTheSong() {
        let date = Date()
        #expect(track(playing: true, at: date).trackKey == track(playing: false, position: 99, at: date).trackKey)
    }
}
