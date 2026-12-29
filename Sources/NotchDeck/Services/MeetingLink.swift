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
        let path = url.path
        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }

        // Services whose invitations also link to help pages and dial-in numbers need a path check as well.
        if on("zoom.us") || on("zoomgov.com") {
            return ["/j/", "/my/", "/w/", "/s/"].contains { path.hasPrefix($0) }
        }
        if host == "meet.google.com" {
            return path.range(of: #"^/([a-z]{3}-[a-z]{4}-[a-z]{3}|lookup/.+)$"#, options: .regularExpression) != nil
        }
        if host == "teams.microsoft.com" || host == "teams.live.com" || host == "teams.cloud.microsoft" {
            return path.hasPrefix("/l/meetup-join/") || path.hasPrefix("/meet/")
        }
        if on("webex.com") {
            return path.contains("/j.php") || path.contains("/meet/") || path.contains("/join/")
        }
        if host == "facetime.apple.com" { return path.hasPrefix("/join") }
        return ["whereby.com", "meet.jit.si"].contains(host) && path.count > 1
    }

    private static func links(in text: String) -> [URL] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
    }
}
