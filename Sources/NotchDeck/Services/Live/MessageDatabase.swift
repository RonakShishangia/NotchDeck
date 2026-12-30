import Foundation
import SQLite3

struct IncomingMessage: Equatable, Identifiable {
    var id: Int64
    /// A phone number or email address.
    var sender: String
    /// Messages' own name for the conversation, needed to reply to it.
    var chat: String?
    var groupName: String?
    var text: String
    var date: Date
}

/// Reads new messages from the Messages database on this Mac. It's opened read-only, for one query at a time.
struct MessageDatabase {
    enum Failure: Error { case cannotOpen, cannotRead }

    var url: URL

    static let standard = MessageDatabase(
        url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Messages/chat.db"))

    func lastID() throws -> Int64 {
        try query("SELECT IFNULL(MAX(ROWID), 0) FROM message", bind: nil) { sqlite3_column_int64($0, 0) }.first ?? 0
    }

    /// Messages sent to you after `id`: no reactions, no "named the conversation", none of your own.
    func messages(after id: Int64) throws -> [IncomingMessage] {
        let sql = """
            SELECT m.ROWID, h.id, c.guid, c.display_name, c.style, m.text, m.attributedBody, m.date, m.cache_has_attachments
            FROM message m
            LEFT JOIN handle h ON h.ROWID = m.handle_id
            LEFT JOIN chat_message_join j ON j.message_id = m.ROWID
            LEFT JOIN chat c ON c.ROWID = j.chat_id
            WHERE m.ROWID > ? AND m.is_from_me = 0 AND m.item_type = 0 AND IFNULL(m.associated_message_type, 0) = 0
            GROUP BY m.ROWID ORDER BY m.ROWID LIMIT 50
            """
        return try query(sql, bind: id) { row in
            let body = sqlite3_column_blob(row, 6).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(row, 6))) }
            var text = Self.string(row, 5) ?? body.flatMap(Self.text(inAttributedBody:)) ?? ""
            // Pictures and files stand in the text as this one character.
            text = text.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { text = sqlite3_column_int(row, 8) != 0 ? String(localized: "Attachment") : String(localized: "New message") }
            let time = Double(sqlite3_column_int64(row, 7))
            return IncomingMessage(
                id: sqlite3_column_int64(row, 0), sender: Self.string(row, 1) ?? String(localized: "Unknown"), chat: Self.string(row, 2),
                groupName: sqlite3_column_int(row, 4) == 43
                    ? (Self.string(row, 3).flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Group")) : nil,
                text: text,
                // Billionths of a second since 2001, or seconds in very old databases.
                date: Date(timeIntervalSinceReferenceDate: time > 1e11 ? time / 1e9 : time))
        }
    }

    private static func string(_ row: OpaquePointer, _ column: Int32) -> String? {
        sqlite3_column_text(row, column).map { String(cString: $0) }
    }

    private func query<Value>(_ sql: String, bind: Int64?, read: (OpaquePointer) -> Value) throws -> [Value] {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK else {
            throw Failure.cannotOpen
        }
        sqlite3_busy_timeout(database, 1_000)
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            // A file you're not allowed to read only fails here.
            throw sqlite3_errcode(database) == SQLITE_ERROR ? Failure.cannotRead : Failure.cannotOpen
        }
        if let bind { sqlite3_bind_int64(statement, 1, bind) }
        var values: [Value] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: values.append(read(statement))
            case SQLITE_DONE: return values
            default: throw Failure.cannotRead
            }
        }
    }

    /// The plain text in an archived attributed string. Newer versions of macOS leave the text column empty and store
    /// only this. The message comes from someone else, so its bytes are only ever looked at, never unarchived.
    static func text(inAttributedBody data: Data) -> String? {
        let bytes = [UInt8](data)
        guard let name = bytes.firstRange(of: Array("NSString".utf8)) else { return nil }
        // A few bytes about the class, then "+" and the length.
        guard let plus = bytes[name.upperBound..<min(name.upperBound + 12, bytes.count)].firstIndex(of: 0x2B) else { return nil }
        var index = plus + 1
        func little(_ count: Int) -> Int? {
            guard index + count <= bytes.count else { return nil }
            defer { index += count }
            return bytes[index..<index + count].reversed().reduce(0) { $0 << 8 | Int($1) }
        }
        guard let first = little(1) else { return nil }
        let length: Int? =
            switch first {
            case 0x81: little(2)
            case 0x82: little(4)
            case ..<0x80: first
            default: nil
            }
        guard let length, length <= bytes.count - index else { return nil }
        return String(bytes: bytes[index..<index + length], encoding: .utf8)
    }
}
