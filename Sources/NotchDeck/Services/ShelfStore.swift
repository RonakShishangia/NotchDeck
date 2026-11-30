import AppKit

/// Files parked in the notch. Stores references (paths), never copies.
@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [URL] = []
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
