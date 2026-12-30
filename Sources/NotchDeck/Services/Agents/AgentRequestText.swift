import AgentWire
import Foundation

/// A permission request, written out in full for the approval card. Nothing is shortened or left out: what you allow
/// is exactly what you were shown.
struct AgentRequestText: Equatable {
    var title: String
    var lines: [String]

    init(_ request: AgentMessage.Request) {
        var fields = (try? JSONSerialization.jsonObject(with: Data(request.input.utf8))) as? [String: Any] ?? [:]
        var lines: [String] = []
        switch request.tool {
        case "Bash":
            title = String(localized: "Run a command")
            if let command = fields.removeValue(forKey: "command") as? String { lines += Self.split(command) }
        case "Edit", "Write", "NotebookEdit":
            title = request.tool == "Write" ? String(localized: "Write a file") : String(localized: "Edit a file")
            if let path = (fields.removeValue(forKey: "file_path") ?? fields.removeValue(forKey: "notebook_path")) as? String {
                lines += Self.split(path)
            }
        case "WebFetch":
            title = String(localized: "Open a web page")
            if let url = fields.removeValue(forKey: "url") as? String { lines += Self.split(url) }
        default:
            title = String(localized: "Use \(Self.visible(request.tool))")
            // The title is one line and can be cut off, so the full name goes here too.
            lines += Self.field("tool", request.tool)
        }
        // The agent wrote the description, so it goes last, and labelled.
        let description = fields.removeValue(forKey: "description")
        for key in fields.keys.sorted() { lines += Self.field(key, fields[key]) }
        if let description { lines += Self.field("description", description) }
        if lines.isEmpty { lines = [String(localized: "(no details)")] }
        self.lines = lines + Self.field("folder", request.folder)
    }

    private static func field(_ key: String, _ value: Any?) -> [String] {
        let text: String
        if let string = value as? String {
            text = string
        } else if let value,
            let data = try? JSONSerialization.data(
                withJSONObject: value, options: [.fragmentsAllowed, .prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        {
            text = String(decoding: data, as: UTF8.self)
        } else {
            text = ""
        }
        let lines = split(text)
        return lines.count == 1 ? ["\(visible(key)): \(lines[0])"] : ["\(visible(key)):"] + lines.map { "  " + $0 }
    }

    private static func split(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map {
            visible(String($0))
        }
    }

    /// Spells out characters that would hide or reorder text, such as right-to-left overrides and zero-width spaces.
    static func visible(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            let isHidden =
                switch scalar.properties.generalCategory {
                case .control: scalar != "\t"
                case .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: true
                case .spaceSeparator: scalar != " "
                default: scalar.properties.isDefaultIgnorableCodePoint
                }
            if isHidden {
                result.append(contentsOf: "⟨U+\(String(format: "%04X", scalar.value))⟩".unicodeScalars)
            } else {
                result.append(scalar)
            }
        }
        return String(result)
    }
}
