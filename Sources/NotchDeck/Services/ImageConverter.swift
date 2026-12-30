import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Converts an image file to another format with ImageIO, on this Mac. Always writes a new file next to the
/// original and never overwrites anything.
enum ImageConverter {
    enum Format: String, CaseIterable, Identifiable {
        case png, jpeg, heic, tiff

        var id: String { rawValue }

        var title: String {
            switch self {
            case .png: "PNG"
            case .jpeg: "JPEG"
            case .heic: "HEIC"
            case .tiff: "TIFF"
            }
        }

        var type: UTType {
            switch self {
            case .png: .png
            case .jpeg: .jpeg
            case .heic: .heic
            case .tiff: .tiff
            }
        }

        var fileExtension: String { self == .jpeg ? "jpg" : rawValue }
    }

    enum Failure: LocalizedError {
        case unreadable, unsupported(Format), notWritten

        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "The image couldn't be read")
            case .unsupported(let format): String(localized: "This Mac can't write \(format.title) files")
            case .notWritten: String(localized: "The new file couldn't be saved")
            }
        }
    }

    private static let readable = Set(CGImageSourceCopyTypeIdentifiers() as? [String] ?? [])
    private static let writable = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])

    /// The formats a file can be converted to: none if it isn't an image, and never the one it already is.
    static func formats(for url: URL) -> [Format] {
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image), readable.contains(type.identifier)
        else { return [] }
        return Format.allCases.filter { $0.type != type && writable.contains($0.type.identifier) }
    }

    /// Converts and returns the new file. Slow for large images, so call it off the main thread.
    static func convert(_ url: URL, to format: Format) throws -> URL {
        guard writable.contains(format.type.identifier) else { throw Failure.unsupported(format) }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw Failure.unreadable
        }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil) else {
            throw Failure.unsupported(format)
        }
        // Copying from the source keeps the orientation, colour profile and metadata. JPEG has no transparency, so
        // clear areas become white rather than black.
        var options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.9]
        if format == .jpeg { options[kCGImageDestinationBackgroundColor] = CGColor(red: 1, green: 1, blue: 1, alpha: 1) }
        CGImageDestinationAddImageFromSource(destination, source, 0, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.unreadable }

        return try write(data as Data, besides: url, fileExtension: format.fileExtension)
    }

    /// "photo.png", or "photo 2.png" if that exists. `.withoutOverwriting` makes the check and the write one step.
    private static func write(_ data: Data, besides url: URL, fileExtension: String) throws -> URL {
        let base = url.deletingPathExtension()
        for number in 1...999 {
            let name = number == 1 ? base.lastPathComponent : "\(base.lastPathComponent) \(number)"
            let target = base.deletingLastPathComponent().appendingPathComponent(name).appendingPathExtension(fileExtension)
            do {
                try data.write(to: target, options: .withoutOverwriting)
                return target
            } catch CocoaError.fileWriteFileExists {
                continue
            } catch {
                Log.app.error("A converted image couldn't be saved: \(error.localizedDescription, privacy: .private)")
                throw Failure.notWritten
            }
        }
        throw Failure.notWritten
    }
}
