import Foundation

@MainActor
final class TimerController: ObservableObject {
    @Published private(set) var duration: TimeInterval = 5 * 60
    @Published private(set) var remaining: TimeInterval = 5 * 60
    @Published private(set) var isRunning = false

    var onFinish: (@MainActor () -> Void)?

    private var endDate: Date?
    private var ticker: Timer?

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(max(1 - remaining / duration, 0), 1)
    }

    var remainingText: String { Self.format(remaining) }

    static func format(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.up)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }

    func toggle() {
        isRunning ? pause() : start()
    }

    func start() {
        guard !isRunning else { return }
        if remaining <= 0 { remaining = duration }
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        ticker?.tolerance = 0.05
    }

    func start(minutes: Int) {
        set(minutes: minutes)
        start()
    }

    func pause() {
        guard isRunning else { return }
        if let endDate { remaining = max(0, endDate.timeIntervalSinceNow) }
        stopTicker()
    }

    func reset() {
        stopTicker()
        remaining = duration
    }

    func set(minutes: Int) {
        let wasRunning = isRunning
        stopTicker()
        duration = TimeInterval(minutes * 60)
        remaining = duration
        if wasRunning { start() }
    }

    func add(minutes: Int) {
        let extra = TimeInterval(minutes * 60)
        if isRunning, let endDate {
            self.endDate = endDate.addingTimeInterval(extra)
            remaining += extra
        } else {
            remaining += extra
        }
        duration = max(duration, remaining)
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 {
            stopTicker()
            remaining = 0
            onFinish?()
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
        endDate = nil
        isRunning = false
    }
}
