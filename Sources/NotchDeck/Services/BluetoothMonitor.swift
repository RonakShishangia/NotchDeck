import IOBluetooth
import SwiftUI

/// Turns connections and disconnections into pop-ups, without repeating a device that drops out for a moment.
struct BluetoothAlerts {
    struct Device: Equatable {
        enum Kind { case audio, keyboard, pointer, phone, other }

        var id: String
        var name: String
        var kind: Kind

        var symbol: String {
            switch kind {
            case .audio: "headphones"
            case .keyboard: "keyboard.fill"
            case .pointer: "computermouse.fill"
            case .phone: "iphone"
            case .other: "dot.radiowaves.left.and.right"
            }
        }
    }

    /// Turning the monitor on reports every device that's already connected. That isn't news.
    static let settling: TimeInterval = 3
    /// A device that reconnects this soon after dropping out isn't announced again.
    static let flicker: TimeInterval = 15

    private let started: Date
    private var connected: Set<String> = []
    private var lastSeen: [String: Date] = [:]

    init(started: Date) {
        self.started = started
    }

    mutating func connected(_ device: Device, at now: Date) -> Peek? {
        guard connected.insert(device.id).inserted else { return nil }
        let isFlicker = lastSeen[device.id].map { now.timeIntervalSince($0) < Self.flicker } ?? false
        guard now.timeIntervalSince(started) >= Self.settling, !isFlicker else { return nil }
        return peek(device, String(localized: "Connected"), tint: Theme.airdrop)
    }

    mutating func disconnected(_ device: Device, at now: Date) -> Peek? {
        guard connected.remove(device.id) != nil else { return nil }
        let isFlicker = lastSeen[device.id].map { now.timeIntervalSince($0) < Self.flicker } ?? false
        lastSeen[device.id] = now
        return isFlicker ? nil : peek(device, String(localized: "Disconnected"), tint: Color(white: 0.35))
    }

    private func peek(_ device: Device, _ state: String, tint: Color) -> Peek {
        Peek(symbol: device.symbol, title: device.name, subtitle: state, tint: tint, glyph: .white, topic: "bluetooth.\(device.id)")
    }
}

/// Shows when headphones, a mouse or another paired device connects or disconnects. Off until you turn it on,
/// because macOS asks for Bluetooth access. It never scans for devices: macOS reports the ones already paired.
@MainActor
final class BluetoothMonitor: NSObject, ObservableObject {
    @Published var isEnabled: Bool = UserDefaults.standard.bool(forKey: "bluetoothAlerts") {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: "bluetoothAlerts")
            isEnabled ? start() : stop()
        }
    }

    var onAlert: ((Peek) -> Void)?

    private var alerts = BluetoothAlerts(started: .distantPast)
    private var connections: IOBluetoothUserNotification?
    private var disconnections: [String: IOBluetoothUserNotification] = [:]

    func start() {
        guard isEnabled, connections == nil else { return }
        alerts = BluetoothAlerts(started: Date())
        connections = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(deviceConnected(_:device:)))
        if connections == nil { Log.system.error("Bluetooth connections can't be observed") }
    }

    private func stop() {
        connections?.unregister()
        connections = nil
        disconnections.values.forEach { $0.unregister() }
        disconnections = [:]
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard let info = Self.info(device) else { return }
        disconnections[info.id]?.unregister()
        disconnections[info.id] = device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        if let peek = alerts.connected(info, at: Date()) { onAlert?(peek) }
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard let info = Self.info(device) else { return }
        disconnections.removeValue(forKey: info.id)?.unregister()
        if let peek = alerts.disconnected(info, at: Date()) { onAlert?(peek) }
    }

    private static func info(_ device: IOBluetoothDevice) -> BluetoothAlerts.Device? {
        guard let id = device.addressString, let name = device.name, !name.isEmpty else { return nil }
        return BluetoothAlerts.Device(
            id: id, name: name, kind: kind(major: Int(device.deviceClassMajor), minor: Int(device.deviceClassMinor)))
    }

    /// Bluetooth's own device classes. For peripherals, the minor class says keyboard (0x10) or pointer (0x20).
    nonisolated static func kind(major: Int, minor: Int) -> BluetoothAlerts.Device.Kind {
        switch major {
        case kBluetoothDeviceClassMajorAudio: .audio
        case kBluetoothDeviceClassMajorPhone: .phone
        case kBluetoothDeviceClassMajorPeripheral: minor & 0x10 != 0 ? .keyboard : (minor & 0x20 != 0 ? .pointer : .other)
        default: .other
        }
    }
}
