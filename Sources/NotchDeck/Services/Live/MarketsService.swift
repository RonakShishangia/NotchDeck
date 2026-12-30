import Foundation
import Security

struct Quote: Equatable, Identifiable {
    var symbol: String
    var price: Double
    /// Change since the last close, in percent.
    var change: Double

    var id: String { symbol }

    /// Finnhub's quote: https://finnhub.io/docs/api/quote. It answers zero for a symbol it doesn't know.
    static func parse(_ data: Data, symbol: String) throws -> Quote? {
        struct Answer: Decodable {
            var c: Double?
            var dp: Double?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw WebData.Failure.unreadable }
        guard let price = answer.c, price > 0 else { return nil }
        return Quote(symbol: symbol, price: price, change: answer.dp ?? 0)
    }
}

/// One secret in your login keychain.
struct KeychainItem {
    static let finnhub = KeychainItem(service: "app.notchdeck.NotchDeck.finnhub", account: "api-key")

    var service: String
    var account: String

    private var query: [CFString: Any] { [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account] }

    func read() -> String? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(
            query.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 } as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    @discardableResult func write(_ value: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return true }
        return SecItemAdd(query.merging([kSecValueData: Data(value.utf8)]) { $1 } as CFDictionary, nil) == errSecSuccess
    }
}

/// Prices for a few symbols, from Finnhub with your own key. Off until you turn it on. For information only.
@MainActor
final class MarketsService: ObservableObject {
    static let limit = 4
    static let interval: TimeInterval = 60

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: "marketsEnabled")
            isEnabled ? schedule() : stop()
        }
    }
    @Published private(set) var symbols: [String]
    @Published private(set) var quotes: [Quote] = []
    @Published private(set) var updated: Date?
    @Published private(set) var problem: String?
    @Published private(set) var hasKey: Bool
    /// The open notch shows prices, so that's the only time they're fetched.
    var isVisible = false { didSet { if isVisible != oldValue { isVisible ? schedule() : timer?.invalidate() } } }

    private let defaults: UserDefaults
    private let fetch: WebData.Fetch
    private let readKey: () -> String?
    private let writeKey: (String) -> Bool
    private var key: String?
    private var timer: Timer?
    private var task: Task<Void, Never>?
    private var lastTry = Date.distantPast

    init(
        defaults: UserDefaults = .standard, fetch: @escaping WebData.Fetch = WebData.fetch,
        readKey: @escaping () -> String? = { KeychainItem.finnhub.read() },
        writeKey: @escaping (String) -> Bool = { KeychainItem.finnhub.write($0) }
    ) {
        self.defaults = defaults
        self.fetch = fetch
        self.readKey = readKey
        self.writeKey = writeKey
        isEnabled = defaults.bool(forKey: "marketsEnabled")
        symbols = Self.clean(defaults.stringArray(forKey: "marketSymbols") ?? [])
        hasKey = defaults.bool(forKey: "marketsHaveKey")
    }

    /// Up to four symbols, in capitals, without repeats or anything that isn't part of a symbol.
    static func clean(_ symbols: [String]) -> [String] {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.:-_^=")
        var seen: Set<String> = []
        return Array(
            symbols.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
                .filter { !$0.isEmpty && $0.count <= 24 && $0.unicodeScalars.allSatisfy(allowed.contains) && seen.insert($0).inserted }
                .prefix(limit))
    }

    func setSymbols(_ text: String) {
        symbols = Self.clean(text.components(separatedBy: CharacterSet(charactersIn: ", \n")))
        defaults.set(symbols, forKey: "marketSymbols")
        quotes = quotes.filter { symbols.contains($0.symbol) }
        lastTry = .distantPast
        schedule()
    }

    func setKey(_ new: String) {
        let new = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard writeKey(new) else {
            problem = String(localized: "The key couldn't be saved in your keychain.")
            return
        }
        key = new.isEmpty ? nil : new
        hasKey = key != nil
        defaults.set(hasKey, forKey: "marketsHaveKey")
        problem = nil
        if !hasKey { quotes = [] }
        lastTry = .distantPast
        schedule()
    }

    private func stop() {
        timer?.invalidate()
        task?.cancel()
        task = nil
        quotes = []
        updated = nil
    }

    private func schedule() {
        timer?.invalidate()
        guard isEnabled, isVisible else { return }
        refresh()
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    static func request(_ symbol: String, key: String) -> URLRequest? {
        var parts = URLComponents(string: "https://finnhub.io/api/v1/quote")
        parts?.queryItems = [.init(name: "symbol", value: symbol)]
        guard let url = parts?.url else { return nil }
        var request = URLRequest(url: url)
        // In a header, so the key isn't part of any address that gets logged.
        request.setValue(key, forHTTPHeaderField: "X-Finnhub-Token")
        return request
    }

    func refresh(now: Date = Date()) {
        guard isEnabled, hasKey, !symbols.isEmpty, task == nil, now.timeIntervalSince(lastTry) >= Self.interval - 6 else { return }
        // Read when it's first needed, so a keychain question never appears at launch.
        if key == nil { key = readKey() }
        guard let key else {
            problem = String(localized: "The key isn't in your keychain any more. Enter it again.")
            return
        }
        lastTry = now
        let symbols = symbols
        task = Task {
            defer { task = nil }
            do {
                var found: [Quote] = []
                var unknown: [String] = []
                for symbol in symbols {
                    guard let request = Self.request(symbol, key: key) else { continue }
                    let (data, response) = try await fetch(request)
                    guard (200..<300).contains(response.statusCode) else { throw WebData.Failure.status(response.statusCode) }
                    if let quote = try Quote.parse(data, symbol: symbol) { found.append(quote) } else { unknown.append(symbol) }
                }
                guard !Task.isCancelled, isEnabled, symbols == self.symbols else { return }
                quotes = found
                updated = Date()
                problem = unknown.isEmpty ? nil : String(localized: "Not found: \(unknown.joined(separator: ", "))")
            } catch {
                guard !Task.isCancelled else { return }
                problem =
                    error as? WebData.Failure == .status(401)
                    ? String(localized: "Finnhub didn't accept your key.") : error.localizedDescription
            }
        }
    }

    #if DEBUG
        func debugShowSample(_ sample: [Quote]) {
            quotes = sample
            updated = sample.isEmpty ? nil : Date()
        }
    #endif
}
