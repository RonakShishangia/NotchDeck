// notchdeck-hook: Claude Code runs this for the hooks that NotchDeck adds to its settings.
//
//   notchdeck-hook claude               reports status only
//   notchdeck-hook claude --approvals   also offers permission requests in the notch
//
// It must never get in the agent's way: whatever goes wrong, including NotchDeck not running, it prints nothing and
// exits 0, and Claude Code carries on as if it weren't there. It never answers "allow" by itself.
import AgentWire
import Darwin
import Foundation

/// The parent, its parent and so on, up to launchd.
func ancestors() -> [Int32] {
    var result: [Int32] = []
    var pid = getppid()
    while pid > 1, result.count < 32 {
        result.append(pid)
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, UInt32(query.count), &info, &size, nil, 0) == 0, size > 0 else { break }
        pid = info.kp_eproc.e_ppid
    }
    return result
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.first == "claude" else { exit(0) }

let input = FileHandle.standardInput.readDataToEndOfFile()
guard let message = AgentMessage(claudeHookInput: input, approvals: arguments.contains("--approvals"), ancestors: ancestors()),
    let socket = AgentSocket.connect(to: AgentSocket.defaultURL),
    // Something else could be listening there, and it mustn't see requests or answer them.
    let app = AgentPeer.sibling("NotchDeck"), let peer = AgentPeer.verifiedToken(running: app, on: socket),
    // Nothing can answer before the question is sent.
    !AgentSocket.hasInput(socket),
    AgentSocket.writeLine(message, to: socket)
else { exit(0) }

// The app checks who's calling while this process is still running, so wait until it has: it answers or hangs up.
let timeout = message.event == .permission ? AgentSocket.approvalTimeout : 1
if let line = AgentSocket.readLine(from: socket, timeout: timeout),
    message.event == .permission,
    // The socket could be shared with another process, so the answer must come from the very one that was checked.
    AgentPeer.token(on: socket) == peer,
    let decision = try? JSONDecoder().decode(AgentDecision.self, from: line),
    let output = decision.claudeHookOutput
{
    print(output)
}
exit(0)
