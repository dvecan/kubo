import AppKit

/// The language of the app, chosen in the "…" menu. macOS reads it at launch, so Kubo restarts to apply it.
enum AppLanguage {
    /// `nil`: the language of macOS. Names are written in their own language, so anyone can find theirs.
    static let options: [(code: String?, name: String)] = [
        (nil, String(localized: "El del sistema")), ("es", "Español"), ("ca", "Català"), ("en", "English"),
    ]

    /// Only the app's own setting: `UserDefaults.standard` would also return the system's list.
    static var current: String? {
        let own = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        return (own?["AppleLanguages"] as? [String])?.first
    }

    static func set(_ code: String?) {
        guard code != current.map({ String($0.prefix(2)) }) else { return }
        if let code { UserDefaults.standard.set([code], forKey: "AppleLanguages") }
        else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        UserDefaults.standard.synchronize()
        relaunch()
    }

    /// Opens a new copy once this one has quit.
    private static func relaunch() {
        let path = Bundle.main.bundlePath
        guard path.hasSuffix(".app") else { return NSApp.terminate(nil) }  // `swift run`: nothing to reopen
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done; open \"$0\"", path]
        try? task.run()
        NSApp.terminate(nil)
    }
}
