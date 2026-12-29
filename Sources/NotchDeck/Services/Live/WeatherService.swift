import CoreLocation
import Foundation

/// The weather now and for the next 24 hours, read from MET Norway's forecast.
struct WeatherReport: Equatable {
    var temperature: Double
    var high: Double
    var low: Double
    /// MET Norway's name for the weather, such as "partlycloudy_night".
    var code: String

    var symbol: String { Self.symbol(for: code) }
    var summary: String { Self.summary(for: code) }

    /// Reads the "compact" forecast: https://api.met.no/weatherapi/locationforecast/2.0/documentation
    static func parse(_ data: Data, now: Date) throws -> WeatherReport {
        struct Forecast: Decodable {
            struct Properties: Decodable { var timeseries: [Step] }
            struct Step: Decodable {
                struct Values: Decodable {
                    struct Instant: Decodable { var details: Details }
                    struct Details: Decodable {
                        var airTemperature: Double?
                        enum CodingKeys: String, CodingKey { case airTemperature = "air_temperature" }
                    }
                    struct Period: Decodable {
                        struct Summary: Decodable {
                            var symbolCode: String
                            enum CodingKeys: String, CodingKey { case symbolCode = "symbol_code" }
                        }
                        var summary: Summary?
                    }
                    var instant: Instant
                    var nextHour: Period?
                    var nextSixHours: Period?

                    enum CodingKeys: String, CodingKey {
                        case instant
                        case nextHour = "next_1_hours"
                        case nextSixHours = "next_6_hours"
                    }
                }
                var time: Date
                var data: Values
            }
            var properties: Properties
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let steps = try? decoder.decode(Forecast.self, from: data).properties.timeseries else { throw WebData.Failure.unreadable }
        // The step we're in: the last one that has started, or the first if they're all ahead.
        guard let current = steps.last(where: { $0.time <= now }) ?? steps.first,
            let temperature = current.data.instant.details.airTemperature
        else { throw WebData.Failure.unreadable }
        let day = steps.filter { $0.time >= current.time && $0.time <= now.addingTimeInterval(86_400) }.compactMap(
            \.data.instant.details.airTemperature)
        return WeatherReport(
            temperature: temperature, high: day.max() ?? temperature, low: day.min() ?? temperature,
            code: (current.data.nextHour ?? current.data.nextSixHours)?.summary?.symbolCode ?? "")
    }

    static func symbol(for code: String) -> String {
        let isNight = code.hasSuffix("_night")
        let base = code.split(separator: "_").first.map(String.init) ?? ""
        if base.contains("thunder") { return "cloud.bolt.rain.fill" }
        if base.contains("sleet") { return "cloud.sleet.fill" }
        if base.contains("snow") { return "cloud.snow.fill" }
        if base.contains("heavyrain") { return "cloud.heavyrain.fill" }
        if base.contains("rain") { return "cloud.rain.fill" }
        return switch base {
        case "clearsky": isNight ? "moon.stars.fill" : "sun.max.fill"
        case "fair", "partlycloudy": isNight ? "cloud.moon.fill" : "cloud.sun.fill"
        case "fog": "cloud.fog.fill"
        case "cloudy": "cloud.fill"
        default: "thermometer.medium"
        }
    }

    /// Light, normal and heavy, then the same as showers.
    private static let precipitation: [(String, [String])] = [
        (
            "sleet",
            [
                String(localized: "Light sleet"),
                String(localized: "Sleet"),
                String(localized: "Heavy sleet"),
                String(localized: "Light sleet showers"),
                String(localized: "Sleet showers"),
                String(localized: "Heavy sleet showers"),
            ]
        ),
        (
            "snow",
            [
                String(localized: "Light snow"),
                String(localized: "Snow"),
                String(localized: "Heavy snow"),
                String(localized: "Light snow showers"),
                String(localized: "Snow showers"),
                String(localized: "Heavy snow showers"),
            ]
        ),
        (
            "rain",
            [
                String(localized: "Light rain"),
                String(localized: "Rain"),
                String(localized: "Heavy rain"),
                String(localized: "Light rain showers"),
                String(localized: "Rain showers"),
                String(localized: "Heavy rain showers"),
            ]
        ),
    ]

    static func summary(for code: String) -> String {
        let base = code.split(separator: "_").first.map(String.init) ?? ""
        if base.contains("thunder") { return String(localized: "Thunder") }
        // Every combination in full: word order and endings differ too much between languages to glue them together.
        for (kind, titles) in precipitation where base.contains(kind) {
            let strength = base.hasPrefix("light") ? 0 : base.hasPrefix("heavy") ? 2 : 1
            return titles[strength + (base.contains("showers") ? 3 : 0)]
        }
        return switch base {
        case "clearsky": String(localized: "Clear sky")
        case "fair": String(localized: "Mostly clear")
        case "partlycloudy": String(localized: "Partly cloudy")
        case "fog": String(localized: "Fog")
        case "cloudy": String(localized: "Cloudy")
        default: ""
        }
    }
}

/// Weather for a town you type. Off until you turn it on. It needs no location permission: Apple's geocoder turns the
/// town's name into a place, and only that place, rounded to about a kilometre, goes to MET Norway.
@MainActor
final class WeatherService: ObservableObject {
    struct Place: Codable, Equatable {
        var name: String
        /// Region and country, because many towns share a name.
        var area: String?
        var latitude: Double
        var longitude: Double

        var fullName: String { [name, area].compactMap { $0 }.joined(separator: ", ") }

        /// Region and country, without repeating the town itself (as in Berlin, Berlin).
        static func area(of name: String, region: String?, country: String?) -> String? {
            let parts = [region, country].compactMap { $0 }.filter { !$0.isEmpty && $0 != name }
            return parts.isEmpty ? nil : parts.joined(separator: ", ")
        }
    }

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: "weatherEnabled")
            if isEnabled { refresh() } else { report = nil }
        }
    }
    @Published private(set) var place: Place?
    @Published private(set) var report: WeatherReport?
    @Published private(set) var problem: String?
    @Published private(set) var isLooking = false

    /// MET Norway asks every app to name a contact. Without one in Info.plist the feature isn't offered.
    let contact: String
    var isAvailable: Bool { !contact.isEmpty }
    /// The open notch shows it, so that's the only time it's fetched.
    var isVisible = false { didSet { if isVisible, !oldValue { refresh() } } }

    private let defaults: UserDefaults
    private let fetch: WebData.Fetch
    private var expires = Date.distantPast
    private var lastModified: String?
    private var task: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard, contact: String = Bundle.main.infoDictionary?["NDWeatherContact"] as? String ?? "",
        fetch: @escaping WebData.Fetch = WebData.fetch
    ) {
        self.defaults = defaults
        self.contact = contact
        self.fetch = fetch
        isEnabled = defaults.bool(forKey: "weatherEnabled")
        place = defaults.data(forKey: "weatherPlace").flatMap { try? JSONDecoder().decode(Place.self, from: $0) }
    }

    /// Finds a town by name. Called only when you press Return or Set.
    func find(_ town: String) {
        let town = town.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !town.isEmpty, !isLooking else { return }
        isLooking = true
        problem = nil
        Task {
            let found = try? await CLGeocoder().geocodeAddressString(town).first
            isLooking = false
            guard let found, let at = found.location?.coordinate else {
                problem = String(localized: "\u{201C}\(town)\u{201D} wasn't found.")
                return
            }
            let name = found.locality ?? found.name ?? town
            let area = Place.area(of: name, region: found.administrativeArea, country: found.country)
            set(Place(name: name, area: area, latitude: at.latitude, longitude: at.longitude))
        }
    }

    func set(_ new: Place) {
        // Two decimals is about a kilometre: right for the weather, and not an address.
        let rounded = Place(
            name: new.name, area: new.area, latitude: (new.latitude * 100).rounded() / 100, longitude: (new.longitude * 100).rounded() / 100
        )
        place = rounded
        defaults.set(try? JSONEncoder().encode(rounded), forKey: "weatherPlace")
        report = nil
        expires = .distantPast
        lastModified = nil
        task?.cancel()
        task = nil
        refresh()
    }

    static func request(_ place: Place, contact: String, version: String, lastModified: String?) -> URLRequest? {
        var parts = URLComponents(string: "https://api.met.no/weatherapi/locationforecast/2.0/compact")
        parts?.queryItems = [.init(name: "lat", value: String(place.latitude)), .init(name: "lon", value: String(place.longitude))]
        guard let url = parts?.url else { return nil }
        var request = URLRequest(url: url)
        request.setValue("NotchDeck/\(version) \(contact)", forHTTPHeaderField: "User-Agent")
        if let lastModified { request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since") }
        return request
    }

    /// Asks again only once the last forecast has run out, as MET Norway requires.
    func refresh(now: Date = Date()) {
        guard isEnabled, isAvailable, let place, task == nil, now >= expires else { return }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1"
        guard let request = Self.request(place, contact: contact, version: version, lastModified: lastModified) else { return }
        task = Task {
            defer { if self.place == place { task = nil } }
            do {
                let (data, response) = try await fetch(request)
                guard self.place == place, isEnabled else { return }
                expires = Self.expiry(response, now: now)
                if response.statusCode == 304 { return }
                guard (200..<300).contains(response.statusCode) else { throw WebData.Failure.status(response.statusCode) }
                report = try WeatherReport.parse(data, now: now)
                lastModified = response.value(forHTTPHeaderField: "Last-Modified")
                problem = nil
            } catch {
                guard self.place == place, !Task.isCancelled else { return }
                expires = max(expires, now.addingTimeInterval(600))
                problem = error.localizedDescription
            }
        }
    }

    /// When the service says to ask again: at least ten minutes from now, at most three hours.
    static func expiry(_ response: HTTPURLResponse, now: Date) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let said = response.value(forHTTPHeaderField: "Expires").flatMap(formatter.date) ?? now
        return min(max(said, now.addingTimeInterval(600)), now.addingTimeInterval(10_800))
    }

    static func format(_ celsius: Double, locale: Locale = .current) -> String {
        let unit: UnitTemperature = locale.measurementSystem == .us ? .fahrenheit : .celsius
        let value = Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: unit).value.rounded()
        return "\(Int(value))°"
    }

    #if DEBUG
        func debugShowSample(_ report: WeatherReport?) {
            place = report == nil ? nil : Place(name: "Bergen", latitude: 60.39, longitude: 5.32)
            self.report = report
        }
    #endif
}
