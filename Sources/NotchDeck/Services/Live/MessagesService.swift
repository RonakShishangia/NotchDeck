import AppKit
import Contacts

/// Shows new iMessages and texts in the notch, and sends a reply when you press Send. Off until you turn it on.
///
/// macOS has no official way to do this, so it reads the Messages database, which needs Full Disk Access, and a macOS
/// update could stop it working. Messages stay in memory only until the pop-up or reply is gone.
@MainActor
final class MessagesService: ObservableObject {
    enum Access { case unknown, granted, denied }

    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            defaults.set(isEnabled, forKey: "messagesEnabled")
            isEnabled ? start() : stop()
        }
    }
    /// The text is blurred until you point at it.
    @Published var blursText: Bool { didSet { defaults.set(blursText, forKey: "messagesBlur") } }
    @Published var playsChime: Bool { didSet { defaults.set(playsChime, forKey: "messagesChime") } }
    @Published var usesContacts: Bool {
        didSet {
            defaults.set(usesContacts, forKey: "messagesContacts")
            names = [:]
            if usesContacts, CNContactStore.authorizationStatus(for: .contacts) == .notDetermined {
                CNContactStore().requestAccess(for: .contacts) { _, _ in }
            }
        }
    }
    @Published private(set) var access: Access = .unknown
    /// The message being answered. The open notch shows it instead of the tab.
    @Published private(set) var replying: IncomingMessage?
    @Published private(set) var isSending = false
    @Published private(set) var sendProblem: String?

    /// Known only once messages are on: there's no way to ask macOS without trying to read the file.
    var permission: PermissionState {
        switch access {
        case .granted: .granted
        case .denied: .denied
        case .unknown: .notDetermined
        }
    }

    var onMessage: ((IncomingMessage) -> Void)?
    var onSent: ((String) -> Void)?

    private let defaults: UserDefaults
    private let database: MessageDatabase
    private let queue = DispatchQueue(label: "app.notchdeck.messages", qos: .utility)
    private var watch: DispatchSourceFileSystemObject?
    private var pendingCheck: DispatchWorkItem?
    private var lastID: Int64?
    /// The last few, so a pop-up's Reply button still finds its message.
    private var recent: [IncomingMessage] = []
    private var names: [String: String] = [:]
    /// Bumped on each start and stop, so late answers are ignored.
    private var session = 0

    init(defaults: UserDefaults = .standard, database: MessageDatabase = .standard) {
        self.defaults = defaults
        self.database = database
        isEnabled = defaults.bool(forKey: "messagesEnabled")
        blursText = defaults.bool(forKey: "messagesBlur")
        playsChime = defaults.bool(forKey: "messagesChime")
        usesContacts = defaults.bool(forKey: "messagesContacts")
    }

    /// Also called when you come back to Settings, after allowing Full Disk Access.
    func start() {
        guard isEnabled, watch == nil else { return }
        session += 1
        let session = session
        let database = database
        queue.async { [weak self] in
            let last = try? database.lastID()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, session == self.session, self.isEnabled else { return }
                    self.access = last == nil ? .denied : .granted
                    guard let last else { return }
                    self.lastID = last
                    self.watchFile()
                }
            }
        }
    }

    func stop() {
        session += 1
        watch?.cancel()
        watch = nil
        pendingCheck?.cancel()
        lastID = nil
        recent = []
        names = [:]
        cancelReply()
        access = .unknown
    }

    /// New messages are written to the database's log first. macOS says when that file changes, so nothing polls.
    private func watchFile() {
        watch?.cancel()
        watch = nil
        let log = open(database.url.path + "-wal", O_EVTONLY)
        let file = log >= 0 ? log : open(database.url.path, O_EVTONLY)
        guard file >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: file, eventMask: [.write, .extend, .delete, .rename], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            let gone = source?.data.isDisjoint(with: [.delete, .rename]) == false
            MainActor.assumeIsolated {
                if gone { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { MainActor.assumeIsolated { self?.rewatch() } } }
                self?.checkSoon()
            }
        }
        source.setCancelHandler { close(file) }
        source.resume()
        watch = source
    }

    private func rewatch() {
        guard isEnabled, lastID != nil else { return }
        watchFile()
        checkSoon()
    }

    private func checkSoon() {
        guard pendingCheck == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingCheck = nil
                self?.check()
            }
        }
        pendingCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func check() {
        guard let lastID else { return }
        let session = session
        let database = database
        queue.async { [weak self] in
            let found = (try? database.messages(after: lastID)) ?? []
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, session == self.session, !found.isEmpty else { return }
                    self.receive(found, now: Date())
                }
            }
        }
    }

    func receive(_ messages: [IncomingMessage], now: Date) {
        let new = messages.filter { $0.id > lastID ?? 0 }
        lastID = max(lastID ?? 0, new.map(\.id).max() ?? 0)
        recent = Array((recent + new).suffix(10))
        // After sleep, a day's messages can arrive at once. Only what's just been sent is news.
        let news = new.filter { now.timeIntervalSince($0.date) < 120 }
        // You're already looking at them.
        guard !news.isEmpty, NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.apple.MobileSMS" else { return }
        news.suffix(3).forEach { onMessage?($0) }
        if playsChime { NSSound(named: "Pop")?.play() }
    }

    // MARK: Names

    func title(_ message: IncomingMessage) -> String {
        let name = name(message.sender)
        return message.groupName.map { String(localized: "\(name) in \($0)") } ?? name
    }

    private func name(_ sender: String) -> String {
        guard usesContacts, CNContactStore.authorizationStatus(for: .contacts) == .authorized else { return sender }
        if let known = names[sender] { return known }
        let predicate =
            sender.contains("@")
            ? CNContact.predicateForContacts(matchingEmailAddress: sender)
            : CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: sender))
        let keys = [CNContactFormatter.descriptorForRequiredKeys(for: .fullName)]
        let contact = try? CNContactStore().unifiedContacts(matching: predicate, keysToFetch: keys).first
        let name = contact.flatMap { CNContactFormatter.string(from: $0, style: .fullName) } ?? sender
        names[sender] = name
        return name
    }

    // MARK: Replies

    func reply(to id: Int64) {
        guard let message = recent.first(where: { $0.id == id }), message.chat != nil else { return }
        sendProblem = nil
        replying = message
    }

    func cancelReply() {
        replying = nil
        sendProblem = nil
    }

    /// Sends through the Messages app, into the same conversation. Only the Send button and Return call this.
    func send(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let message = replying, let chat = message.chat, !text.isEmpty, !isSending else { return }
        isSending = true
        sendProblem = nil
        let title = title(message)
        let source = Self.script(text: text, chat: chat)
        AppleScript.queue.async { [weak self] in
            // Not cached: the script holds what you wrote.
            let result = AppleScript.run(source, cache: false)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.isSending = false
                    switch result {
                    case .success:
                        if self.replying == message { self.replying = nil }
                        self.onSent?(title)
                    case .failure(let error):
                        self.sendProblem =
                            error.isNotAuthorized
                            ? String(localized: "Allow NotchDeck to control Messages in System Settings › Privacy & Security › Automation.")
                            : String(localized: "Messages didn't take it. Your text is still here.")
                    }
                }
            }
        }
    }

    nonisolated static func script(text: String, chat: String) -> String {
        "tell application id \"com.apple.MobileSMS\" to send \(literal(text)) to chat id \(literal(chat))"
    }

    /// Text as an AppleScript string. Quotes and backslashes are escaped, so nothing in it can end the string and run.
    nonisolated static func literal(_ text: String) -> String {
        "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    #if DEBUG
        func debugShowReply(_ message: IncomingMessage?) { replying = message }
    #endif
}
