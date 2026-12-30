import Foundation
import Testing

@testable import NotchDeck

/// Reads the translations from the repository. `Scripts/list-strings.sh --check` compares them with the texts in the code.
@Suite struct LanguageTests {
    static let resources = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources")
    static let languages = [
        "ar", "de", "es", "fr", "id", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "sv", "th", "tr", "uk", "vi", "zh-Hans", "zh-Hant",
    ]

    static func table(_ language: String, _ name: String = "Localizable") throws -> [String: String] {
        let data = try Data(contentsOf: resources.appendingPathComponent("\(language).lproj/\(name).strings"))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
    }

    static func infoPlist() throws -> [String: Any] {
        let data = try Data(contentsOf: resources.appendingPathComponent("Info.plist"))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    /// The placeholders in the order their values arrive, with "%2$@" put back in its place. "%%" is only a percent sign.
    static func placeholders(_ text: String) -> [String] {
        var next = 0
        var found: [Int: String] = [:]
        for match in text.matches(of: #/%(?:(\d+)\$)?(@|lld|d|%)/#) where match.output.2 != "%" {
            let position = match.output.1.flatMap { Int($0) } ?? next + 1
            next += 1
            found[position] = String(match.output.2)
        }
        return found.sorted { $0.key < $1.key }.map(\.value)
    }

    @Test func infoPlistListsEveryLanguage() throws {
        let listed = try #require(try Self.infoPlist()["CFBundleLocalizations"] as? [String])
        #expect(Set(listed) == Set(Self.languages + ["en"]))
        let folders = try FileManager.default.contentsOfDirectory(atPath: Self.resources.path).filter { $0.hasSuffix(".lproj") }
        #expect(Set(folders) == Set(listed.map { "\($0).lproj" }))
    }

    @Test(arguments: languages) func everyTextIsTranslated(language: String) throws {
        let table = try Self.table(language)
        #expect(Set(table.keys) == Set(try Self.table("de").keys))
        for (english, translation) in table {
            #expect(!translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(english)")
            #expect(Self.placeholders(translation) == Self.placeholders(english), "\(english)")
            // A lone % followed by a letter would be read as a placeholder, and could crash.
            let leftover = translation.replacing(#/%(\d+\$)?(@|lld|d|%)/#, with: "")
            #expect(!leftover.contains("%") || Self.placeholders(english).isEmpty, "\(english)")
        }
    }

    /// Some texts tell people which button or setting to use, so they have to name it exactly as it appears.
    @Test(arguments: languages) func textsNameSettingsAsTheyAppear(language: String) throws {
        let table = try Self.table(language)
        let mentions = [
            ("Pop-ups are off. Turn on “", "Show music, timers and pop-ups in the closed notch"),
            ("Allow once lets", "Allow once"),
            ("When Claude Code asks to use a tool", "Allow once"),
            ("When Claude Code asks to use a tool", "Deny"),
            ("Adds Paste link", "Paste link"),
            ("Six tiles fit", "Now playing"),
            ("Choose a town in", "Live"),
            ("Add your key in", "Live"),
            ("NotchDeck only contacts", "Check Now"),
        ]
        for (start, name) in mentions {
            let text = try #require(table.first { $0.key.hasPrefix(start) }, "\(start)")
            let translated = try #require(table[name], "\(name)")
            #expect(text.value.localizedCaseInsensitiveContains(translated), "\(language): \(start) should name “\(translated)”")
        }
    }

    @Test(arguments: languages + ["en"]) func permissionReasonsAreTranslated(language: String) throws {
        let reasons = try Self.infoPlist().filter { $0.key.hasSuffix("UsageDescription") }.compactMapValues { $0 as? String }
        let table = try Self.table(language, "InfoPlist")
        #expect(Set(table.keys) == Set(reasons.keys))
        if language == "en" { #expect(table == reasons) }
        for (key, text) in table { #expect(text.contains("NotchDeck"), "\(key)") }
    }

    @Test(arguments: languages + ["en"]) func onlyArabicReadsRightToLeft(language: String) {
        #expect(ReadingDirection.of(language: language) == (language == "ar" ? .rightToLeft : .leftToRight))
    }

    @Test func oneAndManyReadNaturally() {
        #expect(Plural.items(1) == "1 item")
        #expect(Plural.items(3) == "3 items")
        #expect(Plural.files(1) == "1 file")
        #expect(Plural.files(0) == "0 files")
    }
}
