import Foundation

/// The optional tools on the Desk tab. Each has its own switch in Settings › Extras, and all start off.
enum DeskTool: String, CaseIterable, Identifiable {
    case notes, todo, countdown, teleprompter, typewriter, shell

    var id: String { rawValue }

    var title: String {
        switch self {
        case .notes: String(localized: "Notes")
        case .todo: String(localized: "To-do")
        case .countdown: String(localized: "Countdown")
        case .teleprompter: String(localized: "Teleprompter")
        case .typewriter: String(localized: "Typewriter")
        case .shell: String(localized: "Shell")
        }
    }

    var symbol: String {
        switch self {
        case .notes: "note.text"
        case .todo: "checklist"
        case .countdown: "calendar"
        case .teleprompter: "text.alignleft"
        case .typewriter: "keyboard"
        case .shell: "terminal"
        }
    }
}

/// Everything you write on the Desk.
struct DeskContent: Codable, Equatable {
    struct Todo: Codable, Equatable, Identifiable {
        var id = UUID()
        var text: String
        var isDone = false
    }

    struct Countdown: Codable, Equatable, Identifiable {
        var id = UUID()
        var title: String
        var date: Date

        /// Whole calendar days until the date: 0 is today, and negative is in the past.
        func days(from now: Date, calendar: Calendar = .current) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        }

        static func label(days: Int) -> String {
            switch days {
            case 0: String(localized: "Today")
            case 1: String(localized: "Tomorrow")
            case -1: String(localized: "Yesterday")
            case 2...: String(localized: "\(days) days")
            default: String(localized: "\(-days) days ago")
            }
        }
    }

    static let todoLimit = 100
    static let countdownLimit = 8

    var notes = ""
    var todos: [Todo] = []
    var countdowns: [Countdown] = []
    var script = ""
    var page = ""

    init() {}

    /// Missing parts are empty, so a file from another version still opens.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        notes = try values.decodeIfPresent(String.self, forKey: .notes) ?? ""
        todos = try values.decodeIfPresent([Todo].self, forKey: .todos) ?? []
        countdowns = try values.decodeIfPresent([Countdown].self, forKey: .countdowns) ?? []
        script = try values.decodeIfPresent(String.self, forKey: .script) ?? ""
        page = try values.decodeIfPresent(String.self, forKey: .page) ?? ""
    }

    /// Blank and extra items are refused. Returns whether it was added.
    @discardableResult
    mutating func addTodo(_ text: String) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, todos.count < Self.todoLimit else { return false }
        todos.append(Todo(text: text))
        return true
    }

    @discardableResult
    mutating func addCountdown(_ title: String, on date: Date) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, countdowns.count < Self.countdownLimit else { return false }
        countdowns.append(Countdown(title: title, date: date))
        countdowns.sort { $0.date < $1.date }
        return true
    }
}

/// Saves the Desk in one file on this Mac, readable only by your account.
struct DeskFile {
    let url: URL

    /// `~/Library/Application Support/NotchDeck/Desk/desk.json`
    static var defaultURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("NotchDeck/Desk/desk.json")
    }

    /// A file that can't be read is set aside, not overwritten: it may be the only copy of someone's notes.
    func load() throws -> DeskContent {
        guard FileManager.default.fileExists(atPath: url.path) else { return DeskContent() }
        let data = try Data(contentsOf: url)
        do {
            return try JSONDecoder().decode(DeskContent.self, from: data)
        } catch {
            let aside = url.deletingLastPathComponent().appendingPathComponent("desk-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try FileManager.default.moveItem(at: url, to: aside)
            Log.app.error("The Desk file couldn't be read and was set aside")
            return DeskContent()
        }
    }

    func save(_ content: DeskContent) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(content).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Where the teleprompter is in the script. Playing is worked out from the clock, so nothing ticks here.
struct Prompter: Equatable {
    static let speeds: ClosedRange<Double> = 10...90
    static let step: Double = 10

    /// Points per second.
    private(set) var speed: Double = 30
    private(set) var startedAt: Date?
    private var base: Double = 0

    var isPlaying: Bool { startedAt != nil }

    init(speed: Double = 30) {
        self.speed = min(max(speed, Self.speeds.lowerBound), Self.speeds.upperBound)
    }

    func offset(at now: Date) -> Double {
        base + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0) * speed
    }

    mutating func play(at now: Date) {
        if startedAt == nil { startedAt = now }
    }

    mutating func pause(at now: Date) {
        base = offset(at: now)
        startedAt = nil
    }

    mutating func restart() {
        base = 0
        startedAt = nil
    }

    /// Changing speed carries on from the same line.
    mutating func changeSpeed(by change: Double, at now: Date) {
        let wasPlaying = isPlaying
        pause(at: now)
        speed = min(max(speed + change, Self.speeds.lowerBound), Self.speeds.upperBound)
        if wasPlaying { play(at: now) }
    }
}

@MainActor
final class DeskStore: ObservableObject {
    @Published var content = DeskContent() {
        didSet { if content != oldValue { saveSoon() } }
    }
    /// Turning a tool off hides it. What you wrote is kept.
    @Published var enabled: Set<DeskTool> {
        didSet { defaults.set(enabled.map(\.rawValue).sorted(), forKey: "deskTools") }
    }
    @Published var selected: DeskTool {
        didSet { defaults.set(selected.rawValue, forKey: "deskTool") }
    }
    @Published var prompter: Prompter {
        didSet { if prompter.speed != oldValue.speed { defaults.set(prompter.speed, forKey: "prompterSpeed") } }
    }
    /// The teleprompter listens and keeps to your pace. Off until you turn it on.
    @Published var followsVoice: Bool {
        didSet { defaults.set(followsVoice, forKey: "prompterFollowsVoice") }
    }
    @Published var typewriterSounds: Bool {
        didSet { defaults.set(typewriterSounds, forKey: "typewriterSounds") }
    }
    @Published private(set) var saveFailed = false

    private let defaults: UserDefaults
    private let file: DeskFile?
    private var pendingSave: DispatchWorkItem?

    init(file: DeskFile? = DeskFile.defaultURL.map(DeskFile.init), defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = Set((defaults.stringArray(forKey: "deskTools") ?? []).compactMap(DeskTool.init(rawValue:)))
        selected = DeskTool(rawValue: defaults.string(forKey: "deskTool") ?? "") ?? .notes
        prompter = Prompter(speed: defaults.object(forKey: "prompterSpeed") as? Double ?? 30)
        followsVoice = defaults.bool(forKey: "prompterFollowsVoice")
        typewriterSounds = defaults.object(forKey: "typewriterSounds") as? Bool ?? true
        do {
            content = try file?.load() ?? DeskContent()
            self.file = file
        } catch {
            // Can't be read or set aside, so don't write over it either.
            self.file = nil
            saveFailed = true
            Log.app.error("The Desk file couldn't be opened: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// The tools that are on, in a fixed order.
    var tools: [DeskTool] { DeskTool.allCases.filter(enabled.contains) }

    /// The tool on screen: the one last used, or the first that's on.
    var current: DeskTool? { enabled.contains(selected) ? selected : tools.first }

    private func saveSoon() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.saveNow() } }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    /// Writes anything not saved yet. Also called when NotchDeck quits.
    func saveNow() {
        guard pendingSave != nil else { return }
        pendingSave?.cancel()
        pendingSave = nil
        do {
            guard let file else { throw CocoaError(.fileWriteUnknown) }
            try file.save(content)
            saveFailed = false
        } catch {
            saveFailed = true
            Log.app.error("The Desk couldn't be saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    #if DEBUG
        /// Sample writing for `--snapshot` renders. Never saved.
        func debugShowSample(_ tool: DeskTool) {
            var sample = DeskContent()
            sample.notes = "Ask Priya about the harbour photos\nBook the 9:40 ferry, not the 10:15"
            for text in ["Send the invoice", "Reply to the print shop", "Water the plants"] { sample.addTodo(text) }
            sample.todos[2].isDone = true
            let day: TimeInterval = 86_400
            sample.addCountdown("Launch", on: Date() + 12 * day)
            sample.addCountdown("Lisbon", on: Date() + 41 * day)
            sample.addCountdown("Renew passport", on: Date() + day)
            sample.script =
                "Good morning, and thanks for coming. Today I'd like to show you what we've been building since the spring, and why we think it changes how you'll use your Mac."
            sample.page = "Dear Mara,\n\nThe harbour is quiet today. I have the window open and nothing to do but write to you."
            enabled = Set(DeskTool.allCases)
            selected = tool
            content = sample
            pendingSave?.cancel()
            pendingSave = nil
        }
    #endif
}
