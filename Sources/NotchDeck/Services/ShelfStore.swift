import AppKit

/// Files parked in the notch. Stores references (paths), never copies.
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [URL] = []
    /// Images being converted, so their tiles can show it.
    @Published private(set) var converting: Set<URL> = []
    var onConversionFailed: ((URL, Error) -> Void)?
    /// Adds "Paste link" to the Shelf, which downloads the link you copied. Off until you turn it on.
    @Published var downloadsLinks: Bool = UserDefaults.standard.bool(forKey: "shelfDownloadsLinks") {
        didSet {
            UserDefaults.standard.set(downloadsLinks, forKey: "shelfDownloadsLinks")
            if !downloadsLinks { cancelDownload() }
        }
    }
    @Published private(set) var isDownloading = false
    var onDownloadFailed: ((Error) -> Void)?
    /// The progress of a link download, and a call when it's over either way.
    var onDownloadStarted: ((Progress, String) -> Void)?
    var onDownloadEnded: (() -> Void)?
    private var download: Task<Void, Never>?
    private let key = "shelfItems"

    init() {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        items =
            paths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    func add(_ urls: [URL]) {
        for url in urls where url.isFileURL {
            let standardized = url.standardizedFileURL
            if !items.contains(standardized) { items.append(standardized) }
        }
        save()
    }

    func remove(_ url: URL) {
        items.removeAll { $0 == url }
        save()
    }

    func clear() {
        items.removeAll()
        save()
    }

    /// Converts an image next to the original, and puts the new file on the Shelf after it.
    func convert(_ url: URL, to format: ImageConverter.Format) {
        guard converting.insert(url).inserted else { return }
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try ImageConverter.convert(url, to: format) }
            }.value
            converting.remove(url)
            switch result {
            case .success(let file): insert(file, after: url)
            case .failure(let error): onConversionFailed?(url, error)
            }
        }
    }

    /// Downloads the link on the clipboard. Only ever called from a click, which is also when the clipboard is read.
    func downloadCopiedLink() {
        guard downloadsLinks, !isDownloading else { return }
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        guard let link = LinkDownload.link(in: text) else {
            onDownloadFailed?(LinkDownload.Failure.notALink)
            return
        }
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { return }
        isDownloading = true
        let started: @Sendable (Progress) -> Void = { [weak self] progress in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.onDownloadStarted?(progress, link.lastPathComponent) } }
        }
        download = Task {
            do {
                let file = try await LinkDownload.fetch(link, into: folder, onStart: started)
                add([file])
            } catch {
                if !Task.isCancelled { onDownloadFailed?(error) }
            }
            isDownloading = false
            download = nil
            onDownloadEnded?()
        }
    }

    func cancelDownload() {
        download?.cancel()
    }

    func insert(_ url: URL, after original: URL) {
        let file = url.standardizedFileURL
        guard !items.contains(file) else { return }
        let index = items.firstIndex(of: original).map { $0 + 1 } ?? items.endIndex
        items.insert(file, at: index)
        save()
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func save() {
        UserDefaults.standard.set(items.map(\.path), forKey: key)
    }

    #if DEBUG
        /// Sample files for `--snapshot` renders (not persisted).
        func debugShowSample(_ urls: [URL]) {
            items = urls
        }
    #endif
}
