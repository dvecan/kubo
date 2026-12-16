import Foundation

enum Priority: Int, Codable, CaseIterable, Identifiable, Comparable {
    case none = 0, low, medium, high

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .none: String(localized: "Ninguna")
        case .low: String(localized: "Baja")
        case .medium: String(localized: "Media")
        case .high: String(localized: "Alta")
        }
    }

    /// Priority is shown with colour and with marks, so it never depends on colour alone.
    var marks: String { String(repeating: "!", count: rawValue) }

    static func < (a: Priority, b: Priority) -> Bool { a.rawValue < b.rawValue }
}

enum Space: String, Codable, CaseIterable, Identifiable {
    case work, personal

    var id: String { rawValue }
    var label: String { self == .work ? String(localized: "Trabajo") : String(localized: "Personal") }
    var symbol: String { self == .work ? "briefcase" : "person" }
}

struct Project: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var space: Space
    /// Shown as its own tab next to the Kubo tab.
    var docked = false
    /// Index into `Palette.projectColors`; `nil` picks one from the id.
    var colorIndex: Int?
    /// SF Symbol chosen by the user; `nil` uses the space's icon.
    var icon: String?

    var symbol: String { icon ?? space.symbol }

    /// The icons offered in the picker: line icons only, like the rest of the app.
    static let icons = [
        "briefcase", "person", "house", "folder", "laptopcomputer", "paintbrush",
        "chart.bar", "lightbulb", "book", "graduationcap", "bubble.left", "calendar",
        "cart", "banknote", "gift", "airplane", "car", "globe",
        "heart", "figure.run", "leaf", "pawprint", "fork.knife", "music.note",
        "camera", "gamecontroller", "hammer", "wrench.and.screwdriver", "star", "flag",
    ]
}

enum Reminder: Codable, Hashable {
    /// Minutes before the task's day and time.
    case before(minutes: Int)
    /// A fixed moment.
    case at(Date)
}

struct AudioNote: Codable, Hashable {
    var fileName: String
    var duration: TimeInterval
    /// Normalised levels (0…1) used to draw the waveform.
    var waveform: [Float] = []
}

/// A file copied into Kubo's folder, so it stays with the task even if the original moves.
struct FileAttachment: Codable, Hashable {
    /// Folder of its own, so two files with the same name never clash.
    var folder: String
    var name: String
}

struct TodoTask: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String = ""
    var priority: Priority = .none
    /// Start of the day the task belongs to. `nil` means "sin fecha".
    var day: Date?
    /// Minutes from midnight. Only meaningful when `day` is set.
    var timeMinutes: Int?
    var notes: String = ""
    var audio: AudioNote?
    var links: [URL] = []
    var files: [FileAttachment] = []
    var projectIDs: [UUID] = []
    var reminder: Reminder?
    var completedAt: Date?
    var createdAt = Date()

    var isDone: Bool { completedAt != nil }

    /// A web link typed by hand: "kubo.app/x" becomes "https://kubo.app/x". `nil` if it isn't one.
    static func link(from text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(" ") else { return nil }
        let full = t.contains("://") ? t : "https://" + t
        guard let url = URL(string: full), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host, host.contains(".") else { return nil }
        return url
    }

    /// The moment the task starts: its day plus its time (or 9:00 when it has no time).
    var dueDate: Date? {
        guard let day else { return nil }
        return Cal.date(day, minutes: timeMinutes ?? 9 * 60)
    }

    var reminderDate: Date? {
        switch reminder {
        case .before(let minutes)?:
            guard timeMinutes != nil else { return nil }
            return dueDate?.addingTimeInterval(-Double(minutes) * 60)
        case .at(let date)?:
            return date
        case nil:
            return nil
        }
    }
}
