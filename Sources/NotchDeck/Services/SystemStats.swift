import Darwin
import Foundation
import IOKit.ps

struct BatteryInfo: Equatable {
    var level: Double
    var isCharging: Bool
    var isPluggedIn: Bool

    var percent: Int { Int((level * 100).rounded()) }

    var symbol: String {
        if isCharging { return "battery.100percent.bolt" }
        switch level {
        case 0.88...: return "battery.100percent"
        case 0.63..<0.88: return "battery.75percent"
        case 0.38..<0.63: return "battery.50percent"
        case 0.13..<0.38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

/// CPU load, memory, battery and thermal state. Sampled every two seconds, but only while the
/// notch is open: nothing on the collapsed notch shows these, so there's no reason to wake the Mac.
@MainActor
final class SystemStats: ObservableObject {
    @Published private(set) var cpu: Double = 0
    @Published private(set) var memoryFraction: Double = 0
    @Published private(set) var memoryUsedGB: Double = 0
    @Published private(set) var battery: BatteryInfo?
    @Published private(set) var thermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    let memoryTotalGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824

    var isVisible = false {
        didSet {
            guard isVisible != oldValue else { return }
            isVisible ? startSampling() : stopSampling()
        }
    }

    private var timer: Timer?
    private var previousTicks: [Double]?
    private let host = mach_host_self()

    var thermalText: String {
        switch thermalState {
        case .nominal: String(localized: "Normal")
        case .fair: String(localized: "Warm")
        case .serious: String(localized: "Hot")
        case .critical: String(localized: "Critical")
        @unknown default: String(localized: "Unknown")
        }
    }

    var thermalFraction: Double {
        switch thermalState {
        case .nominal: 0.25
        case .fair: 0.5
        case .serious: 0.75
        case .critical: 1
        @unknown default: 0
        }
    }

    init() {
        refresh()
    }

    private func startSampling() {
        refresh()
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopSampling() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        if let load = readCPU() { cpu = load }
        readMemory()
        let latest = Self.readBattery()
        if latest != battery { battery = latest }
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal != thermalState { thermalState = thermal }
    }

    private func readCPU() -> Double? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let ticks = [
            Double(info.cpu_ticks.0),  // user
            Double(info.cpu_ticks.1),  // system
            Double(info.cpu_ticks.2),  // idle
            Double(info.cpu_ticks.3),  // nice
        ]
        defer { previousTicks = ticks }
        guard let previous = previousTicks else { return nil }

        let user = ticks[0] - previous[0]
        let system = ticks[1] - previous[1]
        let idle = ticks[2] - previous[2]
        let nice = ticks[3] - previous[3]
        let total = user + system + idle + nice
        guard total > 0 else { return nil }
        return min(max((user + system + nice) / total, 0), 1)
    }

    private func readMemory() {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }

        // Same definition Activity Monitor uses for "Memory Used": app + wired + compressed.
        let pageSize = Double(getpagesize())
        let appPages = Double(stats.internal_page_count) - Double(stats.purgeable_count)
        let used = (appPages + Double(stats.wire_count) + Double(stats.compressor_page_count)) * pageSize
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        memoryUsedGB = used / 1_073_741_824
        memoryFraction = total > 0 ? min(used / total, 1) : 0
    }

    nonisolated static func readBattery() -> BatteryInfo? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                let current = description[kIOPSCurrentCapacityKey] as? Int,
                let maximum = description[kIOPSMaxCapacityKey] as? Int,
                maximum > 0
            else { continue }
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false
            let state = description[kIOPSPowerSourceStateKey] as? String
            return BatteryInfo(
                level: Double(current) / Double(maximum),
                isCharging: charging,
                isPluggedIn: state == kIOPSACPowerValue
            )
        }
        return nil
    }
}
