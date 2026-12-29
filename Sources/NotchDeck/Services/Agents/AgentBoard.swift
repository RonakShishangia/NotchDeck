import AgentWire
import Foundation

/// What each coding agent session is doing, from the messages its hooks send. Pure, so it can be tested.
struct AgentBoard: Equatable {
    enum Phase: Equatable { case working, waiting }

    struct Session: Equatable, Identifiable {
        var id: String
        var project: String
        var phase: Phase
        var workingSince: Date
        var updated: Date
        /// The app the agent runs in, such as a terminal.
        var host: pid_t?
    }

    enum Change: Equatable {
        case needsYou(Session)
        case finished(Session)
    }

    private(set) var sessions: [Session] = []

    /// An interrupted turn sends nothing, so a session that has gone quiet stops counting as working.
    static let workingExpiry: TimeInterval = 10 * 60
    static let waitingExpiry: TimeInterval = 60 * 60
    /// Quick answers aren't worth a pop-up.
    static let worthMentioning: TimeInterval = 20

    /// The one to show: whoever has waited longest for you, or else the latest one working.
    var featured: Session? {
        sessions.filter { $0.phase == .waiting }.min { $0.updated < $1.updated } ?? sessions.max { $0.updated < $1.updated }
    }

    var nextExpiry: Date? { sessions.map(Self.expiry).min() }

    private static func expiry(_ session: Session) -> Date {
        session.updated + (session.phase == .working ? workingExpiry : waitingExpiry)
    }

    mutating func apply(_ message: AgentMessage, host: pid_t?, at now: Date) -> Change? {
        removeExpired(at: now)
        let existing = sessions.first { $0.id == message.session }
        sessions.removeAll { $0.id == message.session }

        func session(_ phase: Phase) -> Session {
            Session(
                id: message.session, project: message.project, phase: phase, workingSince: existing?.workingSince ?? now, updated: now,
                host: host ?? existing?.host)
        }
        switch message.event {
        case .working:
            sessions.append(session(.working))
        case .needsYou, .permission:
            if let existing, existing.phase == .waiting {
                sessions.append(existing)
                return nil
            }
            let waiting = session(.waiting)
            sessions.append(waiting)
            return .needsYou(waiting)
        case .finished:
            let done = session(.working)
            return now.timeIntervalSince(done.workingSince) >= Self.worthMentioning ? .finished(done) : nil
        case .idle, .ended:
            break
        }
        return nil
    }

    /// You answered in the notch, so the session is working again.
    mutating func answered(_ id: String, at now: Date) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].phase = .working
        sessions[index].updated = now
    }

    mutating func removeExpired(at now: Date) {
        sessions.removeAll { Self.expiry($0) <= now }
    }
}
