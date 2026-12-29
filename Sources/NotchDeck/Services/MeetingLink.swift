import Foundation

/// Finds the link to join a video call in a calendar event. Only known meeting services over HTTPS count, so an
/// invitation can't put any other address behind the Join button.
enum MeetingLink {
    /// Looks in the event's own link first, then its location, then its notes.
    static func find(url: URL?, location: String?, notes: String?) -> URL? {
        if let url, isMeeting(url) { return url }
        for text in [location, notes].compactMap({ $0 }) {
            if let link = links(in: text).first(where: isMeeting) { return link }
        }
        return nil
    }

    static func isMeeting(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.port == nil, let host = url.host?.lowercased() else { return false }
        // The browser resolves "/j/../elsewhere" after this check, so paths that could mean something else are refused.
        let path = url.path
        let encoded = url.path(percentEncoded: true).lowercased()
        guard !path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }), !path.contains("\\"),
            !["%2e", "%2f", "%5c"].contains(where: encoded.contains)
        else { return false }

        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        func matches(_ pattern: String) -> Bool { path.range(of: "^\(pattern)/?$", options: .regularExpression) != nil }

        // Services whose invitations also link to help pages and dial-in numbers need a path check as well.
        if on("zoom.us") || on("zoomgov.com") { return matches("/(j|w|s)/[0-9]+") || matches("/my/[^/]+") }
        if host == "meet.google.com" { return matches("/([a-z]{3}-[a-z]{4}-[a-z]{3}|lookup/[A-Za-z0-9_-]+)") }
        if host == "teams.microsoft.com" || host == "teams.live.com" || host == "teams.cloud.microsoft" {
            return matches("/l/meetup-join/.+") || matches("/meet/[^/]+")
        }
        if on("webex.com") {
            return matches("(/[^/]+)?/(meet|join)/[^/]+") || matches("(/[^/]+)*/j\\.php")
        }
        if host == "facetime.apple.com" { return matches("/join") }
        return ["whereby.com", "meet.jit.si"].contains(host) && matches("/.+")
    }

    private static func links(in text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
    }
}
