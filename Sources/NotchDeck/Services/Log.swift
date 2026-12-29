import OSLog

/// Unified logging. View in Console.app (filter by subsystem `app.notchdeck.NotchDeck`) or with:
/// `/usr/bin/log stream --predicate 'subsystem == "app.notchdeck.NotchDeck"' --level debug`
/// (the full path matters in zsh, where `log` is a shell builtin)
enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "app.notchdeck.NotchDeck"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let notch = Logger(subsystem: subsystem, category: "notch")
    static let media = Logger(subsystem: subsystem, category: "media")
    static let camera = Logger(subsystem: subsystem, category: "camera")
    static let airdrop = Logger(subsystem: subsystem, category: "airdrop")
    static let system = Logger(subsystem: subsystem, category: "system")
    static let agents = Logger(subsystem: subsystem, category: "agents")
    static let updates = Logger(subsystem: subsystem, category: "updates")
}
