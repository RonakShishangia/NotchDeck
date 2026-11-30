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
}

@Suite("AirDrop")
struct AirDropTests {
    @Test func summaryNamesASingleFile() {
        #expect(AirDropService.summary(for: [URL(fileURLWithPath: "/tmp/Report.pdf")]) == "Report.pdf")
    }

    @Test func summaryCountsSeveralFiles() {
        let urls = (1...3).map { URL(fileURLWithPath: "/tmp/\($0).png") }
        #expect(AirDropService.summary(for: urls) == "3 files")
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
