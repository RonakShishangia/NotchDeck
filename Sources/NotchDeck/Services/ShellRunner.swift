import Foundation

/// Text from a command, cleaned up and kept to a sensible length.
struct ShellOutput: Equatable {
    static let limit = 60_000
    private(set) var text = ""
    private(set) var wasCut = false

    mutating func append(_ more: String) {
        text += Self.clean(more)
        guard text.utf16.count > Self.limit else { return }
        // The end is what matters: that's where errors are.
        text = String(text.suffix(Self.limit / 2))
        wasCut = true
    }

    /// Takes out colours and cursor movement, which only a real terminal understands.
    static func clean(_ text: String) -> String {
        text.replacingOccurrences(
            of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]|\u{1B}\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)|\u{1B}[()][A-Z0-9]", with: "",
            options: .regularExpression
        )
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
        .filter { $0 == "\n" || $0 == "\t" || !($0.unicodeScalars.first.map { $0.value < 32 || $0.value == 127 } ?? false) }
    }
}

/// Runs one command at a time from the Desk, in your login shell and home folder. Off until you turn it on.
///
/// Only text you type and send yourself is ever run: nothing from links, files or other apps reaches this.
@MainActor
final class ShellRunner: ObservableObject {
    enum State: Equatable {
        case idle, running, finished(Int32), stopped, failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var output = ShellOutput()
    @Published private(set) var command = ""

    private var process: Process?
    private var wasStopped = false

    var isRunning: Bool { state == .running }

    func run(_ command: String) {
        let command = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty, process == nil else { return }
        self.command = command
        output = ShellOutput()
        wasStopped = false

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        // A login shell, so your PATH is what it is in Terminal.
        process.arguments = ["-l", "-c", command]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.environment = ProcessInfo.processInfo.environment.merging(["TERM": "dumb", "PAGER": "cat", "GIT_PAGER": "cat"]) { $1 }
        // Nothing can be typed to a command here, so one that asks a question ends instead of waiting for ever.
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let text = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(text, from: process) } }
        }
        process.terminationHandler = { [weak self] process in
            let status = process.terminationStatus
            // Shortly after, so the last lines arrive first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                MainActor.assumeIsolated { self?.ended(process, status: status) }
            }
        }
        do {
            try process.run()
            self.process = process
            state = .running
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            state = .failed(error.localizedDescription)
        }
    }

    /// Asks the command and everything it started to stop, then insists after two seconds.
    func stop() {
        guard let process, process.isRunning else { return }
        wasStopped = true
        let pid = process.processIdentifier
        Self.signal(pid, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if process.isRunning { Self.signal(pid, SIGKILL) } }
    }

    /// When NotchDeck quits there's no time to wait.
    func stopNow() {
        guard let process, process.isRunning else { return }
        Self.signal(process.processIdentifier, SIGTERM)
    }

    func clear() {
        guard process == nil else { return }
        output = ShellOutput()
        command = ""
        state = .idle
    }

    private static func signal(_ pid: pid_t, _ signal: Int32) {
        // The whole group if the command leads one, never NotchDeck's own.
        if getpgid(pid) == pid, pid != getpgrp() { kill(-pid, signal) } else { kill(pid, signal) }
    }

    private func receive(_ text: String, from process: Process) {
        guard process === self.process else { return }
        output.append(text)
    }

    private func ended(_ process: Process, status: Int32) {
        guard process === self.process else { return }
        self.process = nil
        state = wasStopped ? .stopped : .finished(status)
    }

    #if DEBUG
        func debugShowSample() {
            command = "swift test --filter Desk"
            output = ShellOutput()
            output.append(
                "Building for debugging...\nBuild complete! (2.31s)\n✔ Suite \"Desk\" passed after 0.041 seconds.\n✔ Test run with 9 tests in 1 suite passed.\n"
            )
            state = .finished(0)
        }
    #endif
}
