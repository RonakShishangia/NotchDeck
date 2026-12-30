import AppKit

/// Lyrics with a time for each line, from an .lrc file.
struct Lyrics: Equatable {
    struct Line: Equatable {
        var time: Double
        var text: String
    }

    var lines: [Line]

    /// Reads "[01:23.45]Text", with several times for a repeated line, and "[offset:+250]" in milliseconds.
    init?(lrc: String) {
        var lines: [Line] = []
        var offset = 0.0
        for row in lrc.components(separatedBy: .newlines) {
            var rest = row.trimmingCharacters(in: .whitespaces)[...]
            var times: [Double] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<end]
                if let time = Self.time(tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:"), let value = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = value / 1_000
                }
                rest = rest[rest.index(after: end)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            lines += times.map { Line(time: $0, text: text) }
        }
        guard lines.contains(where: { !$0.text.isEmpty }) else { return nil }
        // A positive offset shows lines sooner.
        self.lines = lines.map { Line(time: max(0, $0.time - offset), text: $0.text) }.sorted { $0.time < $1.time }
    }

    private static func time(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":")
        guard (2...3).contains(parts.count) else { return nil }
        let numbers = parts.compactMap { Double($0.replacingOccurrences(of: ",", with: ".")) }
        guard numbers.count == parts.count, numbers.allSatisfy({ $0 >= 0 && $0.isFinite }) else { return nil }
        return numbers.reduce(0) { $0 * 60 + $1 }
    }

    func line(at position: Double) -> String? {
        lines.last { $0.time <= position }.flatMap { $0.text.isEmpty ? nil : $0.text }
    }

    func nextChange(after position: Double) -> Double? { lines.first { $0.time > position }?.time }
}

/// Shows the line being sung under the closed notch. Off until you turn it on. NotchDeck comes with no lyrics: they're
/// from a folder of .lrc files you choose, or a server whose address you enter.
@MainActor
final class LyricsStore: ObservableObject {
    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: "lyricsEnabled")
            reload()
        }
    }
    @Published private(set) var folder: URL?
    @Published private(set) var server: String
    @Published private(set) var line: String?
    /// True while a song with lyrics plays, even between lines, so the notch doesn't keep changing size.
    @Published private(set) var isShowing = false
    @Published private(set) var problem: String?

    private let defaults: UserDefaults
    private let fetch: WebData.Fetch
    private var track: NowPlaying?
    private var loadedKey: String?
    private var lyrics: Lyrics?
    private var timer: Timer?
    private var task: Task<Void, Never>?

    init(defaults: UserDefaults = .standard, fetch: @escaping WebData.Fetch = WebData.fetch) {
        self.defaults = defaults
        self.fetch = fetch
        isEnabled = defaults.bool(forKey: "lyricsEnabled")
        folder = defaults.string(forKey: "lyricsFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
        server = defaults.string(forKey: "lyricsServer") ?? ""
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Choose")
        panel.message = String(localized: "Choose the folder with your .lrc files, named \u{201C}Artist - Title.lrc\u{201D}.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setFolder(url)
    }

    func setFolder(_ url: URL?) {
        folder = url
        defaults.set(url?.path, forKey: "lyricsFolder")
        reload()
    }

    /// Accepts an https address, or nothing to stop using a server.
    func setServer(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty || LinkDownload.link(in: text) != nil else {
            problem = WebData.Failure.notHTTPS.localizedDescription
            return
        }
        problem = nil
        server = text
        defaults.set(text, forKey: "lyricsServer")
        reload()
    }

    func update(_ track: NowPlaying?) {
        self.track = track
        guard isEnabled, let track else { return clear() }
        if loadedKey != track.trackKey { load(track) }
        tick()
    }

    private func reload() {
        clear()
        update(track)
    }

    private func clear() {
        loadedKey = nil
        lyrics = nil
        task?.cancel()
        tick()
    }

    private func load(_ track: NowPlaying) {
        let key = track.trackKey
        loadedKey = key
        lyrics = nil
        task?.cancel()
        let folder = folder
        let request = Self.request(server: server, track: track)
        let fetch = fetch
        task = Task {
            var found = await Task.detached { folder.flatMap { Self.find(artist: track.artist, title: track.title, in: $0) } }.value
            if found == nil, let request, let (data, response) = try? await fetch(request), response.statusCode == 200 {
                found = Self.parse(data)
            }
            guard !Task.isCancelled, loadedKey == key else { return }
            lyrics = found
            tick()
        }
    }

    /// Sets the current line and wakes up again when the next one starts.
    private func tick() {
        timer?.invalidate()
        timer = nil
        guard isEnabled, let lyrics, let track, track.isPlaying else {
            if isShowing { isShowing = false }
            if line != nil { line = nil }
            return
        }
        let position = track.position(at: Date())
        let current = lyrics.line(at: position)
        if line != current { line = current }
        let next = lyrics.nextChange(after: position)
        // Shown from the first line to a few seconds after the last.
        let shows = next != nil || position - (lyrics.lines.last?.time ?? 0) < 8
        if isShowing != shows { isShowing = shows }
        guard shows else { return }
        let timer = Timer(timeInterval: max(0.05, (next ?? position + 8) - position), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: Sources

    nonisolated static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter {
            $0.isLetter || $0.isNumber
        }
    }

    /// "Artist - Title.lrc", or just "Title.lrc". Ignores case, accents and punctuation.
    nonisolated static func find(artist: String, title: String, in folder: URL) -> Lyrics? {
        let wanted = [normalize(artist + title), normalize(title)]
        guard !wanted[1].isEmpty,
            let names = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey], options: .skipsHiddenFiles)
        else { return nil }
        let files = names.filter { $0.pathExtension.lowercased() == "lrc" }
        for name in wanted {
            guard let file = files.first(where: { normalize($0.deletingPathExtension().lastPathComponent) == name }),
                let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 500_000,
                let data = try? Data(contentsOf: file)
            else { continue }
            return Lyrics(lrc: String(decoding: data, as: UTF8.self))
        }
        return nil
    }

    /// The request LRCLIB and servers like it understand: GET /api/get.
    nonisolated static func request(server: String, track: NowPlaying) -> URLRequest? {
        guard let base = LinkDownload.link(in: server), !track.title.isEmpty, !track.artist.isEmpty,
            var parts = URLComponents(url: base.appendingPathComponent("api/get"), resolvingAgainstBaseURL: false)
        else { return nil }
        parts.queryItems = [
            .init(name: "artist_name", value: track.artist), .init(name: "track_name", value: track.title),
            .init(name: "album_name", value: track.album), .init(name: "duration", value: String(Int(track.duration.rounded()))),
        ]
        return parts.url.map { URLRequest(url: $0) }
    }

    nonisolated static func parse(_ data: Data) -> Lyrics? {
        struct Answer: Decodable { var syncedLyrics: String? }
        return (try? JSONDecoder().decode(Answer.self, from: data))?.syncedLyrics.flatMap(Lyrics.init(lrc:))
    }

    #if DEBUG
        func debugShowSample(_ text: String?) {
            line = text
            isShowing = text != nil
        }
    #endif
}
