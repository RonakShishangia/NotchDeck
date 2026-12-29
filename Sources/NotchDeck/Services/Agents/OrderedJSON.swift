import Foundation

/// JSON that keeps its key order and its numbers exactly as written, so editing someone's settings file changes only
/// what it's meant to. Strict: comments or trailing commas are an error, and the file is then left alone.
indirect enum OrderedJSON: Equatable {
    case object([(key: String, value: OrderedJSON)])
    case array([OrderedJSON])
    case string(String)
    /// A number, true, false or null, as written.
    case literal(String)

    struct SyntaxError: Error {}

    static func == (lhs: OrderedJSON, rhs: OrderedJSON) -> Bool {
        switch (lhs, rhs) {
        case (.object(let a), .object(let b)): a.count == b.count && zip(a, b).allSatisfy { $0.key == $1.key && $0.value == $1.value }
        case (.array(let a), .array(let b)): a == b
        case (.string(let a), .string(let b)): a == b
        case (.literal(let a), .literal(let b)): a == b
        default: false
        }
    }

    subscript(key: String) -> OrderedJSON? {
        get {
            guard case .object(let members) = self else { return nil }
            return members.last { $0.key == key }?.value
        }
        set {
            guard case .object(var members) = self else { return }
            if let index = members.lastIndex(where: { $0.key == key }) {
                if let newValue { members[index].value = newValue } else { members.remove(at: index) }
            } else if let newValue {
                members.append((key, newValue))
            }
            self = .object(members)
        }
    }

    var elements: [OrderedJSON]? { if case .array(let elements) = self { elements } else { nil } }
    var text: String? { if case .string(let text) = self { text } else { nil } }

    // MARK: Reading

    init(_ data: Data) throws {
        // Foundation decides what's valid JSON; the parser below only has to preserve it.
        _ = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
        guard let string = String(data: data, encoding: .utf8) else { throw SyntaxError() }
        var parser = Parser(scalars: Array(string.unicodeScalars))
        self = try parser.document()
    }

    private struct Parser {
        let scalars: [Unicode.Scalar]
        var index = 0
        var depth = 0

        mutating func document() throws -> OrderedJSON {
            let value = try self.value()
            skipSpace()
            guard index == scalars.count else { throw SyntaxError() }
            return value
        }

        private var next: Unicode.Scalar? { index < scalars.count ? scalars[index] : nil }

        private mutating func skipSpace() {
            while let next, " \t\r\n".unicodeScalars.contains(next) { index += 1 }
        }

        private mutating func take(_ scalar: Unicode.Scalar) -> Bool {
            skipSpace()
            guard next == scalar else { return false }
            index += 1
            return true
        }

        private mutating func value() throws -> OrderedJSON {
            depth += 1
            defer { depth -= 1 }
            guard depth < 200 else { throw SyntaxError() }
            skipSpace()
            switch next {
            case "{":
                index += 1
                var members: [(key: String, value: OrderedJSON)] = []
                if take("}") { return .object(members) }
                repeat {
                    skipSpace()
                    let key = try string()
                    guard take(":") else { throw SyntaxError() }
                    members.append((key, try value()))
                } while take(",")
                guard take("}") else { throw SyntaxError() }
                return .object(members)
            case "[":
                index += 1
                var elements: [OrderedJSON] = []
                if take("]") { return .array(elements) }
                repeat { elements.append(try value()) } while take(",")
                guard take("]") else { throw SyntaxError() }
                return .array(elements)
            case "\"":
                return .string(try string())
            default:
                let start = index
                while let next, !",]} \t\r\n".unicodeScalars.contains(next) { index += 1 }
                guard index > start else { throw SyntaxError() }
                return .literal(string(from: start, to: index))
            }
        }

        private func string(from start: Int, to end: Int) -> String {
            var view = String.UnicodeScalarView()
            view.append(contentsOf: scalars[start..<end])
            return String(view)
        }

        private mutating func string() throws -> String {
            guard next == "\"" else { throw SyntaxError() }
            let start = index
            index += 1
            while let next, next != "\"" { index += next == "\\" ? 2 : 1 }
            guard next == "\"" else { throw SyntaxError() }
            index += 1
            return try JSONDecoder().decode(String.self, from: Data(string(from: start, to: index).utf8))
        }
    }

    // MARK: Writing

    /// Two-space indentation, the way Claude Code writes its own settings.
    func formatted(indent: Int = 0) -> String {
        let inner = String(repeating: "  ", count: indent + 1)
        let outer = String(repeating: "  ", count: indent)
        switch self {
        case .object(let members):
            guard !members.isEmpty else { return "{}" }
            let lines = members.map { "\(inner)\(Self.quoted($0.key)): \($0.value.formatted(indent: indent + 1))" }
            return "{\n\(lines.joined(separator: ",\n"))\n\(outer)}"
        case .array(let elements):
            guard !elements.isEmpty else { return "[]" }
            return "[\n\(elements.map { inner + $0.formatted(indent: indent + 1) }.joined(separator: ",\n"))\n\(outer)]"
        case .string(let string): return Self.quoted(string)
        case .literal(let literal): return literal
        }
    }

    private static func quoted(_ string: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(string)).map { String(decoding: $0, as: UTF8.self) } ?? "\"\""
    }
}
