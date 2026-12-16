import Foundation

/// Calendar helpers. Weeks run Monday to Sunday (ISO 8601) and labels are in Spanish.
enum Cal {
    /// Dates in the same language as the texts: each translation says which one it is.
    static let locale = Locale(identifier: String(localized: "locale.id", defaultValue: "es"))

    static let cal: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.locale = locale
        c.timeZone = .autoupdatingCurrent
        c.firstWeekday = 2
        return c
    }()

    static let letters = String(localized: "L M X J V S D").split(separator: " ").map(String.init)

    static var today: Date { cal.startOfDay(for: Date()) }

    static func startOfWeek(_ date: Date) -> Date {
        cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
    }

    static func days(ofWeek start: Date) -> [Date] {
        (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    static func add(days: Int, to date: Date) -> Date {
        cal.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func weekNumber(_ date: Date) -> Int { cal.component(.weekOfYear, from: date) }

    static func isPast(_ day: Date) -> Bool { day < today }

    private static func formatter(_ template: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate(template)
        return f
    }

    private static let dayMonthShort = formatter("d MMM")
    private static let monthName = { let f = DateFormatter(); f.locale = locale; f.dateFormat = "LLLL"; return f }()
    private static let weekdayLong = { let f = DateFormatter(); f.locale = locale; f.dateFormat = "EEEE d"; return f }()
    private static let weekdayShort = { let f = DateFormatter(); f.locale = locale; f.dateFormat = "EEE d"; return f }()

    /// "diciembre 2026", like the week title.
    /// ("diciembre", "2026"), like `weekTitle`.
    static func monthTitleParts(_ date: Date) -> (range: String, year: String) {
        (monthName.string(from: date), String(cal.component(.year, from: date)))
    }

    /// First day of the month of `date`.
    static func firstOfMonth(_ date: Date) -> Date {
        cal.date(from: cal.dateComponents([.year, .month], from: date))!
    }

    static func monthTitle(_ date: Date) -> String { "\(monthName.string(from: date)) \(cal.component(.year, from: date))" }

    /// ("14 – 20 diciembre", "2026"), or ("28 dic – 3 ene", "2027") when the week spans two months.
    /// The year is the one most of the week falls in.
    static func weekTitle(weekStart: Date) -> (range: String, year: String) {
        let end = add(days: 6, to: weekStart)
        let year = String(cal.component(.year, from: add(days: 3, to: weekStart)))
        if cal.component(.month, from: weekStart) == cal.component(.month, from: end) {
            let days = "\(cal.component(.day, from: weekStart)) – \(cal.component(.day, from: end))"
            return ("\(days) \(monthName.string(from: end))", year)
        }
        let short = { dayMonthShort.string(from: $0).replacingOccurrences(of: ".", with: "") }
        return ("\(short(weekStart)) – \(short(end))", year)
    }

    private static let fullDate = formatter("EEEEdMMMM")
    private static let fullDateYear = formatter("EEEEdMMMMy")

    /// "Hoy", "Ayer", "Lunes 14 de diciembre", with the year when it is not this one.
    static func pastDay(_ day: Date) -> String {
        if day == today { return String(localized: "Hoy") }
        if day == add(days: -1, to: today) { return String(localized: "Ayer") }
        let sameYear = cal.component(.year, from: day) == cal.component(.year, from: today)
        let text = (sameYear ? fullDate : fullDateYear).string(from: day)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "23 dic"
    static func dayMonth(_ date: Date) -> String { dayMonthShort.string(from: date).replacingOccurrences(of: ".", with: "") }

    /// "miércoles 16"
    static func weekdayLong(_ date: Date) -> String { weekdayLong.string(from: date) }

    /// "vie 18"
    static func weekdayShort(_ date: Date) -> String { weekdayShort.string(from: date).replacingOccurrences(of: ".", with: "") }

    /// "10:00"
    static func time(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    static func time(of date: Date) -> String {
        let c = cal.dateComponents([.hour, .minute], from: date)
        return time((c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    /// "hoy", "mañana", "el viernes 18"
    static func relativeDay(_ date: Date) -> String {
        let day = cal.startOfDay(for: date)
        if day == today { return String(localized: "hoy") }
        if day == add(days: 1, to: today) { return String(localized: "mañana") }
        return String(localized: "el \(weekdayLong(day))")
    }

    static func minutes(of date: Date) -> Int {
        let c = cal.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    /// The day at that time of day. Sets the clock time instead of adding minutes to midnight,
    /// so it stays right on the days the clocks change.
    static func date(_ day: Date, minutes: Int) -> Date {
        cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: cal.startOfDay(for: day)) ?? day
    }

    /// The start of the calendar day a saved day belongs to, in the current time zone.
    /// Saved days are midnights of the zone they were made in; noon of that day falls on
    /// the same date in any zone less than 12 hours away.
    static func normalizedDay(_ saved: Date) -> Date {
        cal.startOfDay(for: saved.addingTimeInterval(12 * 3600))
    }
}
