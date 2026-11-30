import AppKit
import IOKit.pwr_mgt

@MainActor
final class QuickActions: ObservableObject {
    @Published private(set) var keepAwake = false
    @Published private(set) var darkMode = QuickActions.systemDarkMode

    private var assertionID: IOPMAssertionID = 0
    private var themeObserver: NSObjectProtocol?

    nonisolated static var systemDarkMode: Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    init() {
        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.darkMode = QuickActions.systemDarkMode }
        }
    }

    /// Prevents the display from sleeping while on.
    func toggleKeepAwake() {
        if keepAwake {
            releaseKeepAwake()
        } else {
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "NotchDeck Keep Awake" as CFString,
                &assertionID
            )
            keepAwake = result == kIOReturnSuccess
            if !keepAwake { Log.system.error("Keep Awake assertion failed: \(result, privacy: .public)") }
        }
    }

    /// Drops the display-sleep assertion. Also called when the app quits.
    func releaseKeepAwake() {
        guard keepAwake || assertionID != 0 else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
        keepAwake = false
    }

    /// Uses System Events, so macOS asks once for Automation permission.
    func toggleDarkMode() {
        darkMode.toggle()
        AppleScript.runDetached(
            "tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode"
        )
    }

    func takeScreenshot() {
        open(bundleID: "com.apple.screenshot.launcher")
    }

    func missionControl() {
        open(bundleID: "com.apple.exposelauncher")
    }

    func sleepDisplay() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        do {
            try process.run()
        } catch {
            Log.system.error("Display sleep failed: \(error.localizedDescription, privacy: .public)")
            NSSound.beep()
        }
    }

    /// Locks immediately via the login framework (a private API, so this build is for direct
    /// distribution, not the Mac App Store). Falls back to sleeping the display, which locks when
    /// "Require password immediately" is set.
    func lockScreen() {
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_NOW),
            let symbol = dlsym(handle, "SACLockScreenImmediate")
        {
            typealias LockFunction = @convention(c) () -> Int32
            let status = unsafeBitCast(symbol, to: LockFunction.self)()
            if status != 0 { Log.system.error("Lock screen returned \(status, privacy: .public)") }
        } else {
            Log.system.notice("Lock screen API unavailable; sleeping the display instead")
            sleepDisplay()
        }
    }

    private func open(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            NSSound.beep()
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
