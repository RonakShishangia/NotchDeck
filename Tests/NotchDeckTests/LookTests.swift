import AppKit
import Testing

@testable import NotchDeck

@Suite("Look and feel")
@MainActor
struct LookTests {
    private func contrastWithBlack(_ color: RGB) -> Double { (color.luminance + 0.05) / 0.05 }

    @Test func hexRoundTrips() {
        #expect(RGB(hex: "#FF9F43")?.hex == "#FF9F43")
        #expect(RGB(hex: "00ff80")?.hex == "#00FF80")
        for text in ["", "#FFF", "#GG0000", "#FF9F4300"] { #expect(RGB(hex: text) == nil, "\(text)") }
    }

    @Test func everyAccentCanBeReadOnBlack() {
        for style in AccentStyle.allCases {
            for custom in ["#000000", "#0000FF", "#400000", "#FFFFFF"] {
                let color = style.resolve(custom: RGB(hex: custom)!, mac: RGB(0, 0, 0.6))
                #expect(contrastWithBlack(color) >= 7, "\(style) \(custom)")
            }
        }
        let bright = RGB(0.4, 0.9, 0.7)
        #expect(bright.readableOnBlack == bright, "a colour that's already readable isn't changed")
    }

    @Test func everythingStartsAsItWas() {
        let name = "app.notchdeck.look-tests"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let before = Theme.accent
        defer { Theme.accent = before }
        let look = LookStore(defaults: defaults)
        #expect(look.accent.hex == "#FF9F43")
        #expect(!look.glows && !look.partyMode && look.atmosphere == .none)
        #expect(look.glow(for: .media, isExpanded: false, isStandby: false) == nil)
    }

    @Test func artworkColours() throws {
        let image = NSImage(size: NSSize(width: 40, height: 40), flipped: false) { rect in
            NSColor(srgbRed: 0.6, green: 0.2, blue: 0.2, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let color = try #require(RGB.average(of: image))
        #expect(abs(color.red - 0.6) < 0.03 && abs(color.green - 0.2) < 0.03)
        let vivid = color.vivid.hue
        #expect(vivid.brightness >= 0.89 && (vivid.hue < 0.03 || vivid.hue > 0.97), "still red, but bright")
        #expect(RGB(0.3, 0.3, 0.3).vivid.hue.saturation < 0.1, "grey art doesn't get a made-up colour")
    }

    @Test func standbyWaitsAndKeepsClear() {
        #expect(!StandbyMonitor.shouldShow(idle: 119, minutes: 2, isBusy: false))
        #expect(StandbyMonitor.shouldShow(idle: 120, minutes: 2, isBusy: false))
        #expect(!StandbyMonitor.shouldShow(idle: 900, minutes: 2, isBusy: true))
        #expect(!StandbyMonitor.shouldShow(idle: 5, minutes: 0, isBusy: false), "a damaged setting never means always")
    }

    @Test func levelsShowOnlyRealChanges() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var brightness = LevelWatch(threshold: 0.04)
        let readings: [(Double, Double)] = [(0, 0.5), (1, 0.51), (2, 0.52), (3, 0.5825), (3.5, 0.6), (4, 0.6), (9, 0.61)]
        let shown = readings.map { brightness.update($0.1, at: start + $0.0) }
        #expect(shown == [false, false, false, true, true, false, false])
        var volume = LevelWatch(threshold: 0)
        let first = volume.update(0.5, at: start)
        let same = volume.update(0.5, at: start)
        let step = volume.update(0.52, at: start)
        #expect([first, same, step] == [false, false, true])
    }

    @Test func levelPopUpsReplaceEachOther() {
        var queue = PeekQueue()
        queue.add(LevelMonitor.volumePeek(level: 0.4, muted: false), isOpen: false)
        queue.add(LevelMonitor.brightnessPeek(level: 0.9), isOpen: false)
        #expect(queue.current?.title == "Brightness" && queue.waiting.isEmpty)
        #expect(LevelMonitor.volumePeek(level: 0.4, muted: true).level == 0)
    }

    @Test func keySoundsAreValid() {
        #expect(NSSound(data: KeySounds.wav(KeySounds.key(seed: 1))) != nil)
        #expect(NSSound(data: KeySounds.wav(KeySounds.ring())) != nil)
        #expect(KeySounds.key(seed: 1).allSatisfy { abs($0) <= 1.1 })
    }
}
