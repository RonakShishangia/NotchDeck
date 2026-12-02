import AppKit
import Foundation
import Testing

@testable import NotchDeck

@Suite("Clipboard pins")
@MainActor
struct ClipboardPinsTests {
    private func makeStore(folder: URL? = nil) -> (ClipboardStore, NSPasteboard) {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("app.notchdeck.tests.\(UUID().uuidString)"))
        pasteboard.clearContents()
        return (ClipboardStore(pasteboard: pasteboard, pinFolder: folder), pasteboard)
    }

    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("NotchDeckPins-\(UUID().uuidString)", isDirectory: true)
    }

    private func png(width: Int) -> Data {
        let context = CGContext(
            data: nil, width: width, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.4, green: 0.6, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: 10))
        return ClipImage.pngData(from: context.makeImage()!)!
    }

    @Test func pinningPutsTheNewestPinFirstWithoutDuplicates() {
        let (store, pasteboard) = makeStore()
        defer { pasteboard.releaseGlobally() }
        store.add(.text("address"), at: Date())
        store.add(.text("command"), at: Date() + 1)
        store.pin(store.items[1])
        store.pin(store.items[0])
        store.pin(store.items[0])
        #expect(store.pins.map(\.preview) == ["command", "address"])
        #expect(store.isPinned(store.items[0]))
    }

    @Test func pinsStopAtTwenty() {
        let (store, pasteboard) = makeStore()
        defer { pasteboard.releaseGlobally() }
        for index in 0..<25 {
            store.add(.text("clip \(index)"), at: Date() + Double(index))
            store.pin(store.items[0])
        }
        #expect(store.pins.count == ClipboardStore.pinLimit)
        #expect(store.isPinnedFull)
        store.add(.text("one more"), at: Date() + 100)
        #expect(!store.canPin(store.items[0]))
    }

    @Test func clearLeavesPinsAndUnpinRemovesThem() {
        let (store, pasteboard) = makeStore()
        defer { pasteboard.releaseGlobally() }
        store.add(.text("keep me"), at: Date())
        let item = store.items[0]
        store.pin(item)
        store.clear()
        #expect(store.items.isEmpty)
        #expect(store.wasCleared)
        #expect(store.pins.count == 1)

        store.unpin(item)
        #expect(store.pins.isEmpty)
        store.add(.text("new"), at: Date())
        #expect(!store.wasCleared)
    }

    @Test func copyingAPinDoesNotAddItToTheHistory() {
        let (store, pasteboard) = makeStore()
        defer { pasteboard.releaseGlobally() }
        store.add(.text("snippet"), at: Date())
        store.pin(store.items[0])
        store.clear()
        store.copyPin(store.pins[0])
        #expect(pasteboard.string(forType: .string) == "snippet")
        #expect(store.items.isEmpty)
    }

    @Test func pinsAreSavedAndLoadedAgain() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let image = try #require(ClipImage(data: png(width: 40)))
        let pins = [ClipItem(content: .text("14 Harbour Road"), date: Date()), ClipItem(content: .image(image), date: Date())]

        let file = PinFile(folder: folder)
        try file.save(pins)
        let loaded = file.load()
        #expect(loaded.map(\.content) == pins.map(\.content))

        // Unpinned images are deleted from the folder.
        try file.save([pins[0]])
        let pngs = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".png") }
        #expect(pngs.isEmpty)
    }

    @Test func aDamagedFileMeansNoPins() throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.appendingPathComponent("pins.json"))
        #expect(PinFile(folder: folder).load().isEmpty)
    }

    @Test func theStoreSavesPinsAndTurningRememberOffDeletesThem() {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let (store, pasteboard) = makeStore(folder: folder)
        defer { pasteboard.releaseGlobally() }
        store.remembersPins = true
        store.add(.text("saved"), at: Date())
        store.pin(store.items[0])
        store.waitForPinWrites()
        #expect(PinFile(folder: folder).load().map(\.preview) == ["saved"])

        store.remembersPins = false
        store.waitForPinWrites()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        #expect(store.pins.count == 1)
        store.remembersPins = true
    }

    @Test func savedPinsComeBackInANewStore() async throws {
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try PinFile(folder: folder).save([ClipItem(content: .text("from last time"), date: Date())])
        let (store, pasteboard) = makeStore(folder: folder)
        defer { pasteboard.releaseGlobally() }
        for _ in 0..<50 where store.pins.isEmpty { try await Task.sleep(nanoseconds: 20_000_000) }
        #expect(store.pins.map(\.preview) == ["from last time"])
    }
}
