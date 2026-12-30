import AgentWire
import AppKit

/// Shows what Claude Code is doing, and optionally answers its permission requests. Off until you connect it.
///
/// Requests are held in memory only while they wait. Nothing is written down, and nothing is ever allowed without
/// a click on that exact request.
@MainActor
final class AgentController: ObservableObject {
    struct Pending: Identifiable, Equatable {
        let id = UUID()
        let received = Date()
        var session: String
        var project: String
        var text: AgentRequestText
        fileprivate var reply: AgentServer.Reply?

        static func == (lhs: Pending, rhs: Pending) -> Bool { lhs.id == rhs.id }
    }

    @Published private(set) var board = AgentBoard()
    /// Requests waiting for Allow or Deny, oldest first.
    @Published private(set) var pending: [Pending] = []
    @Published private(set) var hooks: ClaudeHooks.State = .notInstalled
    @Published private(set) var problem: String?

    var onPeek: ((Peek) -> Void)?
    var onSettled: ((String) -> Void)?
    /// False while pop-ups and live activity are off: requests then go straight to the agent's own prompt.
    var canShowRequests: () -> Bool = { true }

    let claude: ClaudeHooks
    private let server: AgentServer
    private var isListening = false
    private var expiryTimer: Timer?

    init(claude: ClaudeHooks? = nil, server: AgentServer = AgentServer()) {
        self.claude = claude ?? ClaudeHooks(hookPath: AgentPeer.hookURL?.path ?? "")
        self.server = server
    }

    var isConnected: Bool { hooks != .notInstalled }

    var approvalsOn: Bool {
        if case .installed(let approvals, _) = hooks { approvals } else { false }
    }

    // MARK: Connecting

    /// Reads Claude Code's settings and listens only if NotchDeck's hooks are in them.
    func refresh() {
        do {
            hooks = try claude.currentState()
        } catch {
            hooks = .notInstalled
            problem = error.localizedDescription
        }
        isConnected ? listen() : stopListening()
    }

    func connect(approvals: Bool) {
        perform { try claude.install(approvals: approvals) }
        if !approvals { releaseAll() }
    }

    func disconnect() {
        perform { try claude.remove() }
    }

    private func perform(_ change: () throws -> Void) {
        problem = nil
        do { try change() } catch { problem = error.localizedDescription }
        let failure = problem
        refresh()
        if let failure { problem = failure }
    }

    private func listen() {
        guard !isListening else { return }
        do {
            try server.start(
                onHangUp: { [weak self] message in
                    Task { @MainActor in self?.withdrawn(message) }
                },
                handler: { [weak self] message, reply in
                    Task { @MainActor in
                        guard let self else {
                            reply?.send(.none)
                            return
                        }
                        self.receive(message, reply: reply)
                    }
                })
            isListening = true
        } catch {
            problem = String(localized: "NotchDeck can't listen for Claude Code: \(error.localizedDescription)")
            Log.agents.error("The agent socket couldn't be opened: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stopListening() {
        releaseAll()
        if isListening { server.stop() }
        isListening = false
        expiryTimer?.invalidate()
        board = AgentBoard()
    }

    // MARK: Messages

    func receive(_ message: AgentMessage, reply: AgentServer.Reply?, now: Date = Date()) {
        // The session moved on, so whatever it was asking has been answered in the terminal.
        if message.event != .permission, message.event != .needsYou { drop(session: message.session) }

        let host = Self.host(of: message.ancestors)
        let change = board.apply(message, host: host, at: now)
        scheduleExpiry()

        if let request = message.request {
            // The hook may have gone again before this ran.
            if approvalsOn, canShowRequests(), reply?.isOpen == true {
                pending.append(
                    Pending(
                        session: message.session, project: AgentRequestText.visible(message.project), text: AgentRequestText(request),
                        reply: reply))
            } else {
                reply?.send(.none)
            }
        }

        let isInFront = host != nil && host == NSWorkspace.shared.frontmostApplication?.processIdentifier
        switch change {
        case .needsYou(let session) where message.request != nil || !isInFront:
            onPeek?(
                peek(
                    session, symbol: "hand.raised.fill", title: String(localized: "Claude needs you"), priority: .important,
                    opensHost: pending.last?.session != session.id))
        case .finished(let session) where !isInFront:
            onPeek?(peek(session, symbol: "checkmark", title: String(localized: "Claude finished"), priority: .passing, opensHost: true))
        default: break
        }
        if board.sessions.first(where: { $0.id == message.session })?.phase != .waiting, message.event != .finished {
            onSettled?(Self.topic(message.session))
        }
    }

    static func topic(_ session: String) -> String { "agent.\(session)" }

    private func peek(_ session: AgentBoard.Session, symbol: String, title: String, priority: Peek.Priority, opensHost: Bool) -> Peek {
        // A request you can answer here has no button, so a click opens the notch and its card.
        Peek(
            symbol: symbol, title: title, subtitle: AgentRequestText.visible(session.project), tint: Theme.agent, priority: priority,
            duration: priority == .important ? 7 : 4, topic: Self.topic(session.id),
            action: opensHost ? session.host.map(Peek.Action.openApp) : nil)
    }

    /// The hook left before anyone answered here. Usually that's because you answered in the terminal.
    private func withdrawn(_ message: AgentMessage) {
        let gone = pending.filter { $0.reply?.isOpen == false }
        pending.removeAll { gone.contains($0) }
        for request in gone where !pending.contains(where: { $0.session == request.session }) {
            guard Self.wasAnsweredInTerminal(after: Date().timeIntervalSince(request.received)) else { continue }
            board.answered(request.session, at: Date())
            scheduleExpiry()
            onSettled?(Self.topic(request.session))
        }
    }

    /// A hook that waited its full time gave up, and the terminal is still asking.
    static func wasAnsweredInTerminal(after wait: TimeInterval) -> Bool {
        wait < AgentSocket.approvalTimeout - 5
    }

    // MARK: Answering

    /// Answers one request. `.none` leaves it to the terminal.
    func answer(_ request: Pending, _ decision: AgentDecision) {
        guard let index = pending.firstIndex(of: request) else { return }
        pending.remove(at: index).reply?.send(decision)
        guard decision != .none, !pending.contains(where: { $0.session == request.session }) else { return }
        board.answered(request.session, at: Date())
        onSettled?(Self.topic(request.session))
    }

    private func drop(session: String) {
        for request in pending where request.session == session { request.reply?.send(.none) }
        pending.removeAll { $0.session == session }
    }

    /// Hands every waiting request back to its terminal.
    func releaseAll() {
        pending.forEach { $0.reply?.send(.none) }
        pending = []
    }

    // MARK: Helpers

    func open(_ host: pid_t) {
        NSRunningApplication(processIdentifier: host)?.activate()
    }

    /// The nearest parent that's a regular app: the terminal or editor the agent runs in.
    private static func host(of ancestors: [Int32]) -> pid_t? {
        ancestors.first { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular }
    }

    private func scheduleExpiry() {
        expiryTimer?.invalidate()
        guard let next = board.nextExpiry else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.board.removeExpired(at: Date())
                self?.scheduleExpiry()
            }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        expiryTimer = timer
    }

    #if DEBUG
        /// Sample sessions and requests for `--snapshot` renders.
        func debugShow(_ messages: [AgentMessage]) {
            board = AgentBoard()
            pending = []
            for message in messages {
                _ = board.apply(message, host: getpid(), at: Date())
                if let request = message.request {
                    pending.append(
                        Pending(session: message.session, project: message.project, text: AgentRequestText(request))
                    )
                }
            }
        }
    #endif
}
