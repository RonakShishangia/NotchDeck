import Foundation

/// Small HTTPS requests for the live features: no cookies, no cache on disk, nothing about you beyond what the
/// request itself needs.
enum WebData {
    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    enum Failure: LocalizedError, Equatable {
        case status(Int), notHTTPS, unreadable

        var errorDescription: String? {
            switch self {
            case .status(401), .status(403): String(localized: "The service refused the request.")
            case .status(429): String(localized: "Too many requests. NotchDeck will try again later.")
            case .status(let code): String(localized: "The service answered with error \(code).")
            case .notHTTPS: String(localized: "The address has to start with https://.")
            case .unreadable: String(localized: "The answer couldn't be read.")
            }
        }
    }

    static let limit = 2_000_000

    static let fetch: Fetch = { request in
        guard request.url?.scheme == "https" else { throw Failure.notHTTPS }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 30
        configuration.httpShouldSetCookies = false
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.expectedContentLength <= Int64(limit) else {
            bytes.task.cancel()
            throw Failure.unreadable
        }
        do {
            return (try await collect(bytes, limit: limit), http)
        } catch {
            bytes.task.cancel()
            throw error
        }
    }

    /// Stops reading at the limit, so an endless answer can't fill the memory.
    static func collect<Bytes: AsyncSequence>(_ bytes: Bytes, limit: Int) async throws -> Data where Bytes.Element == UInt8 {
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw Failure.unreadable }
            data.append(byte)
        }
        return data
    }
}
