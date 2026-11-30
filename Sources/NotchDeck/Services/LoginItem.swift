import Foundation
import ServiceManagement

enum LoginItem {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// Registers or unregisters NotchDeck as a login item. Returns whether the change took effect.
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            Log.app.info("Launch at login \(enabled ? "enabled" : "disabled", privacy: .public)")
            return true
        } catch {
            Log.app.error("Could not update login item: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
