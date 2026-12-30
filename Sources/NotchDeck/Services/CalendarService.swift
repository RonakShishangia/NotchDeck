import AppKit
@preconcurrency import EventKit

/// The parts of a calendar event NotchDeck uses.
struct UpcomingEvent: Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var link: URL?
    /// Has a call link or other people in it, so it's worth a heads-up. A block of time for yourself isn't.
    var isMeeting: Bool
}

extension UpcomingEvent {
    static let topic = "meeting"

    /// "Now", "In 12 min" or "3:30 PM".
    func timing(now: Date) -> String {
        let minutes = Int((start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return String(localized: "Now") }
        return minutes < 60 ? String(localized: "In \(minutes) min") : start.formatted(date: .omitted, time: .shortened)
    }

    func peek(title: String, now: Date = Date()) -> Peek {
        let minutes = max(1, Int((start.timeIntervalSince(now) / 60).rounded(.up)))
        return Peek(
            symbol: link == nil ? "calendar" : "video.fill", title: title,
            subtitle: String(localized: "In \(minutes) min · \(start.formatted(date: .omitted, time: .shortened))"), tint: Theme.airdrop,
            glyph: .white,
            priority: .important, duration: 7, topic: Self.topic, action: link.map(Peek.Action.join))
    }
}

/// What to show now, and when to look again. Pure, so it can be tested without a calendar.
struct MeetingPlan: Equatable {
    static let headsUp: TimeInterval = 5 * 60
    /// A meeting stays on Home, with its Join button, for this long after it starts.
    static let lateJoin: TimeInterval = 10 * 60

    /// The event on Home.
    var next: UpcomingEvent?
    /// The meeting counting down in the closed notch: from five minutes before until it starts.
    var countdown: UpcomingEvent?
    /// The next moment either of those changes.
    var nextChange: Date?

    init(events: [UpcomingEvent], now: Date) {
        let current = events.filter { min($0.end, $0.start + Self.lateJoin) > now }.sorted { $0.start < $1.start }
        // A meeting about to start matters more than one that already has.
        next = current.first { $0.start > now && $0.start - Self.headsUp <= now } ?? current.first
        countdown = current.first { $0.isMeeting && $0.start > now && $0.start - Self.headsUp <= now }
        nextChange =
            current
            .flatMap { [$0.start - Self.headsUp, $0.start, min($0.end, $0.start + Self.lateJoin)] }
            .filter { $0 > now }
            .min()
    }
}

/// Reads the next event from the Calendar database on this Mac. Off until you turn it on. It never changes
/// anything, and nothing is stored or sent.
@MainActor
final class CalendarService: ObservableObject {
    enum Access { case notDetermined, granted, denied }

    @Published private(set) var plan = MeetingPlan(events: [], now: .distantPast)
    @Published private(set) var access: Access = .notDetermined
    @Published var isEnabled: Bool = UserDefaults.standard.bool(forKey: "calendarEnabled") {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: "calendarEnabled")
            isEnabled ? start() : stop()
        }
    }
    /// Shows "Meeting" instead of the title, for shared screens.
    @Published var hidesTitles: Bool = UserDefaults.standard.bool(forKey: "calendarHidesTitles") {
        didSet { UserDefaults.standard.set(hidesTitles, forKey: "calendarHidesTitles") }
    }

    var onHeadsUp: ((UpcomingEvent) -> Void)?
    var onHeadsUpOver: (() -> Void)?

    private var store: EKEventStore?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?
    private var announced: Set<String> = []

    func displayTitle(_ event: UpcomingEvent) -> String {
        hidesTitles || event.title.isEmpty ? (event.isMeeting ? String(localized: "Meeting") : String(localized: "Event")) : event.title
    }

    func start() {
        guard isEnabled, store == nil else { return }
        let store = EKEventStore()
        self.store = store
        observe(.default, .EKEventStoreChanged)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification)
        observe(.default, .NSSystemClockDidChange)
        refreshAccess()
        if access == .notDetermined {
            store.requestFullAccessToEvents { [weak self] _, error in
                if let error { Log.system.error("Calendar access failed: \(error.localizedDescription, privacy: .public)") }
                Task { @MainActor in self?.refresh() }
            }
        } else {
            refresh()
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers = []
        store = nil
        announced = []
        plan = MeetingPlan(events: [], now: .distantPast)
        onHeadsUpOver?()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        observers.append((center, token))
    }

    /// Checks silently; never shows a prompt.
    func refreshAccess() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .notDetermined
        default: access = .denied
        }
    }

    func refresh() {
        refreshAccess()
        guard let store, access == .granted else {
            timer?.invalidate()
            plan = MeetingPlan(events: [], now: .distantPast)
            return
        }
        let now = Date()
        let range = store.predicateForEvents(withStart: now, end: now + 24 * 3600, calendars: nil)
        update(events: store.events(matching: range).compactMap(Self.upcoming), now: now)
    }

    private func update(events: [UpcomingEvent], now: Date) {
        let latest = MeetingPlan(events: events, now: now)
        if latest != plan { plan = latest }
        if let meeting = latest.countdown {
            // Moving a meeting gives it a new heads-up; editing its notes doesn't.
            let key = "\(meeting.id)|\(meeting.start.timeIntervalSinceReferenceDate)"
            if announced.insert(key).inserted { onHeadsUp?(meeting) }
        } else {
            onHeadsUpOver?()
        }

        // One timer, for the next moment something changes. At least twice a day, to look at the next 24 hours.
        timer?.invalidate()
        let next = min(latest.nextChange ?? .distantFuture, now + 12 * 3600)
        let timer = Timer(fire: next + 0.05, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private static func upcoming(_ event: EKEvent) -> UpcomingEvent? {
        guard !event.isAllDay, event.status != .canceled, let start = event.startDate, let end = event.endDate else { return nil }
        let attendees = event.attendees ?? []
        guard attendees.first(where: \.isCurrentUser)?.participantStatus != .declined else { return nil }
        let link = MeetingLink.find(url: event.url, location: event.location, notes: event.notes)
        return UpcomingEvent(
            id: event.calendarItemIdentifier, title: event.title ?? "", start: start, end: end, link: link,
            isMeeting: link != nil || attendees.contains { !$0.isCurrentUser })
    }

    #if DEBUG
        /// A sample event for `--snapshot` renders.
        func debugShowSample(_ events: [UpcomingEvent], now: Date = Date()) {
            plan = MeetingPlan(events: events, now: now)
        }
    #endif
}
