import CryptoKit
import Foundation

/// Saves pinned clips on this Mac, and only those: the history itself never touches the disk.
///
/// The folder holds `pins.json` (the text and the order) and one PNG per pinned image, named by a hash of its
/// bytes so an image is written once however often the list changes. Writes are atomic, so a crash never leaves
/// half a file, and a damaged file just means no pins.
struct PinFile {
    let folder: URL

    /// `~/Library/Application Support/NotchDeck/Pins`
    static var defaultFolder: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("NotchDeck/Pins", isDirectory: true)
    }

    private struct Entry: Codable {
        var text: String?
        var image: String?
        var pinnedAt: Date
    }

    private var listURL: URL { folder.appendingPathComponent("pins.json") }

    func save(_ pins: [ClipItem]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var entries: [Entry] = []
        var images: Set<String> = []
        for pin in pins {
            switch pin.content {
            case .text(let text):
                entries.append(Entry(text: text, pinnedAt: pin.date))
            case .image(let image):
                let name = Self.fileName(for: image.png)
                let url = folder.appendingPathComponent(name)
                if !FileManager.default.fileExists(atPath: url.path) { try image.png.write(to: url, options: .atomic) }
                images.insert(name)
                entries.append(Entry(image: name, pinnedAt: pin.date))
            }
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(entries).write(to: listURL, options: .atomic)

        // Images that are no longer pinned.
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where file.hasSuffix(".png") && !images.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }

    /// The saved pins in order, or none if there's no file or it can't be read. Images that fail to load are skipped.
    func load() -> [ClipItem] {
        guard let data = try? Data(contentsOf: listURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let entries = try? decoder.decode([Entry].self, from: data) else {
            Log.app.error("Saved pins couldn't be read; starting without them")
            return []
        }
        return entries.compactMap { entry in
            if let text = entry.text, !text.isEmpty { return ClipItem(content: .text(text), date: entry.pinnedAt) }
            guard let name = entry.image, Self.isSafeName(name),
                let png = try? Data(contentsOf: folder.appendingPathComponent(name)),
                let image = ClipImage(data: png)
            else { return nil }
            return ClipItem(content: .image(image), date: entry.pinnedAt)
        }
    }

    /// Removes everything saved, for when "Remember pinned clips" is turned off.
    func delete() {
        try? FileManager.default.removeItem(at: folder)
    }

    static func fileName(for png: Data) -> String {
        SHA256.hash(data: png).prefix(16).map { String(format: "%02x", $0) }.joined() + ".png"
    }

    /// Only names this file wrote itself: hex and ".png", never a path.
    private static func isSafeName(_ name: String) -> Bool {
        name.hasSuffix(".png") && name.dropLast(4).allSatisfy(\.isHexDigit) && !name.contains("/")
    }
}
