import SwiftUI

/// A short notification that grows out of the collapsed notch. In the open notch, an important one shows as a
/// banner, where its action can be clicked.
struct Peek: Equatable, Identifiable {
    enum Priority {
        /// Nice to know, such as a track change. Dropped if the notch is open or something important is showing.
        case passing
        /// Worth waiting for its turn, such as a finished timer.
        case important
    }

    /// What the banner's button does. The closed notch ignores clicks, so hovering the pop-up opens the notch first.
    enum Action: Equatable {
        case startBreak, startFocus
        case join(URL)
        case openApp(pid_t)
        case showFile(URL)
        case reply(Int64)

        var title: String {
            switch self {
            case .startBreak: String(localized: "Start break")
            case .startFocus: String(localized: "Start focus")
            case .join: String(localized: "Join")
            case .openApp: String(localized: "Open")
            case .showFile: String(localized: "Show")
            case .reply: String(localized: "Reply")
            }
        }
    }

    let id = UUID()
    var symbol: String
    var title: String
    var subtitle: String?
    var tint: Color = Theme.accent
    var glyph: Color = .black
    var priority: Priority = .passing
    var duration: TimeInterval = 3
    /// Pop-ups with the same topic replace each other instead of queueing up.
    var topic: String?
    var action: Action?
    /// From 0 to 1: shows a bar instead of a subtitle, for volume and brightness.
    var level: Double?
    /// The subtitle stays blurred until you point at it.
    var isPrivate = false

    /// What VoiceOver says when it appears. Text that's blurred on screen isn't read aloud either.
    var announcement: String {
        [title, isPrivate && subtitle != nil ? String(localized: "Hidden message") : subtitle].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Decides which pop-up shows and which wait. Knows nothing about time: the model calls `finish` when one is done.
struct PeekQueue: Equatable {
    private(set) var current: Peek?
    private(set) var waiting: [Peek] = []

    /// More than this and the oldest waiting pop-ups are out of date anyway.
    static let limit = 4

    mutating func add(_ peek: Peek, isOpen: Bool) {
        if let topic = peek.topic {
            if current?.topic == topic {
                current = peek
                return
            }
            if let index = waiting.firstIndex(where: { $0.topic == topic }) {
                waiting[index] = peek
                return
            }
        }
        switch peek.priority {
        case .passing:
            guard !isOpen, current?.priority != .important else { return }
            current = peek
        case .important:
            guard current?.priority == .important else {
                current = peek
                return
            }
            waiting.append(peek)
            if waiting.count > Self.limit { waiting.removeFirst() }
        }
    }

    /// The current pop-up is done: the next one takes its place.
    mutating func finish(_ id: UUID) {
        guard current?.id == id else { return }
        current = waiting.isEmpty ? nil : waiting.removeFirst()
    }

    /// Removes everything about a topic, for example a meeting that was cancelled.
    mutating func remove(topic: String) {
        waiting.removeAll { $0.topic == topic }
        if let current, current.topic == topic { finish(current.id) }
    }

    /// Opening the notch dismisses a passing pop-up. An important one moves into the panel.
    mutating func notchOpened() {
        if let current, current.priority == .passing { finish(current.id) }
    }

    mutating func removeAll() {
        current = nil
        waiting = []
    }
}
