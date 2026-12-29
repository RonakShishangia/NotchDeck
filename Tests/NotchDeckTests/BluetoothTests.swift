import AppKit
import Testing

@testable import NotchDeck

@Suite("Bluetooth alerts")
struct BluetoothAlertTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private let buds = BluetoothAlerts.Device(id: "00-11", name: "Sam's Buds", kind: .audio)

    @Test func devicesAlreadyConnectedAreNotNews() {
        var alerts = BluetoothAlerts(started: start)
        #expect(alerts.connected(buds, at: start + 0.5) == nil)
        #expect(alerts.disconnected(buds, at: start + 60)?.subtitle == "Disconnected")
    }

    @Test func aConnectionIsAnnouncedOnce() {
        var alerts = BluetoothAlerts(started: start)
        #expect(alerts.connected(buds, at: start + 60)?.title == "Sam's Buds")
        #expect(alerts.connected(buds, at: start + 61) == nil)
    }

    @Test func aFlickeringDeviceStaysQuiet() {
        var alerts = BluetoothAlerts(started: start)
        _ = alerts.connected(buds, at: start + 60)
        #expect(alerts.disconnected(buds, at: start + 100) != nil)
        #expect(alerts.connected(buds, at: start + 104) == nil)
        #expect(alerts.disconnected(buds, at: start + 108) == nil)
        #expect(alerts.connected(buds, at: start + 200) != nil)
    }

    @Test func deviceClassesPickTheIcon() {
        #expect(BluetoothMonitor.kind(major: 4, minor: 6) == .audio)
        #expect(BluetoothMonitor.kind(major: 5, minor: 0x10) == .keyboard)
        #expect(BluetoothMonitor.kind(major: 5, minor: 0x20) == .pointer)
        #expect(BluetoothMonitor.kind(major: 1, minor: 3) == .other)
        for kind in [BluetoothAlerts.Device.Kind.audio, .keyboard, .pointer, .phone, .other] {
            let symbol = BluetoothAlerts.Device(id: "", name: "", kind: kind).symbol
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }
    }
}
