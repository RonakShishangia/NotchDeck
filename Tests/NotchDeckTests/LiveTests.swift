import Foundation
import SQLite3
import Testing

@testable import NotchDeck

private func emptyDefaults(_ name: String) -> UserDefaults {
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
}

@MainActor
private func waitUntil(_ limit: TimeInterval = 8, _ done: @MainActor () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(limit)
    while !done() {
        guard Date() < end else { return false }
        try? await Task.sleep(for: .milliseconds(20))
    }
    return true
}

/// Answers every request the same way and remembers what was asked.
private final class FakeWeb: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [URLRequest] = []
    private let answer: @Sendable (URLRequest) -> (Int, String, [String: String])

    init(_ answer: @escaping @Sendable (URLRequest) -> (Int, String, [String: String])) { self.answer = answer }

    var requests: [URLRequest] { lock.withLock { asked } }
    var fetch: WebData.Fetch {
        { request in
            self.lock.withLock { self.asked.append(request) }
            let (status, body, headers) = self.answer(request)
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
        }
    }
}

@Suite("Weather", .serialized)
@MainActor
struct WeatherTests {
    private let suite = "app.notchdeck.weather-tests"
    private let now = ISO8601DateFormatter().date(from: "2026-12-29T12:20:00Z")!
    private nonisolated static let forecast = """
        {"type":"Feature","properties":{"timeseries":[
        {"time":"2026-12-29T12:00:00Z","data":{"instant":{"details":{"air_temperature":4.2}},"next_1_hours":{"summary":{"symbol_code":"partlycloudy_day"}}}},
        {"time":"2026-12-29T13:00:00Z","data":{"instant":{"details":{"air_temperature":6.0}}}},
        {"time":"2026-12-30T03:00:00Z","data":{"instant":{"details":{"air_temperature":-1.5}}}},
        {"time":"2026-12-31T13:00:00Z","data":{"instant":{"details":{"air_temperature":20}}}}]}}
        """

    @Test func saysWhichTownItFound() throws {
        typealias Place = WeatherService.Place
        let mons = Place(
            name: "Mons", area: Place.area(of: "Mons", region: "Hainault", country: "Belgium"), latitude: 50.45, longitude: 3.95)
        #expect(mons.fullName == "Mons, Hainault, Belgium")
        #expect(Place.area(of: "Berlin", region: "Berlin", country: "Germany") == "Germany")
        #expect(Place.area(of: "Singapore", region: nil, country: "Singapore") == nil)
        #expect(Place(name: "Bergen", latitude: 60.39, longitude: 5.32).fullName == "Bergen")
    }

    @Test func theAppNamesAContact() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/Info.plist")
        let contact = try #require(NSDictionary(contentsOf: file)?["NDWeatherContact"] as? String)
        #expect(URL(string: contact)?.scheme == "https")
    }

    @Test func reads() throws {
        let report = try WeatherReport.parse(Data(Self.forecast.utf8), now: now)
        #expect(report == WeatherReport(temperature: 4.2, high: 6, low: -1.5, code: "partlycloudy_day"))
        #expect(throws: WebData.Failure.unreadable) { try WeatherReport.parse(Data("{}".utf8), now: now) }
    }

    @Test func symbolsAndWords() {
        #expect(WeatherReport.symbol(for: "clearsky_night") == "moon.stars.fill")
        #expect(WeatherReport.symbol(for: "heavyrainandthunder") == "cloud.bolt.rain.fill")
        #expect(WeatherReport.summary(for: "lightsleetshowers_day") == "Light sleet showers")
        #expect(WeatherReport.summary(for: "somethingnew") == "")
    }

    @Test func units() {
        #expect(WeatherService.format(20, locale: Locale(identifier: "en_US")) == "68°")
        #expect(WeatherService.format(-0.4, locale: Locale(identifier: "nb_NO")) == "0°")
    }

    @Test func asksOnceAndSendsOnlyTheRoundedPlace() async throws {
        let defaults = emptyDefaults(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let web = FakeWeb { _ in (200, Self.forecast, [:]) }
        let weather = WeatherService(defaults: defaults, contact: "https://example.com", fetch: web.fetch)
        weather.isEnabled = true
        #expect(web.requests.isEmpty)
        weather.set(.init(name: "Bergen", latitude: 60.392991, longitude: 5.324383))
        #expect(await waitUntil { weather.report != nil })
        weather.refresh()
        try await Task.sleep(for: .milliseconds(60))
        #expect(web.requests.count == 1)
        #expect(web.requests[0].url?.query == "lat=60.39&lon=5.32")
        #expect(web.requests[0].value(forHTTPHeaderField: "User-Agent")?.hasSuffix(" https://example.com") == true)
    }

    @Test func nothingWithoutAContactOrWhileOff() async throws {
        let defaults = emptyDefaults(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let web = FakeWeb { _ in (200, Self.forecast, [:]) }
        let noContact = WeatherService(defaults: defaults, contact: "", fetch: web.fetch)
        noContact.isEnabled = true
        noContact.set(.init(name: "Bergen", latitude: 60, longitude: 5))
        let off = WeatherService(defaults: defaults, contact: "x", fetch: web.fetch)
        off.isEnabled = false
        off.isVisible = true
        try await Task.sleep(for: .milliseconds(60))
        #expect(web.requests.isEmpty)
    }

    @Test func waitsAsLongAsItsAskedTo() {
        func expiry(_ text: String?) -> Double {
            let response = HTTPURLResponse(
                url: URL(string: "https://example.com")!, statusCode: 200, httpVersion: nil, headerFields: text.map { ["Expires": $0] })!
            return WeatherService.expiry(response, now: now).timeIntervalSince(now)
        }
        #expect(expiry("Tue, 29 Dec 2026 12:50:00 GMT") == 1_800)
        #expect(expiry(nil) == 600)
        #expect(expiry("Tue, 29 Dec 2037 12:50:00 GMT") == 10_800)
    }
}

@Suite("Markets", .serialized)
@MainActor
struct MarketsTests {
    private let suite = "app.notchdeck.markets-tests"

    @Test func cleansSymbols() {
        #expect(
            MarketsService.clean([" aapl", "AAPL", "brk.b", "", "a b", "x/../y", "OANDA:EUR_USD"]) == ["AAPL", "BRK.B", "OANDA:EUR_USD"])
        #expect(MarketsService.clean((1...9).map { "S\($0)" }).count == MarketsService.limit)
    }

    @Test func readsQuotes() throws {
        #expect(try Quote.parse(Data(#"{"c":231.4,"dp":1.2}"#.utf8), symbol: "A") == Quote(symbol: "A", price: 231.4, change: 1.2))
        #expect(try Quote.parse(Data(#"{"c":0,"dp":null}"#.utf8), symbol: "A") == nil)
        #expect(throws: WebData.Failure.unreadable) { try Quote.parse(Data("no".utf8), symbol: "A") }
    }

    @Test func keyGoesInTheHeaderOnlyAndUnknownSymbolsAreNamed() async {
        let defaults = emptyDefaults(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let web = FakeWeb { ($0.url!.query!.contains("NOPE") ? (200, #"{"c":0}"#, [:]) : (200, #"{"c":10,"dp":-1}"#, [:])) }
        let markets = MarketsService(defaults: defaults, fetch: web.fetch, readKey: { nil }, writeKey: { _ in true })
        markets.isEnabled = true
        markets.isVisible = true
        markets.setSymbols("aapl, nope")
        #expect(web.requests.isEmpty)
        markets.setKey("sample-key")
        #expect(await waitUntil { markets.updated != nil })
        #expect(markets.quotes == [Quote(symbol: "AAPL", price: 10, change: -1)])
        #expect(markets.problem == "Not found: NOPE")
        #expect(
            web.requests.allSatisfy {
                !$0.url!.absoluteString.contains("sample-key") && $0.value(forHTTPHeaderField: "X-Finnhub-Token") == "sample-key"
            })
        #expect(!defaults.dictionaryRepresentation().values.contains { "\($0)".contains("sample-key") })
    }

    @Test func aRefusedKeySaysSo() async {
        let defaults = emptyDefaults(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let markets = MarketsService(
            defaults: defaults, fetch: FakeWeb { _ in (401, "", [:]) }.fetch, readKey: { nil }, writeKey: { _ in true })
        markets.isEnabled = true
        markets.isVisible = true
        markets.setSymbols("AAPL")
        markets.setKey("wrong")
        #expect(await waitUntil { markets.problem == "Finnhub didn't accept your key." })
    }
}

@Suite("Lyrics", .serialized)
@MainActor
struct LyricsTests {
    private let suite = "app.notchdeck.lyrics-tests"
    private let sample = "[ti:Low Tide]\n[offset:+500]\n[00:10.50]First line\n[00:20.50][01:00.50]Chorus\n[00:30,50]\n"

    private func track(position: Double, playing: Bool = true) -> NowPlaying {
        NowPlaying(
            source: .music, title: "Low Tide", artist: "Saltwater Rádio", album: "Harbour", duration: 200, position: position,
            isPlaying: playing,
            artworkURL: nil, fetchedAt: Date())
    }

    @Test func readsTimes() throws {
        let lyrics = try #require(Lyrics(lrc: sample))
        #expect(lyrics.lines.map(\.time) == [10, 20, 30, 60])
        #expect(
            lyrics.line(at: 5) == nil && lyrics.line(at: 10) == "First line" && lyrics.line(at: 31) == nil
                && lyrics.line(at: 61) == "Chorus")
        #expect(lyrics.nextChange(after: 20) == 30)
        #expect(Lyrics(lrc: "Just words\n[ar:Someone]") == nil)
    }

    @Test func findsTheFileAndFollowsTheSong() async throws {
        let defaults = emptyDefaults(suite)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lyrics-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        try Data(sample.utf8).write(to: folder.appendingPathComponent("saltwater radio - Low Tide.lrc"))
        let web = FakeWeb { _ in (404, "", [:]) }
        let store = LyricsStore(defaults: defaults, fetch: web.fetch)
        store.setFolder(folder)
        store.update(track(position: 9.8))
        #expect(!store.isShowing)
        store.isEnabled = true
        #expect(await waitUntil { store.isShowing })
        #expect(await waitUntil(2) { store.line == "First line" })
        store.update(track(position: 12, playing: false))
        #expect(!store.isShowing && store.line == nil)
        #expect(web.requests.isEmpty)
    }

    @Test func serverIsAskedOnlyWhenSet() throws {
        #expect(LyricsStore.request(server: "", track: track(position: 0)) == nil)
        #expect(LyricsStore.request(server: "http://example.com", track: track(position: 0)) == nil)
        let url = try #require(LyricsStore.request(server: "https://example.com", track: track(position: 0))?.url)
        #expect(
            url.path == "/api/get" && url.query?.contains("track_name=Low%20Tide") == true && url.query?.contains("duration=200") == true)
        #expect(LyricsStore.parse(Data(#"{"syncedLyrics":"[00:01.00]Hi"}"#.utf8))?.lines == [.init(time: 1, text: "Hi")])
        #expect(LyricsStore.parse(Data(#"{"syncedLyrics":null}"#.utf8)) == nil)
    }
}

/// A database with the parts of Messages' own that NotchDeck reads.
private final class FakeMessages {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("messages-\(UUID().uuidString)")
    var url: URL { folder.appendingPathComponent("chat.db") }
    private var database: OpaquePointer?

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #require(sqlite3_open(url.path, &database) == SQLITE_OK)
        run(
            """
            PRAGMA journal_mode=WAL;
            CREATE TABLE message (ROWID INTEGER PRIMARY KEY, text TEXT, attributedBody BLOB, handle_id INTEGER, date INTEGER, is_from_me INTEGER DEFAULT 0,
              item_type INTEGER DEFAULT 0, associated_message_type INTEGER DEFAULT 0, cache_has_attachments INTEGER DEFAULT 0);
            CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT);
            CREATE TABLE chat (ROWID INTEGER PRIMARY KEY, guid TEXT, display_name TEXT, style INTEGER);
            CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER);
            INSERT INTO handle VALUES (1, '+15550100'), (2, 'maya@example.com');
            INSERT INTO chat VALUES (1, 'iMessage;-;+15550100', '', 45), (2, 'iMessage;+;chat42', 'Harbour walk', 43);
            """)
    }

    func run(_ sql: String) {
        #expect(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK, "\(String(cString: sqlite3_errmsg(database)))")
    }

    func add(_ id: Int, text: String?, body: Data? = nil, from handle: Int = 1, chat: Int = 1, extra: String = "") {
        let nanoseconds = Int64(Date().timeIntervalSinceReferenceDate * 1e9)
        let hex = body.map { "X'" + $0.map { String(format: "%02x", $0) }.joined() + "'" } ?? "NULL"
        run(
            """
            BEGIN; INSERT INTO message (ROWID, text, attributedBody, handle_id, date) VALUES (\(id), \(text.map { "'\($0)'" } ?? "NULL"), \(hex), \(handle), \(nanoseconds));
            \(extra.isEmpty ? "" : "UPDATE message SET \(extra) WHERE ROWID = \(id);") INSERT INTO chat_message_join VALUES (\(chat), \(id)); COMMIT;
            """)
    }

    deinit {
        sqlite3_close(database)
        try? FileManager.default.removeItem(at: folder)
    }
}

@Suite("Messages", .serialized)
@MainActor
struct MessagesTests {
    private let suite = "app.notchdeck.messages-tests"

    /// The format Messages uses. The archiver is deprecated, so it's called by name.
    private func archived(_ text: String, mutable: Bool = false) throws -> Data {
        let archiver = try #require(NSClassFromString("NSArchiver") as? NSObject.Type)
        let result = archiver.perform(
            NSSelectorFromString("archivedDataWithRootObject:"),
            with: mutable ? NSMutableAttributedString(string: text) : NSAttributedString(string: text))
        return try #require(result?.takeUnretainedValue() as? Data)
    }

    @Test func readsArchivedText() throws {
        for text in [
            "Hi", "Dinner at 8? 🍜 Så gott", String(repeating: "a", count: 127), String(repeating: "é", count: 300),
            String(repeating: "b", count: 70_000),
        ] {
            #expect(MessageDatabase.text(inAttributedBody: try archived(text)) == text)
            #expect(MessageDatabase.text(inAttributedBody: try archived(text, mutable: true)) == text)
        }
    }

    @Test func damagedBytesGiveNothing() throws {
        let whole = try archived(String(repeating: "Hello there ", count: 30))
        for length in 0..<min(whole.count, 260) { #expect(MessageDatabase.text(inAttributedBody: whole.prefix(length)) == nil) }
        #expect(MessageDatabase.text(inAttributedBody: Data("NSString+".utf8)) == nil)
        #expect(MessageDatabase.text(inAttributedBody: Data("NSString+".utf8) + Data([0x82, 0xFF, 0xFF, 0xFF, 0xFF, 0x41])) == nil)
    }

    @Test func readsOnlyWhatOthersWrote() throws {
        let fake = try FakeMessages()
        let database = MessageDatabase(url: fake.url)
        fake.add(1, text: "Old")
        let last = try database.lastID()
        #expect(last == 1)
        fake.add(2, text: "Mine", extra: "is_from_me = 1")
        fake.add(3, text: "Liked it", extra: "associated_message_type = 2001")
        fake.add(4, text: nil, body: try archived("On my way"))
        fake.add(5, text: "See you there", from: 2, chat: 2)
        fake.add(6, text: "\u{FFFC}", extra: "cache_has_attachments = 1")
        let found = try database.messages(after: last)
        #expect(found.map(\.text) == ["On my way", "See you there", "Attachment"])
        #expect(found.map(\.groupName) == [nil, "Harbour walk", nil])
        #expect(found[0].sender == "+15550100" && found[0].chat == "iMessage;-;+15550100")
        #expect(abs(found[0].date.timeIntervalSinceNow) < 60)
    }

    @Test func aMissingDatabaseMeansNoAccess() async {
        let defaults = emptyDefaults(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(throws: MessageDatabase.Failure.self) { try MessageDatabase(url: URL(fileURLWithPath: "/nowhere/chat.db")).lastID() }
        let service = MessagesService(defaults: defaults, database: MessageDatabase(url: URL(fileURLWithPath: "/nowhere/chat.db")))
        service.isEnabled = true
        #expect(await waitUntil { service.access == .denied })
    }

    @Test func noticesNewMessagesAsTheyArrive() async throws {
        let defaults = emptyDefaults(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let fake = try FakeMessages()
        fake.add(1, text: "Old")
        let service = MessagesService(defaults: defaults, database: MessageDatabase(url: fake.url))
        var heard: [String] = []
        service.onMessage = { heard.append($0.text) }
        service.isEnabled = true
        #expect(await waitUntil { service.access == .granted })
        fake.add(2, text: "First")
        #expect(await waitUntil { heard == ["First"] })
        fake.add(3, text: "Second")
        #expect(await waitUntil { heard == ["First", "Second"] })
        service.reply(to: 3)
        #expect(service.replying?.text == "Second")
        service.isEnabled = false
        #expect(service.replying == nil)
        fake.add(4, text: "Third")
        try await Task.sleep(for: .milliseconds(700))
        #expect(heard == ["First", "Second"])
    }

    @Test func oldMessagesAreNotNews() {
        let defaults = emptyDefaults(suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = MessagesService(defaults: defaults, database: MessageDatabase(url: URL(fileURLWithPath: "/nowhere")))
        var heard: [Int64] = []
        service.onMessage = { heard.append($0.id) }
        let now = Date()
        let messages = [(1, -600.0), (2, -5.0)].map {
            IncomingMessage(id: Int64($0.0), sender: "a", chat: "c", groupName: nil, text: "t", date: now.addingTimeInterval($0.1))
        }
        service.receive(messages, now: now)
        #expect(heard == [2])
        service.receive(messages, now: now)
        #expect(heard == [2])
    }

    /// What you write must stay text, whatever is in it.
    @Test func aReplyCannotBecomeCode() throws {
        for text in ["\" & (do shell script \"echo hi\") & \"", "back\\slash \\\" end\\", "two\nlines", "plain"] {
            var error: NSDictionary?
            let result = try #require(NSAppleScript(source: "return \(MessagesService.literal(text))")).executeAndReturnError(&error)
            #expect(error == nil)
            #expect(result.stringValue == text)
        }
        #expect(
            MessagesService.script(text: "Hi", chat: "iMessage;-;+1")
                == "tell application id \"com.apple.MobileSMS\" to send \"Hi\" to chat id \"iMessage;-;+1\"")
    }
}

@Suite("Live safety")
struct LiveSafetyTests {
    @Test func blurredTextIsNotReadAloud() {
        var peek = Peek(symbol: "message.fill", title: "Maya", subtitle: "The code is 1234")
        #expect(peek.announcement == "Maya, The code is 1234")
        peek.isPrivate = true
        #expect(peek.announcement == "Maya, Hidden message")
    }

    /// An answer without an end has to stop at the limit, or this test never finishes.
    @Test(.timeLimit(.minutes(1))) func stopsReadingAtTheLimit() async throws {
        let endless = AsyncStream<UInt8>(unfolding: { 65 })
        await #expect(throws: WebData.Failure.unreadable) { try await WebData.collect(endless, limit: 1_000) }
        let short = AsyncStream<UInt8> { stream in
            for byte in 0..<UInt8(10) { stream.yield(byte) }
            stream.finish()
        }
        #expect(try await WebData.collect(short, limit: 10) == Data(0..<10))
    }
}

@Suite("Live tiles", .serialized)
@MainActor
struct LiveTileTests {
    @Test func turningOneOnAddsItIfThereIsRoom() {
        let name = "app.notchdeck.live-tile-tests"
        let defaults = emptyDefaults(name)
        defer { defaults.removePersistentDomain(forName: name) }
        let home = HomeStore(defaults: defaults)
        home.unavailable = HomeStore.unavailable(tools: [], weather: true, markets: false)
        home.add(.weather)
        #expect(home.widgets == [.playing, .clock, .status, .weather])
        for widget in [HomeWidget.system, .shelf] { home.set(widget, shown: true) }
        home.unavailable = []
        home.add(.markets)
        #expect(!home.shown.contains(.markets))
    }
}
