import Foundation
import ServiceManagement

/// Opens Kubo when the user logs in, so it is there (collapsed) after the Mac starts.
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Kubo: could not change login item: \(error)")
        }
    }

    /// Turns it on the first time the app runs from an Applications folder.
    /// After that the user's choice in the ⋯ menu is kept.
    static func enableOnFirstLaunch() {
        let key = "loginItem.configured"
        guard !UserDefaults.standard.bool(forKey: key), Bundle.main.bundlePath.contains("/Applications/") else { return }
        set(true)
        UserDefaults.standard.set(true, forKey: key)
    }
}
