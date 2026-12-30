import Foundation

/// Downloads a file from a link you paste on the Shelf, into your Downloads folder.
///
/// It only runs when you click, only over HTTPS, and sends no cookies or saved sign-ins. Files are marked as
/// downloaded from the internet, so macOS checks apps and scripts before they first open.
enum LinkDownload {
    enum Failure: LocalizedError, Equatable {
        case notALink, status(Int), webPage

        var errorDescription: String? {
            switch self {
            case .notALink: String(localized: "Copy a link that starts with https:// first.")
            case .status(let code): String(localized: "The website answered with error \(code).")
            case .webPage: String(localized: "That link opens a web page, not a file.")
            }
        }
    }

    /// The link in copied text, if that's all there is and it's HTTPS without a sign-in in it.
    static func link(in text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text), url.scheme?.lowercased() == "https",
            url.host?.isEmpty == false, url.user == nil, url.password == nil
        else { return nil }
        return url
    }

    /// A plain file name from what the website suggests: never a path or a hidden file.
    static func fileName(suggested: String?) -> String {
        let cleaned = (suggested ?? "")
            .components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        guard !cleaned.isEmpty else { return String(localized: "Download") }
        guard cleaned.utf8.count > 200 else { return cleaned }
        let type = String((cleaned as NSString).pathExtension.prefix(16))
        return String(cleaned.prefix(50)) + (type.isEmpty ? "" : "." + type)
    }

    /// "photo.png", then "photo 2.png" and so on, so nothing is overwritten.
    static func freeURL(for name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension
        let type = (name as NSString).pathExtension
        var url = folder.appendingPathComponent(name)
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(number)" + (type.isEmpty ? "" : ".\(type)"))
            number += 1
        }
        return url
    }

    static func check(_ response: URLResponse) throws {
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw Failure.status(http.statusCode) }
        if response.mimeType == "text/html" { throw Failure.webPage }
    }

    static func fetch(_ link: URL, into folder: URL, onStart: (@Sendable (Progress) -> Void)? = nil) async throws -> URL {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (temporary, response) = try await session.download(from: link, delegate: onStart.map(TaskWatcher.init))
        defer { try? FileManager.default.removeItem(at: temporary) }
        try check(response)
        return try store(temporary, named: fileName(suggested: response.suggestedFilename), from: link, in: folder)
    }

    /// Hands over the download's progress as soon as it exists.
    private final class TaskWatcher: NSObject, URLSessionTaskDelegate {
        let onStart: @Sendable (Progress) -> Void
        init(_ onStart: @escaping @Sendable (Progress) -> Void) { self.onStart = onStart }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) { onStart(task.progress) }
    }

    /// Marks the file as downloaded before it gets its real name, so it's never there without the mark.
    static func store(_ temporary: URL, named name: String, from link: URL, in folder: URL) throws -> URL {
        var marked = temporary
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineAgentNameKey as String: "NotchDeck",
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
            kLSQuarantineDataURLKey as String: link,
        ]
        try marked.setResourceValues(values)
        let destination = freeURL(for: name, in: folder)
        try FileManager.default.moveItem(at: marked, to: destination)
        return destination
    }
}
