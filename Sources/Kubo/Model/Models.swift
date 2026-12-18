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

struct Project: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// Shown as its own tab next to the Kubo tab.
    var docked = false
    /// Index into `Palette.projectColors`; `nil` picks one from the id.
    var colorIndex: Int?
    /// SF Symbol chosen by the user; `nil` shows a folder.
    var icon: String?

    var symbol: String { icon ?? "folder" }

    /// The icons offered in the picker: line icons only, like the rest of the app.
    static let icons = [
        "briefcase", "person", "house", "folder", "laptopcomputer", "paintbrush",
        "chart.bar", "lightbulb", "book", "graduationcap", "bubble.left", "calendar",
        "cart", "banknote", "gift", "airplane", "car", "globe",
        "heart", "figure.run", "leaf", "pawprint", "fork.knife", "music.note",
        "camera", "gamecontroller", "hammer", "wrench.and.screwdriver", "star", "flag",
    ]
}

/// A web link on a task, with an optional name shown instead of the address.
struct WebLink: Codable, Hashable {
    var url: URL
    var name: String?

    init(_ url: URL, name: String? = nil) {
        self.url = url
        self.name = name
    }

    /// The name, or the address when it has none.
    var title: String { name.flatMap { $0.isEmpty ? nil : $0 } ?? url.absoluteString }
}

/// How often a task comes back once completed.
enum Repeat: String, Codable, CaseIterable, Identifiable {
    case daily, weekdays, weekly, monthly, yearly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .daily: String(localized: "Cada día")
        case .weekdays: String(localized: "De lunes a viernes")
        case .weekly: String(localized: "Cada semana")
        case .monthly: String(localized: "Cada mes")
        case .yearly: String(localized: "Cada año")
        }
    }

    /// The next day after `day` it falls on.
    func next(after day: Date) -> Date {
        let cal = Cal.cal
        switch self {
        case .daily: return Cal.add(days: 1, to: day)
        case .weekdays:
            var next = Cal.add(days: 1, to: day)
            while cal.isDateInWeekend(next) { next = Cal.add(days: 1, to: next) }
            return next
        case .weekly: return Cal.add(days: 7, to: day)
        case .monthly: return cal.date(byAdding: .month, value: 1, to: day) ?? day
        case .yearly: return cal.date(byAdding: .year, value: 1, to: day) ?? day
        }
    }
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
    /// What macOS heard in it, so Claude can read it. `nil` until transcribed; empty if nothing was heard.
    var transcript: String?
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
    var links: [WebLink] = []
    var files: [FileAttachment] = []
    var projectIDs: [UUID] = []
    var reminder: Reminder?
    /// Completing it adds the next one. Only meaningful when `day` is set.
    var repeats: Repeat?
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
