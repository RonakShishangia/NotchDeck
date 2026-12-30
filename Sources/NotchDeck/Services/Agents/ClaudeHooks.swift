import Foundation

/// Adds NotchDeck's hooks to Claude Code's settings and takes them out again, leaving everything else as it was.
struct ClaudeHooks {
    enum State: Equatable {
        case notInstalled
        /// `isCurrent` is false when the hooks point at another copy of NotchDeck or are incomplete.
        case installed(approvals: Bool, isCurrent: Bool)
    }

    enum Failure: LocalizedError {
        case noClaudeCode, unreadable, temporaryLocation, notSaved

        var errorDescription: String? {
            switch self {
            case .noClaudeCode:
                String(localized: "Claude Code doesn't seem to be set up on this Mac: there's no .claude folder in your home folder.")
            case .unreadable: String(localized: "Claude Code's settings file isn't plain JSON, so NotchDeck left it alone.")
            case .temporaryLocation:
                String(localized: "Move NotchDeck to your Applications folder first, so Claude Code can find it again.")
            case .notSaved: String(localized: "Claude Code's settings file couldn't be saved.")
            }
        }
    }

    static let hookName = "notchdeck-hook"
    private static let events: [(name: String, matcher: String?, timeout: Int)] = [
        ("UserPromptSubmit", nil, 5),
        ("PostToolUse", nil, 5),
        ("PermissionRequest", nil, 5),
        ("Notification", "permission_prompt|idle_prompt|elicitation_dialog", 5),
        ("Stop", nil, 5),
        ("SessionEnd", nil, 1),
    ]
    /// A little longer than the hook itself waits, so it always gets to leave quietly.
    static let approvalTimeout = 120

    var settingsURL = URL.homeDirectory.appending(path: ".claude/settings.json")
    var hookPath: String

    var backupURL: URL { settingsURL.appendingPathExtension("notchdeck-backup") }

    // MARK: Editing

    /// Does nothing if NotchDeck has been deleted, so a leftover hook never shows an error in Claude Code.
    func command(approvals: Bool) -> String {
        let path = "'" + hookPath.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
        return "[ ! -x \(path) ] || \(path) claude\(approvals ? " --approvals" : "")"
    }

    private func entry(matcher: String?, timeout: Int, approvals: Bool) -> OrderedJSON {
        let hook = OrderedJSON.object([
            ("type", .string("command")), ("command", .string(command(approvals: approvals))), ("timeout", .literal(String(timeout))),
        ])
        return .object((matcher.map { [("matcher", .string($0))] } ?? []) + [("hooks", .array([hook]))])
    }

    /// What gets added, for showing before anything is changed.
    func additions(approvals: Bool) -> OrderedJSON {
        .object(
            Self.events.map { event in
                let asks = approvals && event.name == "PermissionRequest"
                return (
                    event.name,
                    .array([entry(matcher: event.matcher, timeout: asks ? Self.approvalTimeout : event.timeout, approvals: asks)])
                )
            })
    }

    func installing(into settings: OrderedJSON, approvals: Bool) throws -> OrderedJSON {
        var result = try removing(from: settings)
        var hooks = result["hooks"] ?? .object([])
        guard case .object(let additions) = additions(approvals: approvals) else { return result }
        for (event, entries) in additions {
            guard let existing = (hooks[event] ?? .array([])).elements else { throw Failure.unreadable }
            hooks[event] = .array(existing + (entries.elements ?? []))
        }
        result["hooks"] = hooks
        return result
    }

    func removing(from settings: OrderedJSON) throws -> OrderedJSON {
        guard case .object = settings else { throw Failure.unreadable }
        guard let hooks = settings["hooks"] else { return settings }
        guard case .object(let events) = hooks else { throw Failure.unreadable }
        var removedAny = false
        let kept: [(key: String, value: OrderedJSON)] = events.compactMap { event, value in
            guard let entries = value.elements else { return (event, value) }
            let remaining: [OrderedJSON] = entries.compactMap { entry in
                guard let commands = entry["hooks"]?.elements else { return entry }
                let others = commands.filter { !Self.isOurs($0) }
                guard others.count != commands.count else { return entry }
                removedAny = true
                guard !others.isEmpty else { return nil }
                var entry = entry
                entry["hooks"] = .array(others)
                return entry
            }
            return remaining.isEmpty && !entries.isEmpty ? nil : (event, .array(remaining))
        }
        guard removedAny else { return settings }
        var result = settings
        result["hooks"] = kept.isEmpty ? nil : .object(kept)
        return result
    }

    private static func isOurs(_ hook: OrderedJSON) -> Bool {
        hook["command"]?.text?.contains("/\(hookName)'") ?? false
    }

    func state(of settings: OrderedJSON) -> State {
        guard case .object(let events)? = settings["hooks"] else { return .notInstalled }
        let commands = events.flatMap { $0.value.elements ?? [] }.flatMap { $0["hooks"]?.elements ?? [] }.filter(Self.isOurs)
        guard !commands.isEmpty else { return .notInstalled }
        let approvals = commands.contains { $0["command"]?.text?.hasSuffix("--approvals") ?? false }
        return .installed(approvals: approvals, isCurrent: (try? installing(into: settings, approvals: approvals)) == settings)
    }

    // MARK: The file

    /// Nil if there's no settings file yet, which is fine: Claude Code creates it when it needs one.
    private func read() throws -> OrderedJSON? {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: settingsURL)
            return data.isEmpty ? .object([]) : try OrderedJSON(data)
        } catch {
            throw Failure.unreadable
        }
    }

    func currentState() throws -> State {
        try read().map(state) ?? .notInstalled
    }

    func install(approvals: Bool) throws {
        // Opened straight from a download, macOS runs the app from a random read-only folder that won't exist next time.
        guard !hookPath.contains("/AppTranslocation/"), !hookPath.hasPrefix("/Volumes/") else { throw Failure.temporaryLocation }
        guard FileManager.default.fileExists(atPath: settingsURL.deletingLastPathComponent().path) else { throw Failure.noClaudeCode }
        let settings = try read()
        try write(installing(into: settings ?? .object([]), approvals: approvals), replacing: settings)
    }

    func remove() throws {
        guard let settings = try read() else { return }
        try write(removing(from: settings), replacing: settings)
    }

    private func write(_ new: OrderedJSON, replacing old: OrderedJSON?) throws {
        guard new != old else { return }
        // Follow a symlink, so a settings file kept in a dotfiles folder stays there.
        let target = settingsURL.resolvingSymlinksInPath()
        let files = FileManager.default
        do {
            var permissions: Any = 0o600
            if old != nil {
                permissions = try files.attributesOfItem(atPath: target.path)[.posixPermissions] ?? permissions
                try Data(contentsOf: target).write(to: backupURL, options: .atomic)
                try files.setAttributes([.posixPermissions: permissions], ofItemAtPath: backupURL.path)
            }
            try Data((new.formatted() + "\n").utf8).write(to: target, options: .atomic)
            try files.setAttributes([.posixPermissions: permissions], ofItemAtPath: target.path)
        } catch {
            Log.agents.error("Claude Code's settings couldn't be saved: \(error.localizedDescription, privacy: .public)")
            throw Failure.notSaved
        }
    }
}
