import AppKit
import Foundation
import Testing

@testable import NotchDeck

@Suite("Clipboard")
struct ClipboardTests {
    /// A private pasteboard, so tests never touch what the user has copied.
    private func withPasteboard(_ body: (NSPasteboard) -> Void) {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("app.notchdeck.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        body(pasteboard)
    }

    @Test func detectsEachKindOfCopiedContent() {
        withPasteboard { pasteboard in
            #expect(ClipboardKind.detect(in: pasteboard) == .empty)

            pasteboard.clearContents()
            pasteboard.setString("hello", forType: .string)
            #expect(ClipboardKind.detect(in: pasteboard) == .text)

            pasteboard.clearContents()
            pasteboard.writeObjects([URL(string: "https://example.com/page")! as NSURL])
            #expect(ClipboardKind.detect(in: pasteboard) == .link)

            pasteboard.clearContents()
            pasteboard.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL])
            #expect(ClipboardKind.detect(in: pasteboard) == .files)
        }
    }

    @Test func previewShowsTheFirstLine() {
        let item = ClipItem(text: "  first line  \nsecond line", date: Date())
        #expect(item.preview == "first line")
    }

    // MARK: What a copy records

    @Test func aCopyWithTextRecordsTheTextNotItsPicture() {
        withPasteboard { pasteboard in
            let item = NSPasteboardItem()
            item.setString("Total 42", forType: .string)
            item.setData(imageData(width: 40, height: 20, tiff: true), forType: .tiff)
            pasteboard.writeObjects([item])
            #expect(ClipboardStore.copied(in: pasteboard) == .text("Total 42"))
        }
    }

    @Test func aScreenshotOnTheClipboardIsRecordedAsAnImage() {
        withPasteboard { pasteboard in
            let png = imageData(width: 40, height: 20)
            pasteboard.setData(png, forType: .png)
            #expect(ClipboardStore.copied(in: pasteboard) == .image(png))
        }
    }

    @Test func aTIFFOnlyImageIsRecorded() {
        withPasteboard { pasteboard in
            let tiff = imageData(width: 40, height: 20, tiff: true)
            pasteboard.setData(tiff, forType: .tiff)
            #expect(ClipboardStore.copied(in: pasteboard) == .image(tiff))
        }
    }

    @Test func fileIconsConcealedItemsAndBlankTextAreSkipped() {
        withPasteboard { pasteboard in
            let file = NSPasteboardItem()
            file.setString(URL(fileURLWithPath: "/etc/hosts").absoluteString, forType: .fileURL)
            file.setData(imageData(width: 32, height: 32, tiff: true), forType: .tiff)
            pasteboard.writeObjects([file])
            #expect(ClipboardStore.copied(in: pasteboard) == nil)

            pasteboard.clearContents()
            let secret = NSPasteboardItem()
            secret.setString("hunter2", forType: .string)
            secret.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
            pasteboard.writeObjects([secret])
            #expect(ClipboardStore.copied(in: pasteboard) == nil)

            pasteboard.clearContents()
            pasteboard.setString("  \n ", forType: .string)
            #expect(ClipboardStore.copied(in: pasteboard) == nil)
        }
    }

    // MARK: Images

    @Test func aPNGIsKeptAsItIs() throws {
        let png = imageData(width: 600, height: 400)
        let image = try #require(ClipImage(data: png))
        #expect(image.png == png)
        #expect(image.pixelSize == CGSize(width: 600, height: 400))
        #expect(max(image.thumbnail.width, image.thumbnail.height) <= ClipImage.thumbnailSide)
        #expect(ClipItem(content: .image(image), date: Date()).preview == "600 × 400 image")
    }

    @Test func aTIFFIsReencodedAsPNG() throws {
        let image = try #require(ClipImage(data: imageData(width: 300, height: 200, tiff: true)))
        #expect(image.png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        #expect(image.pixelSize == CGSize(width: 300, height: 200))
    }

    @Test func dataThatIsNotAnImageIsRejected() {
        #expect(ClipImage(data: Data("not an image".utf8)) == nil)
    }

    // MARK: History

    @MainActor @Test func historyIsNewestFirstWithoutDuplicates() {
        let (store, pasteboard) = makeStore()
        defer { pasteboard.releaseGlobally() }
        let start = Date()
        store.add(.text("a"), at: start)
        store.add(.text("b"), at: start + 1)
        store.add(.text("a"), at: start + 2)
        store.add(.text("late"), at: start + 0.5)  // an image that took a while to decode
        #expect(store.items.map(\.preview) == ["a", "b", "late"])
    }

    @MainActor @Test func historyKeepsTheNewestTenImagesAndThirtyItems() throws {
        let (store, pasteboard) = makeStore()
        defer { pasteboard.releaseGlobally() }
        let start = Date()
        for index in 0..<12 {
            let image = try #require(ClipImage(data: imageData(width: 10 + index, height: 10)))
            store.add(.image(image), at: start + Double(index))
        }
        store.add(.text("note"), at: start + 20)
        #expect(store.items.filter(\.isImage).count == ClipboardStore.imageLimit)
        #expect(store.items[1].preview == "21 × 10 image")
        #expect(store.items.last?.preview == "12 × 10 image")

        for index in 0..<40 { store.add(.text("text \(index)"), at: start + 30 + Double(index)) }
        #expect(store.items.count == ClipboardStore.limit)
    }

    @MainActor @Test func addingAnImageDecodesItAndCopyingPutsThePNGBack() async throws {
        let (store, pasteboard) = makeStore()
        defer { pasteboard.releaseGlobally() }
        let png = imageData(width: 120, height: 80)
        await store.addImage(png, at: Date()).value
        let item = try #require(store.items.first)
        #expect(item.preview == "120 × 80 image")

        store.add(.text("newer"), at: Date() + 1)
        store.copy(item)
        #expect(pasteboard.data(forType: .png) == png)
        #expect(store.items.first?.isImage == true)
        #expect(store.items.count == 2)
    }

    @MainActor @Test func clearingDropsAnImageStillBeingDecoded() async {
        let (store, pasteboard) = makeStore()
        defer { pasteboard.releaseGlobally() }
        let adding = store.addImage(imageData(width: 2000, height: 1500), at: Date())
        store.clear()
        await adding.value
        #expect(store.items.isEmpty)
    }

    @MainActor private func makeStore() -> (ClipboardStore, NSPasteboard) {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("app.notchdeck.tests.\(UUID().uuidString)"))
        pasteboard.clearContents()
        return (ClipboardStore(pasteboard: pasteboard, pinFolder: nil), pasteboard)
    }

}

/// A solid image as PNG, or as TIFF like Preview and some browsers copy.
private func imageData(width: Int, height: Int, tiff: Bool = false) -> Data {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(CGColor(red: 0.95, green: 0.6, blue: 0.38, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = context.makeImage()!
    return tiff ? NSBitmapImageRep(cgImage: image).tiffRepresentation! : ClipImage.pngData(from: image)!
}

private let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47]

@Suite("AirDrop")
struct AirDropTests {
    @Test func summaryNamesASingleFile() {
        #expect(AirDropService.summary(for: [URL(fileURLWithPath: "/tmp/Report.pdf")]) == "Report.pdf")
    }

    @Test func summaryCountsSeveralFiles() {
        let urls = (1...3).map { URL(fileURLWithPath: "/tmp/\($0).png") }
        #expect(AirDropService.summary(for: urls) == "3 files")
    }

    @Test func aCopiedImageIsOfferedAsAnImage() {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("app.notchdeck.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }

        pasteboard.clearContents()
        let png = imageData(width: 40, height: 20)
        pasteboard.setData(png, forType: .png)
        #expect(ClipboardKind.detect(in: pasteboard) == .image)
        #expect(ClipboardKind.imageData(in: pasteboard) == png)

        pasteboard.clearContents()
        pasteboard.setData(imageData(width: 40, height: 20, tiff: true), forType: .tiff)
        #expect(ClipboardKind.detect(in: pasteboard) == .image)

        // Text wins: cells copied from a spreadsheet carry a picture of themselves.
        pasteboard.clearContents()
        let cells = NSPasteboardItem()
        cells.setString("Total 42", forType: .string)
        cells.setData(imageData(width: 40, height: 20, tiff: true), forType: .tiff)
        pasteboard.writeObjects([cells])
        #expect(ClipboardKind.detect(in: pasteboard) == .text)

        // Files win: a file copied in Finder also carries its icon.
        pasteboard.clearContents()
        let file = NSPasteboardItem()
        file.setString(URL(fileURLWithPath: "/etc/hosts").absoluteString, forType: .fileURL)
        file.setData(imageData(width: 32, height: 32, tiff: true), forType: .tiff)
        pasteboard.writeObjects([file])
        #expect(ClipboardKind.detect(in: pasteboard) == .files)
    }

    @Test func aCopiedImageIsWrittenAsAPNGFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("NotchDeckTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let png = imageData(width: 60, height: 40)
        let fromPNG = try AirDropService.writeImage(png, in: folder, date: Date(timeIntervalSince1970: 0))
        #expect(fromPNG.lastPathComponent.hasPrefix("Copied image "))
        #expect(fromPNG.pathExtension == "png")
        #expect(try Data(contentsOf: fromPNG) == png)

        let fromTIFF = try AirDropService.writeImage(
            imageData(width: 60, height: 40, tiff: true), in: folder, date: Date(timeIntervalSince1970: 60))
        #expect(try Data(contentsOf: fromTIFF).starts(with: pngSignature))
        #expect(fromTIFF != fromPNG)

        #expect(throws: (any Error).self) { try AirDropService.writeImage(Data("not an image".utf8), in: folder, date: Date()) }
    }
}

@Suite("Battery")
struct BatteryTests {
    @Test func percentRounds() {
        #expect(BatteryInfo(level: 0.826, isCharging: false, isPluggedIn: false).percent == 83)
    }

    @Test func symbolsFollowTheLevel() {
        #expect(BatteryInfo(level: 0.95, isCharging: false, isPluggedIn: false).symbol == "battery.100percent")
        #expect(BatteryInfo(level: 0.5, isCharging: false, isPluggedIn: false).symbol == "battery.50percent")
        #expect(BatteryInfo(level: 0.05, isCharging: false, isPluggedIn: false).symbol == "battery.0percent")
        #expect(BatteryInfo(level: 0.4, isCharging: true, isPluggedIn: true).symbol == "battery.100percent.bolt")
    }
}

@Suite("Pointer light")
@MainActor
struct PointerTrackerTests {
    @Test func ignoresSubPointJitter() {
        let tracker = PointerTracker()
        tracker.update(CGPoint(x: 100, y: 100))
        tracker.update(CGPoint(x: 100.4, y: 100.4))
        #expect(tracker.location == CGPoint(x: 100, y: 100))
        tracker.update(CGPoint(x: 120, y: 100))
        #expect(tracker.location == CGPoint(x: 120, y: 100))
        tracker.update(nil)
        #expect(tracker.location == nil)
    }
}

@Suite("Notch outline")
struct NotchShapeTests {
    @Test func outlineFillsItsFrame() {
        let rect = CGRect(x: 0, y: 0, width: 680, height: 254)
        let bounds = NotchShape(topRadius: 14, bottomRadius: 30).path(in: rect).boundingRect
        #expect(abs(bounds.width - rect.width) < 0.5)
        #expect(abs(bounds.height - rect.height) < 0.5)
    }

    @Test func radiiAreClampedForTinyFrames() {
        let rect = CGRect(x: 0, y: 0, width: 20, height: 10)
        let path = NotchShape(topRadius: 14, bottomRadius: 30).path(in: rect)
        #expect(!path.isEmpty)
        #expect(path.boundingRect.width <= 20.5)
    }
}
