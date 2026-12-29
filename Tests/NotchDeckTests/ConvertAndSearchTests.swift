import AppKit
import ImageIO
import Testing

@testable import NotchDeck

@Suite("Image conversion")
struct ImageConverterTests {
    /// A half-transparent picture on disk, in its own folder.
    private func withImage(_ name: String = "photo.png", _ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("notchdeck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let context = try #require(
            CGContext(
                data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        let url = folder.appendingPathComponent(name)
        let image = try #require(context.makeImage())
        let png = try #require(ClipImage.pngData(from: image))
        try png.write(to: url)
        try body(url)
    }

    @Test(arguments: [ImageConverter.Format.jpeg, .heic, .tiff])
    func convertsKeepingTheSize(format: ImageConverter.Format) throws {
        try withImage { url in
            guard ImageConverter.formats(for: url).contains(format) else { return }
            let converted = try ImageConverter.convert(url, to: format)
            #expect(converted.lastPathComponent == "photo.\(format.fileExtension)")
            let source = try #require(CGImageSourceCreateWithURL(converted as CFURL, nil))
            #expect(CGImageSourceGetType(source) as String? == format.type.identifier)
            let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            #expect(image.width == 40 && image.height == 20)
        }
    }

    @Test func clearAreasBecomeWhiteInJPEG() throws {
        try withImage { url in
            let converted = try ImageConverter.convert(url, to: .jpeg)
            let color = try #require(NSBitmapImageRep(data: Data(contentsOf: converted))?.colorAt(x: 35, y: 10)?.usingColorSpace(.sRGB))
            #expect(color.redComponent > 0.95 && color.greenComponent > 0.95 && color.blueComponent > 0.95)
        }
    }

    @Test func nothingIsOverwritten() throws {
        try withImage { url in
            let taken = url.deletingPathExtension().appendingPathExtension("jpg")
            try Data("keep me".utf8).write(to: taken)
            let converted = try ImageConverter.convert(url, to: .jpeg)
            #expect(converted.lastPathComponent == "photo 2.jpg")
            #expect(try Data(contentsOf: taken) == Data("keep me".utf8))
        }
    }

    @Test func onlyImagesCanBeConverted() {
        #expect(!ImageConverter.formats(for: URL(fileURLWithPath: "/a/photo.png")).contains(.png))
        #expect(ImageConverter.formats(for: URL(fileURLWithPath: "/a/photo.jpg")).contains(.png))
        #expect(!ImageConverter.formats(for: URL(fileURLWithPath: "/a/photo.jpeg")).contains(.jpeg))
        for name in ["notes.txt", "clip.mp4", "folder", "logo.svg"] {
            #expect(ImageConverter.formats(for: URL(fileURLWithPath: "/a/\(name)")).isEmpty, "\(name)")
        }
    }

    @Test func aDamagedImageIsAnErrorNotAFile() throws {
        try withImage { url in
            try Data("not an image".utf8).write(to: url)
            #expect(throws: ImageConverter.Failure.self) { try ImageConverter.convert(url, to: .jpeg) }
            #expect(!FileManager.default.fileExists(atPath: url.deletingPathExtension().appendingPathExtension("jpg").path))
        }
    }
}

@Suite("Clipboard search")
struct ClipboardSearchTests {
    private let item = ClipItem(text: "Order 48213-A\nships Friday to the Café", date: Date())

    @Test func searchesEveryLineIgnoringCaseAndAccents() {
        #expect(item.matches("friday"))
        #expect(item.matches("cafe order"))
        #expect(!item.matches("friday invoice"))
        #expect(item.matches("  "), "an empty search shows everything")
    }
}
