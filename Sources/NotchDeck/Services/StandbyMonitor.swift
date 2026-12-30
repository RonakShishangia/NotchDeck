import AppKit

/// Shows a clock in the closed notch after the Mac has been left alone for a while. Off until you turn it on.
///
/// macOS tells any app how long it has been since the last key or click, but never which, so it needs no permission.
/// It doesn't keep the display awake.
@MainActor
final class StandbyMonitor: ObservableObject {
    static let delays = [1, 2, 5, 10]

    @Published var isEnabled: Bool = UserDefaults.standard.bool(forKey: "standby") {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "standby")
            start()
        }
    }
    @Published var minutes: Int = UserDefaults.standard.object(forKey: "standbyMinutes") as? Int ?? 2 {
        didSet { UserDefaults.standard.set(minutes, forKey: "standbyMinutes") }
    }

    /// Whether something is on screen that a clock shouldn't cover, such as a full-screen film.
    var isBusy: (() -> Bool)?
    var onChange: ((Bool) -> Void)?

    private var isShowing = false
    private var timer: Timer?

    static func shouldShow(idle: TimeInterval, minutes: Int, isBusy: Bool) -> Bool {
        !isBusy && idle >= TimeInterval(max(1, minutes) * 60)
    }

    func start() {
        timer?.invalidate()
        timer = nil
        guard isEnabled else {
            show(false)
            return
        }
        schedule()
    }

    /// The pointer moved: no need to wait for the next check.
    func wake() {
        guard isShowing else { return }
        show(false)
        schedule()
    }

    /// Every 15 seconds while waiting, every second while the clock shows, so it leaves as soon as you're back.
    private func schedule() {
        timer?.invalidate()
        let interval: TimeInterval = isShowing ? 1 : 15
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.check() }
        }
        timer.tolerance = interval / 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func check() {
        // Any kind of input at all.
        guard let anything = CGEventType(rawValue: ~0) else { return }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anything)
        let show = Self.shouldShow(idle: idle, minutes: minutes, isBusy: isBusy?() ?? false)
        guard show != isShowing else { return }
        self.show(show)
        schedule()
    }

    private func show(_ showing: Bool) {
        guard showing != isShowing else { return }
        isShowing = showing
        onChange?(showing)
    }
}
