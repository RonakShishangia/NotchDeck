import AppKit

/// Follows downloads into your Downloads folder, and NotchDeck's own from Paste link. Off until you turn it on.
///
/// Browsers tell macOS how far along a download is, which is how Finder draws its progress bars. NotchDeck asks macOS
/// for the same thing. It doesn't read the files, and it never learns where they come from.
@MainActor
final class DownloadMonitor: ObservableObject {
    struct Item: Equatable, Identifiable {
        let id: UUID
        var name: String
        /// Nil when the size isn't known.
        var fraction: Double?
    }

    @Published var isEnabled: Bool = UserDefaults.standard.bool(forKey: "tracksDownloads") {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "tracksDownloads")
            isEnabled ? start() : stop()
        }
    }
    @Published private(set) var items: [Item] = []

    /// A finished file: its name, and where it is if that's known.
    var onFinish: ((String, URL?) -> Void)?

    private let folder: URL?
    private var subscriber: Any?
    private var followed: [UUID: (progress: Progress, watch: NSKeyValueObservation)] = [:]

    init(folder: URL? = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first) {
        self.folder = folder
    }

    /// One number for the closed notch: how far along everything is together, or nil if any size is unknown.
    static func overall(_ items: [Item]) -> Double? {
        let fractions = items.compactMap(\.fraction)
        guard !items.isEmpty, fractions.count == items.count else { return nil }
        return fractions.reduce(0, +) / Double(fractions.count)
    }

    /// The name people know: browsers add an ending of their own until the file is complete.
    static func displayName(_ url: URL) -> String {
        let endings: Set = ["download", "crdownload", "part", "opdownload"]
        let name = url.lastPathComponent
        guard endings.contains(url.pathExtension.lowercased()) else { return name }
        let trimmed = (name as NSString).deletingPathExtension
        return trimmed.isEmpty ? name : trimmed
    }

    func start() {
        guard isEnabled, subscriber == nil, let folder else { return }
        // macOS may call this on any thread.
        subscriber = Progress.addSubscriber(forFileURL: folder) { [weak self] progress in
            let id = UUID()
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.follow(progress, id: id) } }
            return { DispatchQueue.main.async { MainActor.assumeIsolated { self?.finish(id) } } }
        }
    }

    func stop() {
        if let subscriber { Progress.removeSubscriber(subscriber) }
        subscriber = nil
        followed.values.forEach { $0.watch.invalidate() }
        followed = [:]
        items = []
    }

    /// Follows a download of NotchDeck's own.
    func follow(_ progress: Progress, name: String) -> UUID? {
        guard isEnabled else { return nil }
        let id = UUID()
        add(progress, id: id, name: name)
        return id
    }

    /// Removes a download of NotchDeck's own, whether or not it worked.
    func end(_ id: UUID) {
        followed.removeValue(forKey: id)?.watch.invalidate()
        items.removeAll { $0.id == id }
    }

    private func follow(_ progress: Progress, id: UUID) {
        // Straight from userInfo: on a progress from another app, `fileURL` and `fileOperationKind` stay nil until
        // userInfo has been read. Copies and unzips report progress too, but only downloads count, or a file with a
        // browser's own ending.
        guard subscriber != nil, let url = progress.userInfo[.fileURLKey] as? URL else { return }
        let kind = progress.userInfo[.fileOperationKindKey] as? String
        guard kind == Progress.FileOperationKind.downloading.rawValue || Self.displayName(url) != url.lastPathComponent else { return }
        add(progress, id: id, name: Self.displayName(url))
    }

    private func add(_ progress: Progress, id: UUID, name: String) {
        items.append(Item(id: id, name: name, fraction: progress.isIndeterminate ? nil : progress.fractionCompleted))
        let watch = progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let fraction = progress.isIndeterminate ? nil : progress.fractionCompleted
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.update(id, fraction) } }
        }
        followed[id] = (progress, watch)
    }

    private func update(_ id: UUID, _ fraction: Double?) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        // Whole percents are all that show, so don't redraw for less.
        let old = items[index].fraction.map { Int($0 * 100) }
        guard old != fraction.map({ Int($0 * 100) }) else { return }
        items[index].fraction = fraction
    }

    #if DEBUG
        func debugShowSample(_ samples: [Item]) { items = samples }
    #endif

    private func finish(_ id: UUID) {
        guard let item = items.first(where: { $0.id == id }), let progress = followed[id]?.progress else { return }
        end(id)
        // A cancelled download stops reporting too, but it isn't finished.
        guard !progress.isCancelled, progress.isFinished || progress.fractionCompleted >= 0.999 else { return }
        let file = folder?.appendingPathComponent(item.name)
        onFinish?(item.name, file.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil })
    }
}
