import Foundation
import Testing

@testable import NotchDeck

@Suite("Desk", .serialized)
@MainActor
struct DeskTests {
    private func temporaryFile() -> DeskFile {
        DeskFile(url: FileManager.default.temporaryDirectory.appendingPathComponent("desk-\(UUID().uuidString)/desk.json"))
    }

    /// One suite that's emptied each time, so the tests never leave a trail of preference files.
    private func temporaryDefaults() -> UserDefaults {
        let name = "app.notchdeck.desk-tests"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func everyToolStartsOff() {
        let desk = DeskStore(file: temporaryFile(), defaults: temporaryDefaults())
        #expect(desk.tools.isEmpty)
        #expect(desk.current == nil)
    }

    @Test func writingAndSwitchesComeBack() {
        let file = temporaryFile()
        let defaults = temporaryDefaults()
        defer {
            defaults.removePersistentDomain(forName: "app.notchdeck.desk-tests")
            try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
        }
        let desk = DeskStore(file: file, defaults: defaults)
        desk.enabled = [.todo, .teleprompter]
        desk.selected = .teleprompter
        desk.content.notes = "Ferry at 9:40"
        desk.content.addTodo("Send the invoice")
        desk.content.addCountdown("Launch", on: Date(timeIntervalSince1970: 1_800_000_000))
        desk.saveNow()

        let again = DeskStore(file: file, defaults: defaults)
        #expect(again.content == desk.content)
        #expect(again.tools == [.todo, .teleprompter])
        #expect(again.current == .teleprompter)
        again.enabled = [.todo]
        #expect(again.current == .todo, "the last tool used is off, so another one shows")
        #expect(again.content.notes == "Ferry at 9:40", "turning a tool off keeps what was written")
    }

    @Test func onlyYourAccountCanReadTheFile() throws {
        let file = temporaryFile()
        defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
        try file.save(DeskContent())
        try file.save(DeskContent())
        let mode = try FileManager.default.attributesOfItem(atPath: file.url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func aDamagedFileIsSetAsideNotOverwritten() throws {
        let file = temporaryFile()
        let folder = file.url.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{ my notes".utf8).write(to: file.url)
        let desk = DeskStore(file: file, defaults: temporaryDefaults())
        #expect(desk.content == DeskContent())
        desk.content.notes = "New"
        desk.saveNow()
        let kept = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("desk-unreadable") }
        #expect(try kept.map { try String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) } == ["{ my notes"])
    }

    @Test func aFileFromAnotherVersionStillOpens() throws {
        let content = try JSONDecoder().decode(DeskContent.self, from: Data(#"{"notes":"Hi","somethingNew":1}"#.utf8))
        #expect(content.notes == "Hi")
        #expect(content.todos.isEmpty)
    }

    @Test func blankAndExtraItemsAreRefused() {
        var content = DeskContent()
        let addedBlank = [content.addTodo("  \n"), content.addCountdown(" ", on: Date())]
        #expect(addedBlank == [false, false])
        for number in 0..<(DeskContent.todoLimit + 5) { content.addTodo("\(number)") }
        #expect(content.todos.count == DeskContent.todoLimit)
    }

    @Test func countdownsCountCalendarDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        func date(_ month: Int, _ day: Int, _ hour: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
        }
        let late = DeskContent.Countdown(title: "x", date: try date(3, 30, 0))
        #expect(late.days(from: try date(3, 29, 23), calendar: calendar) == 1, "an hour away, but tomorrow")
        #expect(late.days(from: try date(3, 28, 12), calendar: calendar) == 2, "across the clock change")
        #expect(late.days(from: try date(3, 30, 22), calendar: calendar) == 0)
        #expect([-3, -1, 0, 1, 12].map(DeskContent.Countdown.label) == ["3 days ago", "Yesterday", "Today", "Tomorrow", "12 days"])
    }

    @Test func thePrompterKeepsItsPlace() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var prompter = Prompter(speed: 30)
        prompter.play(at: start)
        #expect(prompter.offset(at: start + 2) == 60)
        prompter.changeSpeed(by: 10, at: start + 2)
        #expect(prompter.offset(at: start + 2) == 60)
        #expect(prompter.offset(at: start + 3) == 100)
        prompter.pause(at: start + 3)
        #expect(prompter.offset(at: start + 60) == 100)
        prompter.changeSpeed(by: 500, at: start)
        #expect(prompter.speed == Prompter.speeds.upperBound)
        #expect(!prompter.isPlaying)
        prompter.restart()
        #expect(prompter.offset(at: start + 60) == 0)
    }

    @Test func theDeskTabIsHiddenWhileItsToolsAreOff() {
        var layout = TabLayout(savedOrder: ["home", "desk", "apps"], savedHidden: [])
        layout.unavailable = [.desk]
        #expect(!layout.visible.contains(.desk))
        #expect(!layout.shown(selected: .desk).contains(.desk))
        #expect(!layout.canMove(.apps, by: -1), "Apps is already the first tab after Home")
        layout.move(.apps, by: 1)
        #expect(layout.visible.prefix(3) == [.home, .camera, .apps])
        layout.reset()
        #expect(layout.isStandard && layout.unavailable == [.desk])
        layout.unavailable = []
        #expect(layout.visible.last == .desk)
    }
}

@Suite("Link downloads")
struct LinkDownloadTests {
    @Test func onlyPlainHTTPSLinksCount() {
        #expect(LinkDownload.link(in: " https://example.com/a.zip\n")?.host == "example.com")
        for text in [
            "", "a.zip", "http://example.com/a.zip", "file:///etc/hosts", "https://user:pw@example.com/a", "see https://example.com/a",
        ] {
            #expect(LinkDownload.link(in: text) == nil, "\(text)")
        }
    }

    @Test func namesCantLeaveTheFolder() {
        #expect(LinkDownload.fileName(suggested: "photo.png") == "photo.png")
        #expect(LinkDownload.fileName(suggested: "../../.zshrc") == "-..-.zshrc")
        #expect(LinkDownload.fileName(suggested: ".hidden") == "hidden")
        #expect(LinkDownload.fileName(suggested: nil) == "Download")
        #expect(LinkDownload.fileName(suggested: "..") == "Download")
        let long = LinkDownload.fileName(suggested: String(repeating: "é", count: 300) + ".pdf")
        #expect(long.hasSuffix(".pdf") && long.utf8.count < 255)
    }

    @Test func webPagesAndErrorsAreRefused() throws {
        let url = try #require(URL(string: "https://example.com"))
        func response(_ status: Int, _ type: String) throws -> URLResponse {
            try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": type]))
        }
        try LinkDownload.check(try response(200, "application/zip"))
        #expect(throws: LinkDownload.Failure.status(404)) { try LinkDownload.check(try response(404, "application/zip")) }
        #expect(throws: LinkDownload.Failure.webPage) { try LinkDownload.check(try response(200, "text/html; charset=utf-8")) }
    }

    @Test func filesAreMarkedAsDownloadedAndNeverOverwritten() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("links-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let link = try #require(URL(string: "https://example.com/a.txt"))
        var names: [String] = []
        for text in ["one", "two"] {
            let temporary = folder.appendingPathComponent("t.tmp")
            try Data(text.utf8).write(to: temporary)
            let file = try LinkDownload.store(temporary, named: "a.txt", from: link, in: folder)
            names.append(file.lastPathComponent)
            #expect(try file.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil)
        }
        #expect(names == ["a.txt", "a 2.txt"])
        #expect(try String(contentsOf: folder.appendingPathComponent("a.txt"), encoding: .utf8) == "one")
    }
}
