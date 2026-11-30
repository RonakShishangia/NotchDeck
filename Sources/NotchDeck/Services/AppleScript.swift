import Foundation

struct ScriptError: Error {
    let code: Int
    let message: String

    /// -1743: the user has not allowed NotchDeck to control the target app (Automation privacy).
    var isNotAuthorized: Bool { code == -1743 }
}

/// Runs AppleScript on one serial background queue so the UI never waits on Apple Events.
enum AppleScript {
    static let queue = DispatchQueue(label: "app.notchdeck.applescript", qos: .userInitiated)

    private static var cache: [String: NSAppleScript] = [:]

    /// Call only from `queue`.
    static func run(_ source: String, cache shouldCache: Bool = true) -> Result<NSAppleEventDescriptor, ScriptError> {
        dispatchPrecondition(condition: .onQueue(queue))

        let script: NSAppleScript
        if let cached = cache[source] {
            script = cached
        } else {
            guard let compiled = NSAppleScript(source: source) else {
                return .failure(ScriptError(code: -1, message: "Could not create script"))
            }
            script = compiled
            if shouldCache { cache[source] = compiled }
        }

        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? -1
            let message = (error[NSAppleScript.errorMessage] as? String) ?? "AppleScript error"
            Log.media.debug("AppleScript failed with \(code, privacy: .public)")
            return .failure(ScriptError(code: code, message: message))
        }
        return .success(result)
    }

    static func runDetached(_ source: String, cache shouldCache: Bool = true) {
        queue.async { _ = run(source, cache: shouldCache) }
    }
}

extension NSAppleEventDescriptor {
    /// 1-based list access that returns nil instead of trapping.
    func item(_ index: Int) -> NSAppleEventDescriptor? {
        guard index >= 1, index <= numberOfItems else { return nil }
        return atIndex(index)
    }
}
