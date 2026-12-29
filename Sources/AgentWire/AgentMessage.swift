import Foundation

/// What `notchdeck-hook` tells the app about a coding agent, one JSON line per message.
public struct AgentMessage: Codable, Equatable, Sendable {
    public enum Event: String, Codable, Sendable {
        case working, needsYou, finished, idle, ended
        /// The agent is asking to use a tool, and the hook is waiting for an answer.
        case permission
    }

    public var event: Event
    public var session: String
    /// The name of the folder the agent works in.
    public var project: String
    /// The hook's parent processes, nearest first, so the app can find the terminal the agent runs in.
    public var ancestors: [Int32]
    /// Only for `permission`.
    public var request: Request?

    public struct Request: Codable, Equatable, Sendable {
        public var tool: String
        public var folder: String
        /// The tool's input as JSON, complete.
        public var input: String

        public init(tool: String, folder: String, input: String) {
            self.tool = tool
            self.folder = folder
            self.input = input
        }
    }

    public init(event: Event, session: String, project: String, ancestors: [Int32] = [], request: Request? = nil) {
        self.event = event
        self.session = session
        self.project = project
        self.ancestors = ancestors
        self.request = request
    }

    /// Larger requests can't be read properly in the notch, so they're left to the agent's own prompt.
    public static let requestLimit = 32 * 1024
    /// These need a real answer, not a yes or no.
    static let unanswerableTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    /// Reduces a Claude Code hook's input to what the notch shows. Prompts, replies, commands and code are dropped
    /// here, before anything leaves the hook. The one exception is a permission request, and only if `approvals` is on.
    public init?(claudeHookInput data: Data, approvals: Bool, ancestors: [Int32] = []) {
        guard let input = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let name = input["hook_event_name"] as? String,
            let session = input["session_id"] as? String
        else { return nil }
        let folder = input["cwd"] as? String ?? ""

        let event: Event
        var request: Request?
        switch name {
        case "UserPromptSubmit", "PostToolUse": event = .working
        case "Stop": event = .finished
        case "SessionEnd": event = .ended
        case "Notification":
            switch input["notification_type"] as? String {
            case "permission_prompt", "elicitation_dialog": event = .needsYou
            case "idle_prompt": event = .idle
            default: return nil
            }
        case "PermissionRequest":
            request = approvals ? Self.request(input, folder: folder) : nil
            event = request == nil ? .needsYou : .permission
        default: return nil
        }
        self.init(
            event: event, session: session, project: URL(fileURLWithPath: folder).lastPathComponent, ancestors: ancestors, request: request)
    }

    private static func request(_ input: [String: Any], folder: String) -> Request? {
        guard let tool = input["tool_name"] as? String, !unanswerableTools.contains(tool),
            let toolInput = input["tool_input"] as? [String: Any],
            let json = try? JSONSerialization.data(withJSONObject: toolInput, options: [.sortedKeys, .withoutEscapingSlashes]),
            json.count <= requestLimit
        else { return nil }
        return Request(tool: tool, folder: folder, input: String(decoding: json, as: UTF8.self))
    }
}

public enum AgentDecision: String, Codable, Sendable {
    /// `none` leaves it to the agent's own prompt.
    case allow, deny, none

    /// What a PermissionRequest hook prints. Nothing at all for `none`.
    public var claudeHookOutput: String? {
        switch self {
        case .allow:
            #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#
        case .deny:
            #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"The user denied this in NotchDeck."}}}"#
        case .none: nil
        }
    }
}
