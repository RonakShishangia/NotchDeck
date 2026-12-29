import AppKit
import Testing

@testable import NotchDeck

@Suite("Battery alerts")
struct PowerAlertTests {
    private func battery(_ percent: Int, plugged: Bool = false) -> BatteryInfo {
        BatteryInfo(level: Double(percent) / 100, isCharging: plugged, isPluggedIn: plugged)
    }

    @Test func startingUpIsNotAnAlert() {
        var plugged = PowerAlerts()
        #expect(plugged.update(battery(50, plugged: true)) == nil)
        var low = PowerAlerts()
        #expect(low.update(battery(12)) == nil)
        #expect(low.update(battery(11)) == nil)
    }

    @Test func pluggingInAlertsOnce() {
        var alerts = PowerAlerts()
        _ = alerts.update(battery(62))
        #expect(alerts.update(battery(62, plugged: true)) == .pluggedIn(battery(62, plugged: true)))
        #expect(alerts.update(battery(63, plugged: true)) == nil)
        #expect(alerts.update(battery(63)) == nil, "unplugging is something you just did yourself")
    }

    @Test func lowBatteryAlertsOncePerDischarge() {
        var alerts = PowerAlerts()
        _ = alerts.update(battery(22))
        #expect(alerts.update(battery(21)) == nil)
        #expect(alerts.update(battery(20)) == .low(percent: 20))
        #expect(alerts.update(battery(19)) == nil)
        #expect(alerts.update(battery(21)) == nil)
        #expect(alerts.update(battery(20)) == nil)
        _ = alerts.update(battery(20, plugged: true))
        _ = alerts.update(battery(24))
        #expect(alerts.update(battery(18)) == .low(percent: 18))
    }

    @Test func aMacWithoutABatteryNeverAlerts() {
        var alerts = PowerAlerts()
        #expect(alerts.update(nil) == nil)
        #expect(alerts.update(nil) == nil)
    }
}

@Suite("Focus and break")
@MainActor
struct FocusTests {
    @Test func focusAndBreakSetTheirOwnLengths() {
        let timer = TimerController()
        timer.startFocus()
        #expect(timer.mode == .focus && timer.isRunning && timer.duration == 1_500)
        timer.startBreak()
        #expect(timer.mode == .rest && timer.isRunning && timer.duration == 300)
        timer.reset()
        #expect(!timer.isRunning)
    }

    @Test func choosingAPresetLeavesFocus() {
        let timer = TimerController()
        timer.startFocus()
        timer.set(minutes: 5)
        #expect(timer.mode == .timer)
        timer.reset()
    }

    @Test func eachEndOffersTheOther() {
        #expect(TimerMode.timer.finishedPeek.action == nil)
        #expect(TimerMode.focus.finishedPeek.action == .startBreak)
        #expect(TimerMode.rest.finishedPeek.action == .startFocus)
        for mode in [TimerMode.timer, .focus, .rest] {
            #expect(NSImage(systemSymbolName: mode.symbol, accessibilityDescription: nil) != nil)
        }
    }
}
