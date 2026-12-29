import Foundation

/// Small HTTPS requests for the live features: no cookies, no cache on disk, nothing about you beyond what the
/// request itself needs.
enum WebData {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    enum Failure: LocalizedError, Equatable {
        case status(Int), notHTTPS, unreadable

        var errorDescription: String? {
            switch self {
            case .status(401), .status(403): "The service refused the request."
            case .status(429): "Too many requests. NotchDeck will try again later."
            case .status(let code): "The service answered with error \(code)."
            case .notHTTPS: "The address has to start with https://."
            case .unreadable: "The answer couldn't be read."
            }
        }
    }

    static let limit = 2_000_000

    static let fetch: Fetch = { request in
        guard request.url?.scheme == "https" else { throw Failure.notHTTPS }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, data.count <= limit else { throw Failure.unreadable }
        return (data, http)
    }
}
