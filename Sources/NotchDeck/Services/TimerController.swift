import Foundation

/// What the countdown is for. Focus and Break are 25 and 5 minutes; neither starts the other by itself.
enum TimerMode: Equatable {
    case timer, focus, rest

    static let focusMinutes = 25
    static let restMinutes = 5

    var title: String {
        switch self {
        case .timer: String(localized: "Timer")
        case .focus: String(localized: "Focus")
        case .rest: String(localized: "Break")
        }
    }

    var symbol: String {
        switch self {
        case .timer: "timer"
        case .focus: "scope"
        case .rest: "cup.and.saucer.fill"
        }
    }

    /// The pop-up when the countdown ends.
    var finishedPeek: Peek {
        switch self {
        case .timer:
            Peek(
                symbol: symbol, title: String(localized: "Time's up"), subtitle: String(localized: "Your timer has finished"),
                priority: .important, duration: 5, topic: "timer")
        case .focus:
            Peek(
                symbol: symbol, title: String(localized: "Focus finished"),
                subtitle: String(localized: "Hover for a \(Self.restMinutes) minute break"), priority: .important,
                duration: 7, topic: "timer", action: .startBreak)
        case .rest:
            Peek(
                symbol: symbol, title: String(localized: "Break's over"), subtitle: String(localized: "Hover to focus again"),
                priority: .important, duration: 7,
                topic: "timer", action: .startFocus)
        }
    }
}

@MainActor
final class TimerController: ObservableObject {
    @Published private(set) var duration: TimeInterval = 5 * 60
    @Published private(set) var remaining: TimeInterval = 5 * 60
    @Published private(set) var isRunning = false

    @Published private(set) var mode: TimerMode = .timer

    var onFinish: (@MainActor (TimerMode) -> Void)?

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

    func startFocus() {
        begin(.focus, minutes: TimerMode.focusMinutes)
    }

    func startBreak() {
        begin(.rest, minutes: TimerMode.restMinutes)
    }

    private func begin(_ mode: TimerMode, minutes: Int) {
        set(minutes: minutes)
        self.mode = mode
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
        mode = .timer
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
            onFinish?(mode)
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
        endDate = nil
        isRunning = false
    }
}
