import AgentWire
import Darwin
import Foundation
import Security

/// Listens for `notchdeck-hook`. Only this user can reach the socket, and only the hook inside this copy of NotchDeck
/// is listened to: each caller's code signature is compared with it.
final class AgentServer: @unchecked Sendable {
    /// A permission request whose hook is waiting for an answer. Answering twice does nothing.
    final class Reply: @unchecked Sendable {
        private let descriptor: Int32
        private let queue: DispatchQueue
        private var source: DispatchSourceRead?

        /// `onHangUp` runs if the hook goes away first, for example because you answered in the terminal.
        fileprivate init(descriptor: Int32, queue: DispatchQueue, onHangUp: @escaping @Sendable () -> Void) {
            self.descriptor = descriptor
            self.queue = queue
            let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            // The hook sends nothing more, so anything readable means the connection closed.
            source.setEventHandler { [weak self] in
                guard let self, self.source != nil else { return }
                self.finish()
                onHangUp()
            }
            source.setCancelHandler { close(descriptor) }
            self.source = source
            source.resume()
        }

        /// A request nobody kept hangs up, which leaves it to the agent's own prompt.
        deinit { source?.cancel() }

        /// False once it's been answered or the hook has gone.
        var isOpen: Bool { queue.sync { source != nil } }

        func send(_ decision: AgentDecision) {
            queue.async {
                guard self.source != nil else { return }
                AgentSocket.writeLine(decision, to: self.descriptor)
                self.finish()
            }
        }

        private func finish() {
            source?.cancel()
            source = nil
        }
    }

    typealias Handler = @Sendable (AgentMessage, Reply?) -> Void

    private let url: URL
    private let verify: @Sendable (Int32) -> Bool
    private let queue = DispatchQueue(label: "app.notchdeck.agents")
    /// Accepting can wait for a free slot, so it has its own queue and never holds up an answer.
    private let acceptor = DispatchQueue(label: "app.notchdeck.agents.accept")
    private let readers = DispatchQueue(label: "app.notchdeck.agents.read", attributes: .concurrent)
    /// At most this many connections are read at once. The rest wait in the socket's own queue.
    private let slots = DispatchSemaphore(value: 8)
    private var listener: DispatchSourceRead?

    /// `verify` checks a connection's caller; tests replace it, because their caller isn't the bundled hook.
    init(url: URL = AgentSocket.defaultURL, verify: @escaping @Sendable (Int32) -> Bool = AgentPeer.isBundledHook) {
        self.url = url
        self.verify = verify
    }

    /// `onHangUp` runs when a request is withdrawn before it was answered.
    func start(onHangUp: @escaping @Sendable (AgentMessage) -> Void, handler: @escaping Handler) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // An existing folder keeps its own permissions, so set them again.
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        unlink(url.path)

        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        guard AgentSocket.withAddress(url, { bind(descriptor, $0, $1) }) == 0, chmod(url.path, 0o600) == 0, listen(descriptor, 32) == 0
        else {
            let code = errno
            close(descriptor)
            throw POSIXError(.init(rawValue: code) ?? .ENAMETOOLONG)
        }
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)

        let listener = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: acceptor)
        listener.setEventHandler { [weak self] in
            let client = accept(descriptor, nil, nil)
            guard client >= 0 else { return }
            guard let self else {
                close(client)
                return
            }
            _ = fcntl(client, F_SETFL, 0)
            AgentSocket.ignoreBrokenPipe(client)
            self.slots.wait()
            self.readers.async {
                defer { self.slots.signal() }
                self.serve(client, onHangUp: onHangUp, handler: handler)
            }
        }
        listener.setCancelHandler { close(descriptor) }
        self.listener = listener
        listener.resume()
    }

    func stop() {
        guard let listener else { return }
        listener.cancel()
        self.listener = nil
        unlink(url.path)
    }

    private func serve(_ client: Int32, onHangUp: @escaping @Sendable (AgentMessage) -> Void, handler: Handler) {
        guard verify(client) else {
            Log.agents.error("Refused a connection that isn't from NotchDeck's own hook")
            close(client)
            return
        }
        guard let line = AgentSocket.readLine(from: client, timeout: 2),
            let message = try? JSONDecoder().decode(AgentMessage.self, from: line)
        else {
            close(client)
            return
        }
        guard message.event == .permission, message.request != nil else {
            close(client)
            handler(message, nil)
            return
        }
        handler(message, Reply(descriptor: client, queue: queue) { onHangUp(message) })
    }
}

/// Who is on the other end of a socket.
enum AgentPeer {
    static var hookURL: URL? {
        Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().appending(path: "notchdeck-hook")
    }

    @Sendable static func isBundledHook(_ descriptor: Int32) -> Bool {
        var user = uid_t()
        var group = gid_t()
        guard getpeereid(descriptor, &user, &group) == 0, user == getuid() else { return false }

        // The audit token identifies the process itself. A process ID could have been reused.
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 else { return false }
        let tokenData = withUnsafeBytes(of: &token) { Data($0) }
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: tokenData] as CFDictionary, [], &code) == errSecSuccess,
            let code, SecCodeCheckValidity(code, [], nil) == errSecSuccess
        else { return false }
        var running: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &running) == errSecSuccess, let running, let peer = hash(of: running) else { return false }

        var bundled: SecStaticCode?
        guard let hookURL, SecStaticCodeCreateWithPath(hookURL as CFURL, [], &bundled) == errSecSuccess, let bundled,
            SecStaticCodeCheckValidity(bundled, [], nil) == errSecSuccess
        else { return false }
        return hash(of: bundled) == peer
    }

    private static func hash(of code: SecStaticCode) -> Data? {
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, [], &info) == errSecSuccess else { return nil }
        return (info as? [CFString: Any])?[kSecCodeInfoUnique] as? Data
    }
}
