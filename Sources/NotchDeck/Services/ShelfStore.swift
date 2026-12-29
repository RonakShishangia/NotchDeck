import AppKit

/// Files parked in the notch. Stores references (paths), never copies.
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [URL] = []
    /// Images being converted, so their tiles can show it.
    @Published private(set) var converting: Set<URL> = []
    var onConversionFailed: ((URL, Error) -> Void)?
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
