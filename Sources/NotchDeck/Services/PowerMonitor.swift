import Foundation
import IOKit.ps

/// Decides when a change in the battery is worth a pop-up: plugging in, and running low once per discharge.
struct PowerAlerts {
    enum Alert: Equatable {
        case pluggedIn(BatteryInfo), low(percent: Int)

        var peek: Peek {
            switch self {
            case .pluggedIn(let battery):
                Peek(
                    symbol: "bolt.fill",
                    title: battery.percent >= 100 ? String(localized: "Fully charged") : String(localized: "Plugged in"),
                    subtitle: "\(battery.percent)%",
                    tint: Theme.success, topic: "power")
            case .low(let percent):
                Peek(
                    symbol: "battery.25percent", title: String(localized: "Battery low"), subtitle: String(localized: "\(percent)% left"),
                    tint: Theme.failure, glyph: .white,
                    priority: .important, duration: 5, topic: "power")
            }
        }
    }

    static let lowPercent = 20
    /// The low alert comes back only after the battery has recovered to here, so it can't flicker around 20%.
    static let recoveredPercent = 30

    private var previous: BatteryInfo?
    private var warnedLow = false

    mutating func update(_ battery: BatteryInfo?) -> Alert? {
        guard let battery else {
            previous = nil
            return nil
        }
        defer { previous = battery }
        if battery.isPluggedIn || battery.percent >= Self.recoveredPercent { warnedLow = false }

        // The first reading is only where things stand, not something that just happened.
        guard let previous else {
            warnedLow = !battery.isPluggedIn && battery.percent <= Self.lowPercent
            return nil
        }
        if battery.isPluggedIn, !previous.isPluggedIn { return .pluggedIn(battery) }
        if !battery.isPluggedIn, battery.percent <= Self.lowPercent, !warnedLow {
            warnedLow = true
            return .low(percent: battery.percent)
        }
        return nil
    }
}

/// Listens for power changes. macOS sends them, so nothing is polled and the Mac isn't woken for this.
@MainActor
final class PowerMonitor: ObservableObject {
    @Published var isEnabled: Bool = UserDefaults.standard.object(forKey: "powerAlerts") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "powerAlerts")
            isEnabled ? start() : stop()
        }
    }

    var onAlert: ((PowerAlerts.Alert) -> Void)?

    private var alerts = PowerAlerts()
    private var source: CFRunLoopSource?

    func start() {
        guard isEnabled, source == nil else { return }
        alerts = PowerAlerts()
        _ = alerts.update(SystemStats.readBattery())
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource(
            { context in
                guard let context else { return }
                let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { monitor.check() }
            }, context)?.takeRetainedValue()
        guard let source else {
            Log.system.error("Power changes can't be observed")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
    }

    private func check() {
        if let alert = alerts.update(SystemStats.readBattery()) { onAlert?(alert) }
    }
}
