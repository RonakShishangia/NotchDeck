import AppKit

struct AirDropRecord: Identifiable, Equatable {
    enum Outcome: Equatable {
        case sending, sent, cancelled
        case failed(String)
    }

    let id = UUID()
    let summary: String
    let date: Date
    var outcome: Outcome
}

/// What's on the general pasteboard, judged from its types only. Reading the types never
/// triggers macOS's paste-privacy prompt; the contents are read only when the user taps Send.
enum ClipboardKind: Equatable {
    case files, image, link, text, empty

    static var current: ClipboardKind { detect(in: .general) }

    /// An image counts only when the copy has no text, as in clipboard history: cells copied from a
    /// spreadsheet carry a picture of themselves, but it's the text people mean to send.
    static func detect(in pasteboard: NSPasteboard) -> ClipboardKind {
        let types = pasteboard.types ?? []
        if types.contains(.fileURL) { return .files }
        if !types.contains(.string), types.contains(.png) || types.contains(.tiff) { return .image }
        if types.contains(.URL) { return .link }
        if types.contains(.string) { return .text }
        return .empty
    }

    /// The copied image's bytes, preferring PNG. Reading them is what macOS's paste-privacy prompt guards.
    static func imageData(in pasteboard: NSPasteboard) -> Data? {
        pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
    }

    var title: String {
        switch self {
        case .files: String(localized: "Copied files")
        case .image: String(localized: "Copied image")
        case .link: String(localized: "Copied link")
        case .text: String(localized: "Copied text")
        case .empty: String(localized: "Clipboard")
        }
    }

    var subtitle: String {
        switch self {
        case .files: String(localized: "Sends the files you copied in Finder")
        case .image: String(localized: "Arrives as a PNG image")
        case .link: String(localized: "Opens on the other device")
        case .text: String(localized: "Arrives as a text file")
        case .empty: String(localized: "Copy something to send it")
        }
    }

    var symbol: String {
        switch self {
        case .files: "doc.on.doc.fill"
        case .image: "photo"
        case .link: "link"
        case .text: "text.alignleft"
        case .empty: "doc.on.clipboard"
        }
    }
}

/// Sends files, links and text through the system AirDrop service. macOS shows its own picker
/// of nearby devices; apps can't list or choose devices themselves.
@MainActor
final class AirDropService: NSObject, ObservableObject, NSSharingServiceDelegate {
    @Published private(set) var lastRecord: AirDropRecord?

    var onFinish: (@MainActor (AirDropRecord) -> Void)?

    private var activeService: NSSharingService?

    // MARK: - Sending

    func send(files urls: [URL]) {
        guard !urls.isEmpty else { return }
        send(items: urls.map { $0 as NSURL }, summary: Self.summary(for: urls))
    }

    func sendLink(_ url: URL) {
        send(items: [url as NSURL], summary: url.host ?? String(localized: "Link"))
    }

    /// A copied image goes as a temporary PNG file, like text, so it arrives as a picture on the other device.
    func sendImage(_ data: Data) {
        do {
            let file = try Self.writeImage(data, in: Self.temporaryFolder(), date: Date())
            send(items: [file as NSURL], summary: String(localized: "Image"))
        } catch {
            record(.failed(String(localized: "Couldn't prepare the image to send")), summary: String(localized: "Image"))
        }
    }

    /// Writes copied image data as `Copied image <date> at <time>.png`, re-encoding TIFF as PNG.
    nonisolated static func writeImage(_ data: Data, in folder: URL, date: Date) throws -> URL {
        guard let png = ClipImage.pngData(from: data) else { throw CocoaError(.fileWriteUnknown) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let file = folder.appendingPathComponent("Copied image \(formatter.string(from: date)).png")
        try png.write(to: file, options: .atomic)
        return file
    }

    private static func temporaryFolder() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NotchDeck AirDrop", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// AirDrop on the Mac can't send a bare string, so text goes as a temporary .txt file.
    func sendText(_ text: String) {
        let folder = Self.temporaryFolder()

        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? String(localized: "Text")
        let allowed = firstLine.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        let base = String(String.UnicodeScalarView(allowed)).trimmingCharacters(in: .whitespaces)
        let name = (base.isEmpty ? String(localized: "Text") : String(base.prefix(40))) + ".txt"
        let file = folder.appendingPathComponent(name)

        do {
            try text.write(to: file, atomically: true, encoding: .utf8)
            send(items: [file as NSURL], summary: String(localized: "Text"))
        } catch {
            record(.failed(String(localized: "Couldn't prepare the text to send")), summary: String(localized: "Text"))
        }
    }

    /// Sends whatever was copied last: files, an image, a link, or text.
    func sendClipboard() {
        let pasteboard = NSPasteboard.general
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            send(files: urls)
            return
        }
        if ClipboardKind.detect(in: pasteboard) == .image, let data = ClipboardKind.imageData(in: pasteboard) {
            sendImage(data)
            return
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL],
            let url = urls.first, url.scheme == "http" || url.scheme == "https"
        {
            sendLink(url)
            return
        }
        guard let string = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty else {
            NSSound.beep()
            return
        }
        if let url = URL(string: string), url.scheme == "http" || url.scheme == "https", !string.contains(" ") {
            sendLink(url)
        } else {
            sendText(string)
        }
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.prompt = "AirDrop"
        panel.message = String(localized: "Choose files to send with AirDrop")
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            MainActor.assumeIsolated { self?.send(files: urls) }
        }
    }

    /// Finder's AirDrop window: lets nearby devices see this Mac and shows incoming transfers.
    func openAirDropWindow() {
        let fallback = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app/Contents/Applications/AirDrop.app")
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.finder.Open-AirDrop") ?? fallback
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private func send(items: [Any], summary: String) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: items) else {
            NSSound.beep()
            record(.failed(String(localized: "AirDrop isn't available. Check that Wi-Fi and Bluetooth are on.")), summary: summary)
            return
        }
        service.delegate = self
        activeService = service
        lastRecord = AirDropRecord(summary: summary, date: Date(), outcome: .sending)
        // The device picker belongs to this app, so bring it forward above the user's windows.
        NSApp.activate()
        service.perform(withItems: items)
    }

    private func record(_ outcome: AirDropRecord.Outcome, summary: String) {
        let finished = AirDropRecord(summary: summary, date: Date(), outcome: outcome)
        lastRecord = finished
        onFinish?(finished)
    }

    private func finish(_ outcome: AirDropRecord.Outcome) {
        activeService = nil
        switch outcome {
        case .sent: Log.airdrop.info("AirDrop sent")
        case .cancelled: Log.airdrop.info("AirDrop cancelled")
        case .failed(let message): Log.airdrop.error("AirDrop failed: \(message, privacy: .public)")
        case .sending: break
        }
        guard var current = lastRecord else { return }
        current.outcome = outcome
        lastRecord = current
        onFinish?(current)
    }

    nonisolated static func summary(for urls: [URL]) -> String {
        if urls.count == 1 { return urls[0].lastPathComponent }
        return Plural.files(urls.count)
    }

    // MARK: - NSSharingServiceDelegate

    nonisolated func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        MainActor.assumeIsolated { finish(.sent) }
    }

    nonisolated func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        let nsError = error as NSError
        let cancelled = nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError
        let message = nsError.localizedDescription
        MainActor.assumeIsolated { finish(cancelled ? .cancelled : .failed(message)) }
    }
}
