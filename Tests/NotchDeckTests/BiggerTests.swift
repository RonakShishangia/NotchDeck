import AppKit
import Testing

@testable import NotchDeck

@MainActor
private func waitUntil(_ limit: TimeInterval = 8, _ done: @MainActor () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(limit)
    while !done() {
        guard Date() < end else { return false }
        try? await Task.sleep(for: .milliseconds(30))
    }
    return true
}

@Suite("Home tiles", .serialized)
@MainActor
struct HomeTests {
    private let name = "app.notchdeck.home-tests"
    private func emptyDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func layouts() {
        #expect(HomeLayout.make(HomeLayout.standard) == .large(beside: [.clock, .status]))
        #expect(HomeLayout.make([.playing]) == .large(beside: []))
        #expect(HomeLayout.make([.clock, .playing, .todo, .notes]) == .grid([[.playing, .clock], [.todo, .notes]]))
        #expect(HomeLayout.make([.clock, .status, .todo, .notes]) == .grid([[.clock, .status], [.todo, .notes]]))
        #expect(HomeLayout.make([]) == .grid([]))
    }

    @Test func neverMoreThanThreeColumnsOrTwoRows() {
        for playing in [true, false] {
            let all = HomeWidget.allCases.filter { playing || $0 != .playing }
            for count in 0...all.count {
                guard case .grid(let rows) = HomeLayout.make(Array(all.prefix(count))) else { continue }
                #expect(rows.count <= 2)
                for row in rows { #expect(row.reduce(0) { $0 + ($1 == .playing ? 2 : 1) } <= 3) }
            }
        }
    }

    @Test func offMeansTheUsualHome() {
        let defaults = emptyDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let home = HomeStore(defaults: defaults)
        home.set(.clock, shown: false)
        #expect(home.widgets == HomeLayout.standard)
        home.isCustom = true
        #expect(home.widgets == [.playing, .status])
    }

    @Test func toolTilesNeedTheirToolAndChoicesComeBack() {
        let defaults = emptyDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let home = HomeStore(defaults: defaults)
        home.isCustom = true
        home.set(.todo, shown: true)
        home.move(.clock, by: -1)
        home.unavailable = HomeStore.unavailable(tools: [], weather: false, markets: false)
        #expect(!home.widgets.contains(.todo))
        #expect(HomeStore(defaults: defaults).widgets == [.clock, .playing, .status, .todo])
        #expect(!home.canMove(.clock, by: -1))
    }
}

@Suite("Shake")
struct ShakeTests {
    private func shakes(_ points: [(Double, TimeInterval)]) -> Int {
        var detector = ShakeDetector()
        return points.reduce(0) { $0 + (detector.update(x: $1.0, at: $1.1) ? 1 : 0) }
    }

    @Test func sideToSideCounts() {
        let points = (0..<8).map { (Double($0 % 2) * 80, Double($0) * 0.12) }
        #expect(shakes(points) == 1)
    }

    @Test func ordinaryDragsDoNot() {
        #expect(shakes((0..<60).map { (Double($0) * 20, Double($0) * 0.03) }) == 0)
        #expect(shakes((0..<40).map { (Double($0 % 2) * 12, Double($0) * 0.05) }) == 0, "Too small")
        #expect(shakes((0..<20).map { (Double($0 % 2) * 80, Double($0) * 0.6) }) == 0, "Too slow")
    }
}

@Suite("Shell")
@MainActor
struct ShellTests {
    @Test func cleansTerminalCodes() {
        #expect(ShellOutput.clean("\u{1B}[1;32mok\u{1B}[0m\r\ndone\u{07}") == "ok\ndone")
        #expect(ShellOutput.clean("\u{1B}]0;title\u{07}héllo 👋🏽\t1") == "héllo 👋🏽\t1")
    }

    @Test func keepsTheEndOfLongOutput() {
        var output = ShellOutput()
        output.append(String(repeating: "a", count: ShellOutput.limit))
        #expect(!output.wasCut)
        output.append("the end")
        #expect(output.wasCut && output.text.hasSuffix("the end") && output.text.count <= ShellOutput.limit)
    }

    @Test func runsAndReportsTheCode() async {
        let shell = ShellRunner()
        shell.run("echo one; echo two >&2; exit 3")
        #expect(shell.isRunning)
        #expect(await waitUntil { shell.state == .finished(3) })
        #expect(shell.output.text.contains("one\n") && shell.output.text.contains("two\n"))
    }

    @Test func blankDoesNothing() {
        let shell = ShellRunner()
        shell.run("  \n")
        #expect(shell.state == .idle)
    }

    /// Stop has to reach what the command started, not only the shell.
    @Test func stopEndsChildrenToo() async throws {
        let shell = ShellRunner()
        shell.run("sleep 47 & echo child $!; wait")
        #expect(await waitUntil { shell.output.text.contains("child ") })
        let line = try #require(shell.output.text.split(separator: "\n").first { $0.hasPrefix("child ") })
        let child = try #require(pid_t(line.dropFirst(6)))
        #expect(kill(child, 0) == 0)
        shell.stop()
        #expect(await waitUntil { shell.state == .stopped })
        #expect(await waitUntil { kill(child, 0) != 0 })
    }
}

@Suite("Voice follow")
struct ScriptFollowerTests {
    private let script = """
        Good morning everyone, and thank you for coming. Today I want to talk about the harbour.
        The harbour was built in 1902, and thank you is not something its builders heard often.
        We begin with the lighthouse.
        """

    @Test func followsWordByWord() {
        var follower = ScriptFollower(script: script)
        let heard1 = follower.hear("good morning")
        #expect(heard1)
        #expect(follower.position == 2)
        let heard2 = follower.hear("good morning everyone and thank you")
        #expect(heard2)
        #expect(follower.position == 6)
    }

    @Test func survivesMistakesAndAdLibs() {
        var follower = ScriptFollower(script: script)
        _ = follower.hear("Good morning everyone and thank you for coming")
        let place = follower.position
        let heard3 = follower.hear("um so yeah anyway")
        #expect(!heard3)
        #expect(follower.position == place)
        let heard4 = follower.hear("today I wanna talk about the harbor")
        #expect(heard4)
        #expect(follower.words[follower.position].text == "the", "Ready for the second line")
    }

    @Test func aCommonWordDoesNotJumpAhead() {
        var follower = ScriptFollower(script: script)
        _ = follower.hear("good morning everyone")
        let place = follower.position
        _ = follower.hear("the")
        #expect(follower.position == place)
    }

    @Test func skippingALineWorksAndTheEndIsKnown() {
        var follower = ScriptFollower(script: "One two three. Four five six. Seven eight nine.")
        let heard5 = follower.hear("seven eight nine")
        #expect(heard5)
        #expect(follower.isFinished && follower.location == nil)
    }

    @Test func emptyScript() {
        var follower = ScriptFollower(script: "")
        let heard6 = follower.hear("hello")
        #expect(!heard6)
        #expect(!follower.isFinished)
    }

    @Test func laterWordsAreLower() {
        let font = NSFont.systemFont(ofSize: 21, weight: .semibold)
        let follower = ScriptFollower(script: script)
        let heights = follower.words.map { ScriptLayout.share(at: $0.location, in: script, width: 400, font: font, lineSpacing: 5) }
        #expect(heights.first == 0)
        #expect(heights == heights.sorted())
        #expect(heights.last! > 0.5)
        #expect(ScriptLayout.share(at: .max, in: script, width: 400, font: font, lineSpacing: 5) == 1)
    }
}

@Suite("Displays")
struct DisplayNotchTests {
    @Test func housing() {
        let notch = DisplayNotch(frame: CGRect(x: 0, y: 0, width: 1470, height: 956), menuBarHeight: 32, housing: (645.5, 179, 32))
        #expect(notch.centerX == 735 && notch.size == CGSize(width: 191, height: 32) && notch.hasHousing)
    }

    @Test func pillOnADisplayToTheLeftAndAbove() {
        let notch = DisplayNotch(frame: CGRect(x: -1920, y: 300, width: 1920, height: 1080), menuBarHeight: 24, housing: nil)
        #expect(notch.centerX == -960 && notch.top == 1380 && !notch.hasHousing)
        let frame = notch.windowFrame(size: CGSize(width: 800, height: 320))
        #expect(frame == CGRect(x: -1360, y: 1060, width: 800, height: 320))
        #expect(notch.hoverZone(closed: notch.size).contains(CGPoint(x: -960, y: 1379)))
        #expect(!notch.hoverZone(closed: notch.size).contains(CGPoint(x: -700, y: 1379)))
    }
}

@Suite("Downloads", .serialized)
@MainActor
struct DownloadTests {
    @Test func names() {
        #expect(DownloadMonitor.displayName(URL(fileURLWithPath: "/a/Harbour.zip.crdownload")) == "Harbour.zip")
        #expect(DownloadMonitor.displayName(URL(fileURLWithPath: "/a/Harbour.zip")) == "Harbour.zip")
    }

    @Test func followsTheFileThroughItsRename() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("downloads-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let partial = folder.appendingPathComponent("Unconfirmed 334569.crdownload")
        try Data("x".utf8).write(to: partial)
        let reference = (partial as NSURL).fileReferenceURL() as NSURL?
        #expect(DownloadMonitor.isTemporary(DownloadMonitor.displayName(partial)))
        #expect(DownloadMonitor.finished(reference: reference, guess: folder.appendingPathComponent("Unconfirmed 334569")) == nil)
        try FileManager.default.moveItem(at: partial, to: folder.appendingPathComponent("Harbour.zip"))
        #expect(DownloadMonitor.finished(reference: reference, guess: nil)?.lastPathComponent == "Harbour.zip")
    }

    @Test func oneNumberForAll() {
        func item(_ fraction: Double?) -> DownloadMonitor.Item { .init(id: UUID(), name: "a", fraction: fraction) }
        #expect(DownloadMonitor.overall([]) == nil)
        #expect(DownloadMonitor.overall([item(0.25), item(0.75)]) == 0.5)
        #expect(DownloadMonitor.overall([item(0.25), item(nil)]) == nil)
    }

    @Test func offFollowsNothing() {
        let monitor = DownloadMonitor(folder: nil)
        monitor.isEnabled = false
        #expect(monitor.follow(Progress(totalUnitCount: 10), name: "a") == nil)
        #expect(monitor.items.isEmpty)
    }

    @Test func activityOrder() {
        func pick(timer: Bool, media: Bool) -> LiveActivity {
            .resolve(
                playback: media ? .init(bundleID: "com.apple.Music", isPlaying: true) : nil, timerRunning: timer, downloading: true,
                enabled: true,
                fullScreenApps: [])
        }
        #expect(pick(timer: false, media: true) == .download)
        #expect(pick(timer: true, media: true) == .timer)
    }
}
