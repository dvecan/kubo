import Foundation

/// The app was called Weekly before. On the first launch as Kubo, its data folder, file
/// names and settings move over once, so nothing is lost.
enum OldName {
    static func moveData() {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let old = base.appendingPathComponent("Weekly", isDirectory: true)
        let new = base.appendingPathComponent("Kubo", isDirectory: true)
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        do {
            try fm.moveItem(at: old, to: new)
        } catch {
            NSLog("Kubo: could not move the Weekly data folder: \(error)")
            return
        }
        // weekly.json, weekly-unreadable-….json and Backups/weekly-<date>.json.
        for folder in [new, new.appendingPathComponent("Backups")] {
            let files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.lastPathComponent.hasPrefix("weekly") {
                let name = "kubo" + file.lastPathComponent.dropFirst("weekly".count)
                try? fm.moveItem(at: file, to: folder.appendingPathComponent(name))
            }
        }
        // Tab position and appearance. The login item is left out: it pointed at Weekly.app,
        // so Kubo registers itself again on its first launch.
        let defaults = UserDefaults.standard
        for (key, value) in defaults.persistentDomain(forName: "io.github.dvecan.weekly") ?? [:] where key != "loginItem.configured" {
            defaults.set(value, forKey: key)
        }
    }
}
