import AgentWire
import Darwin
import Foundation
import Testing

@testable import NotchDeck

private func hookInput(_ event: String, _ extra: [String: Any] = [:]) -> Data {
    var input: [String: Any] = ["hook_event_name": event, "session_id": "s1", "cwd": "/Users/sam/Code/harbour"]
    input.merge(extra) { $1 }
    return try! JSONSerialization.data(withJSONObject: input)
}

@Suite("Agent messages")
struct AgentMessageTests {
    @Test func eventsBecomeStatus() {
        func event(_ name: String, _ extra: [String: Any] = [:]) -> AgentMessage.Event? {
            AgentMessage(claudeHookInput: hookInput(name, extra), approvals: false)?.event
        }
        #expect(event("UserPromptSubmit") == .working)
        #expect(event("PostToolUse") == .working)
        #expect(event("Stop") == .finished)
        #expect(event("SessionEnd") == .ended)
        #expect(event("Notification", ["notification_type": "permission_prompt"]) == .needsYou)
        #expect(event("Notification", ["notification_type": "idle_prompt"]) == .idle)
        #expect(event("Notification", ["notification_type": "auth_success"]) == nil)
        #expect(event("SomethingNew") == nil)
        #expect(AgentMessage(claudeHookInput: Data("nonsense".utf8), approvals: true) == nil)
    }

    @Test func statusNeverCarriesContent() throws {
        let secret = "SECRET-CONTENT"
        for (name, extra) in [
            ("UserPromptSubmit", ["prompt": secret]), ("Stop", ["last_assistant_message": secret]),
            ("PostToolUse", ["tool_name": "Bash", "tool_input": ["command": secret], "tool_response": secret]),
            ("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": secret]]),
        ] as [(String, [String: Any])] {
            let message = try #require(AgentMessage(claudeHookInput: hookInput(name, extra), approvals: false))
            #expect(message.request == nil)
            let sent = String(decoding: try JSONEncoder().encode(message), as: UTF8.self)
            #expect(!sent.contains(secret), "\(name)")
        }
    }

    @Test func requestsAreCompleteOrNotOfferedAtAll() throws {
        func request(_ tool: String, _ input: [String: Any]) -> AgentMessage? {
            AgentMessage(claudeHookInput: hookInput("PermissionRequest", ["tool_name": tool, "tool_input": input]), approvals: true)
        }
        let bash = try #require(request("Bash", ["command": "ls -la"]))
        #expect(bash.event == .permission && bash.request?.input.contains("ls -la") == true)
        #expect(request("Bash", ["command": String(repeating: "x", count: AgentMessage.requestLimit)])?.event == .needsYou)
        #expect(request("AskUserQuestion", ["questions": []])?.event == .needsYou)
        #expect(request("ExitPlanMode", [:])?.event == .needsYou)
    }

    @Test func onlyAnswersArePrinted() throws {
        #expect(AgentDecision.none.claudeHookOutput == nil)
        for (decision, behavior) in [(AgentDecision.allow, "allow"), (.deny, "deny")] {
            let output = try #require(decision.claudeHookOutput)
            let json = try #require(try JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: [String: Any]])
            #expect(json["hookSpecificOutput"]?["hookEventName"] as? String == "PermissionRequest")
            #expect((json["hookSpecificOutput"]?["decision"] as? [String: String])?["behavior"] == behavior)
        }
    }
}

@Suite("Agent request text")
struct AgentRequestTextTests {
    private func text(_ tool: String, _ input: String) -> AgentRequestText {
        AgentRequestText(.init(tool: tool, folder: "/", input: input))
    }

    @Test func aCommandComesFirstAndItsDescriptionLast() {
        let request = text("Bash", #"{"command":"echo a\nrm -rf b","description":"Tidy up","dangerouslyDisableSandbox":true}"#)
        #expect(request.title == "Run a command")
        #expect(request.lines == ["echo a", "rm -rf b", "dangerouslyDisableSandbox: true", "description: Tidy up", "folder: /"])
    }

    @Test func everyFieldIsShown() {
        let edit = text("Edit", #"{"file_path":"/a.txt","old_string":"x","new_string":"y\nz","replace_all":false}"#)
        #expect(edit.lines == ["/a.txt", "new_string:", "  y", "  z", "old_string: x", "replace_all: false", "folder: /"])
        #expect(text("mcp__db__query", #"{"sql":"drop table t"}"#).lines == ["tool: mcp__db__query", "sql: drop table t", "folder: /"])
        #expect(text("Bash", "{}").lines == ["(no details)", "folder: /"])
    }

    @Test func hiddenCharactersAreSpelledOut() {
        #expect(AgentRequestText.visible("a\u{202E}b\u{200B}c\u{1B}[2K") == "a⟨U+202E⟩b⟨U+200B⟩c⟨U+001B⟩[2K")
        #expect(AgentRequestText.visible("ls\r-la\u{00A0}x") == "ls⟨U+000D⟩-la⟨U+00A0⟩x")
        #expect(AgentRequestText.visible("naïve\t日本語") == "naïve\t日本語")
    }
}

@Suite("Agent board")
struct AgentBoardTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    private func message(_ event: AgentMessage.Event, _ session: String = "a") -> AgentMessage {
        AgentMessage(event: event, session: session, project: session)
    }

    @Test func needingYouIsAnnouncedOnce() {
        var board = AgentBoard()
        #expect(board.apply(message(.working), host: 7, at: start) == nil)
        guard case .needsYou(let session)? = board.apply(message(.needsYou), host: nil, at: start + 5) else {
            Issue.record("expected needsYou")
            return
        }
        #expect(session.host == 7, "the host is remembered")
        #expect(board.apply(message(.needsYou), host: 7, at: start + 11) == nil)
        #expect(board.featured?.phase == .waiting)
        _ = board.apply(message(.working), host: 7, at: start + 20)
        #expect(board.featured?.phase == .working)
    }

    @Test func onlyLongTurnsAnnounceTheirEnd() {
        var board = AgentBoard()
        _ = board.apply(message(.working), host: nil, at: start)
        #expect(board.apply(message(.finished), host: nil, at: start + 5) == nil)
        _ = board.apply(message(.working), host: nil, at: start + 10)
        _ = board.apply(message(.working), host: nil, at: start + 40)
        #expect(board.apply(message(.finished), host: nil, at: start + 41) != nil)
        #expect(board.sessions.isEmpty)
    }

    @Test func waitingSessionsComeFirst() {
        var board = AgentBoard()
        _ = board.apply(message(.needsYou, "a"), host: nil, at: start)
        _ = board.apply(message(.needsYou, "b"), host: nil, at: start + 1)
        _ = board.apply(message(.working, "c"), host: nil, at: start + 2)
        #expect(board.featured?.id == "a")
        board.answered("a", at: start + 3)
        #expect(board.featured?.id == "b")
    }

    @MainActor @Test func aHookThatRanOutOfTimeIsStillWaiting() {
        #expect(AgentController.wasAnsweredInTerminal(after: 3))
        #expect(!AgentController.wasAnsweredInTerminal(after: AgentSocket.approvalTimeout))
    }

    @Test func aQuietSessionExpires() {
        var board = AgentBoard()
        _ = board.apply(message(.working), host: nil, at: start)
        #expect(board.nextExpiry == start + AgentBoard.workingExpiry)
        board.removeExpired(at: start + AgentBoard.workingExpiry)
        #expect(board.sessions.isEmpty)
    }

    @Test func agentsRankAroundEverythingElse() {
        func activity(_ agent: AgentBoard.Phase, timer: Bool) -> LiveActivity {
            LiveActivity.resolve(playback: nil, timerRunning: timer, meetingSoon: timer, agent: agent, enabled: true, fullScreenApps: [])
        }
        #expect(activity(.waiting, timer: true) == .agentWaiting)
        #expect(activity(.working, timer: true) == .meeting)
        #expect(activity(.working, timer: false) == .agentWorking)
    }
}

@Suite("Claude Code settings")
struct ClaudeHooksTests {
    private let original = """
        {
          "model": "opus",
          "permissions": {
            "deny": [
              "Read(./.env)"
            ],
            "allow": []
          },
          "limit": 1.50,
          "hooks": {
            "Stop": [
              {
                "hooks": [
                  {
                    "type": "command",
                    "command": "say \\"done\\" && echo 'é/x'"
                  }
                ]
              }
            ]
          },
          "aLast": null
        }

        """

    private func withSettings(_ content: String?, _ body: (ClaudeHooks) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "notchdeck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let hooks = ClaudeHooks(settingsURL: folder.appending(path: "settings.json"), hookPath: "/Applications/It's/notchdeck-hook")
        if let content { try Data(content.utf8).write(to: hooks.settingsURL) }
        try body(hooks)
    }

    @Test func installingAndRemovingLeavesTheFileAsItWas() throws {
        try withSettings(original) { claude in
            #expect(try claude.currentState() == .notInstalled)
            try claude.install(approvals: false)
            #expect(try claude.currentState() == .installed(approvals: false, isCurrent: true))
            #expect(try String(contentsOf: claude.backupURL, encoding: .utf8) == original)
            let text = try String(contentsOf: claude.settingsURL, encoding: .utf8)
            #expect(text.contains(#""limit": 1.50"#) && text.contains(#"say \"done\" && echo 'é/x'"#))

            try claude.install(approvals: true)
            #expect(try claude.currentState() == .installed(approvals: true, isCurrent: true))
            try claude.install(approvals: true)
            let twice = try String(contentsOf: claude.settingsURL, encoding: .utf8)
            #expect(twice.components(separatedBy: "--approvals").count == 2, "installing again doesn't add it twice")

            try claude.remove()
            #expect(try String(contentsOf: claude.settingsURL, encoding: .utf8) == original)
        }
    }

    @Test func aMissingFileIsCreatedPrivately() throws {
        try withSettings(nil) { claude in
            try claude.install(approvals: false)
            let mode = try FileManager.default.attributesOfItem(atPath: claude.settingsURL.path)[.posixPermissions] as? Int
            #expect(mode == 0o600)
            try claude.remove()
            #expect(try String(contentsOf: claude.settingsURL, encoding: .utf8) == "{}\n")
        }
    }

    @Test(arguments: ["{ // comment\n}", "[]", #"{"hooks": 3}"#, #"{"a":1,}"#])
    func anythingUnexpectedIsLeftAlone(content: String) throws {
        try withSettings(content) { claude in
            #expect(throws: ClaudeHooks.Failure.self) { try claude.install(approvals: true) }
            let after = try String(contentsOf: claude.settingsURL, encoding: .utf8)
            #expect(after == content)
        }
    }

    @Test func aSymlinkedFileStaysASymlink() throws {
        try withSettings(original) { claude in
            let real = claude.settingsURL.deletingLastPathComponent().appending(path: "dotfiles.json")
            try FileManager.default.moveItem(at: claude.settingsURL, to: real)
            try FileManager.default.createSymbolicLink(at: claude.settingsURL, withDestinationURL: real)
            try claude.install(approvals: false)
            #expect(try FileManager.default.destinationOfSymbolicLink(atPath: claude.settingsURL.path) == real.path)
            #expect(try String(contentsOf: real, encoding: .utf8).contains(ClaudeHooks.hookName))
        }
    }

    @Test func anotherCopyOfTheAppIsNoticed() throws {
        try withSettings(original) { claude in
            try claude.install(approvals: true)
            var moved = claude
            moved.hookPath = "/Applications/NotchDeck.app/Contents/MacOS/notchdeck-hook"
            #expect(try moved.currentState() == .installed(approvals: true, isCurrent: false))
            try moved.install(approvals: true)
            #expect(try moved.currentState() == .installed(approvals: true, isCurrent: true))
        }
    }

    @Test func aDownloadedCopyIsRefused() {
        let claude = ClaudeHooks(hookPath: "/private/var/folders/x/AppTranslocation/y/NotchDeck.app/Contents/MacOS/notchdeck-hook")
        #expect(throws: ClaudeHooks.Failure.self) { try claude.install(approvals: false) }
    }
}

@Suite("Agent socket")
struct AgentServerTests {
    /// Collects what the server reports, from its own queue.
    private final class Inbox: @unchecked Sendable {
        private let lock = NSLock()
        private var storedReply: AgentServer.Reply?
        let received = DispatchSemaphore(value: 0)
        let hungUp = DispatchSemaphore(value: 0)
        var reply: AgentServer.Reply? {
            get { lock.withLock { storedReply } }
            set { lock.withLock { storedReply = newValue } }
        }
    }

    /// How long to wait for something that should happen. It's long because a small Mac can be busy for seconds while
    /// the whole suite starts at once; a passing test doesn't wait for it.
    private static let patience: TimeInterval = 20

    /// Runs `body` on a thread of its own. It blocks while it waits, and on a Mac with few cores, blocked tests
    /// would use up the threads that the server needs to answer them.
    private func withServer(
        verify: @escaping @Sendable (Int32) -> Bool = { _ in true }, _ body: @escaping @Sendable (URL, Inbox) throws -> Void
    ) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            Thread.detachNewThread { done.resume(with: Result { try Self.serve(verify: verify, body) }) }
        }
    }

    /// The folder's name is short, because a socket's path can't be longer than 103 bytes.
    private static func serve(verify: @escaping @Sendable (Int32) -> Bool, _ body: (URL, Inbox) throws -> Void) throws {
        let folder = URL(filePath: "/tmp/nd-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "hook.sock")
        let server = AgentServer(url: url, verify: verify)
        let inbox = Inbox()
        try server.start(
            onHangUp: { _ in inbox.hungUp.signal() },
            handler: { _, reply in
                inbox.reply = reply
                inbox.received.signal()
            })
        defer { server.stop() }
        try body(url, inbox)
    }

    private let request = AgentMessage(
        event: .permission, session: "s", project: "p", request: .init(tool: "Bash", folder: "/", input: "{}"))

    @Test func anAnswerReachesTheHook() async throws {
        try await withServer { url, inbox in
            let client = try #require(AgentSocket.connect(to: url))
            defer { close(client) }
            #expect(AgentSocket.writeLine(request, to: client))
            #expect(inbox.received.wait(timeout: .now() + Self.patience) == .success)
            inbox.reply?.send(.deny)
            inbox.reply?.send(.allow)
            let line = try #require(AgentSocket.readLine(from: client, timeout: Self.patience))
            #expect(try JSONDecoder().decode(AgentDecision.self, from: line) == .deny)
            #expect(AgentSocket.readLine(from: client, timeout: 1) == nil, "only the first answer counts")
        }
    }

    @Test func aHookThatLeavesWithdrawsItsRequest() async throws {
        try await withServer { url, inbox in
            let client = try #require(AgentSocket.connect(to: url))
            AgentSocket.writeLine(request, to: client)
            #expect(inbox.received.wait(timeout: .now() + Self.patience) == .success)
            #expect(inbox.reply?.isOpen == true)
            close(client)
            #expect(inbox.hungUp.wait(timeout: .now() + Self.patience) == .success)
            #expect(inbox.reply?.isOpen == false)
        }
    }

    @Test func aForgottenRequestHangsUp() async throws {
        try await withServer { url, inbox in
            let client = try #require(AgentSocket.connect(to: url))
            defer { close(client) }
            AgentSocket.writeLine(request, to: client)
            #expect(inbox.received.wait(timeout: .now() + Self.patience) == .success)
            inbox.reply = nil
            let started = Date()
            #expect(AgentSocket.readLine(from: client, timeout: Self.patience) == nil)
            #expect(Date().timeIntervalSince(started) < Self.patience - 1, "closed, not timed out")
        }
    }

    @Test func statusGetsNoReplyAndStrangersGetNothing() async throws {
        try await withServer { url, inbox in
            let client = try #require(AgentSocket.connect(to: url))
            defer { close(client) }
            AgentSocket.writeLine(AgentMessage(event: .working, session: "s", project: "p"), to: client)
            #expect(inbox.received.wait(timeout: .now() + Self.patience) == .success)
            #expect(inbox.reply == nil)
        }
        try await withServer(verify: { _ in false }) { url, inbox in
            let client = try #require(AgentSocket.connect(to: url))
            defer { close(client) }
            AgentSocket.writeLine(request, to: client)
            #expect(AgentSocket.readLine(from: client, timeout: 1) == nil)
            #expect(inbox.received.wait(timeout: .now() + 0.2) == .timedOut)
        }
    }

    @Test func theSocketIsPrivate() async throws {
        try await withServer { url, _ in
            let files = FileManager.default
            #expect(try files.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int == 0o600)
            #expect(try files.attributesOfItem(atPath: url.deletingLastPathComponent().path)[.posixPermissions] as? Int == 0o700)
            // This test process isn't the bundled hook, so the real check refuses it.
            let client = try #require(AgentSocket.connect(to: url))
            defer { close(client) }
            #expect(!AgentPeer.isBundledHook(client))
        }
    }
}
