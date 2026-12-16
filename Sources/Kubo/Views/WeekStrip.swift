import SwiftUI

struct WeekStrip: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @Namespace private var selectionNS

    var body: some View {
        // Undated tasks live in the tray button of the header.
        // The week is one row of its month: the month opens around it, the other weeks fading in above and below,
        // instead of one view sliding away for another. Moving to another month slides the whole page.
        let first = Cal.firstOfMonth(ui.focusDay)
        ZStack {
            VStack(spacing: 6) {
                letters
                ForEach(ui.monthView ? weeks(of: first) : [ui.weekStart], id: \.self) { start in
                    week(start, month: ui.monthView ? first : nil)
                        .transition(rowTransition)
                }
            }
            .id(first)
            .transition(weekTransition)
        }
        .clipped()
    }

    /// Once on top; today's letter stands out while its week is shown.
    private var letters: some View {
        let todayColumn = !ui.monthView && Cal.startOfWeek(Cal.today) == ui.weekStart
            ? Cal.cal.dateComponents([.day], from: ui.weekStart, to: Cal.today).day : nil
        return HStack(spacing: 0) {
            ForEach(Cal.letters.indices, id: \.self) { i in
                Text(Cal.letters[i])
                    .font(.system(size: 12 * Font.textScale, weight: .medium))
                    .foregroundStyle(i == todayColumn ? Palette.today : Palette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
        }
    }

    /// The weeks that cover the month.
    private func weeks(of first: Date) -> [Date] {
        let next = Cal.cal.date(byAdding: .month, value: 1, to: first)!
        let count = (Cal.cal.dateComponents([.day], from: Cal.startOfWeek(first), to: next).day! + 6) / 7
        return (0..<count).map { Cal.add(days: 7 * $0, to: Cal.startOfWeek(first)) }
    }

    /// In the month, days of other months fade out but keep their place, so the row does not jump.
    private func week(_ start: Date, month: Date?) -> some View {
        HStack(spacing: 0) {
            ForEach(Cal.days(ofWeek: start), id: \.self) { day in
                let shown = month.map { Cal.cal.isDate(day, equalTo: $0, toGranularity: .month) } ?? true
                cell(day)
                    .opacity(shown ? 1 : 0)
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown)
            }
        }
    }

    private func cell(_ day: Date) -> some View {
        DayCell(day: day,
                priorities: priorities(store.tasks(for: .day(day), done: false, ui: ui)),
                selected: ui.selection == .day(day), namespace: selectionNS) {
            withAnimation(Motion.snappy) {
                ui.selection = .day(day)
                ui.weekStart = Cal.startOfWeek(day)  // back in the week view, the week of the day picked
            }
        }
    }

    /// Weeks coming and going as the month opens or closes; a week replacing another slides like a page.
    private var rowTransition: AnyTransition {
        ui.weekDirection == 0 || Motion.reduce ? .opacity : weekTransition
    }

    private var weekTransition: AnyTransition {
        guard !Motion.reduce, ui.weekDirection != 0 else { return .opacity }
        let forward = ui.weekDirection > 0
        return .asymmetric(
            insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    /// One dot per priority present, highest first.
    private func priorities(_ tasks: [TodoTask]) -> [Priority] {
        Array(Set(tasks.map(\.priority))).sorted(by: >).prefix(3).map { $0 }
    }
}

private struct Dots: View {
    let priorities: [Priority]
    var body: some View {
        HStack(spacing: 3) {
            ForEach(priorities, id: \.self) { p in
                Circle().fill(p.color).frame(width: 4, height: 4).transition(.scale(scale: 0.5).combined(with: .opacity))
            }
        }
        .frame(height: 4)
        .animation(Motion.snappy, value: priorities)
    }
}

/// The circle behind the selected day slides from one day to the next.
private struct SelectionCircle: View {
    let today: Bool
    let namespace: Namespace.ID
    var body: some View {
        Circle()
            .fill(today ? Palette.today : Palette.textPrimary)
            .matchedGeometryEffect(id: "selected-day", in: namespace)
    }
}

private struct DayCell: View {
    let day: Date
    let priorities: [Priority]
    let selected: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    private var isToday: Bool { day == Cal.today }
    private var isPast: Bool { Cal.isPast(day) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Text("\(Cal.cal.component(.day, from: day))")
                    .font(.system(size: 16 * Font.textScale, weight: isToday || selected ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(numberColor)
                    .frame(width: 32, height: 32)
                    .background {
                        if selected {
                            SelectionCircle(today: isToday, namespace: namespace)
                        } else if hovering {
                            Circle().fill(Palette.cardHover)
                        }
                    }
                Dots(priorities: priorities)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .accessibilityLabel(accessibility)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var numberColor: Color {
        if selected { return isToday ? Palette.onToday : Palette.panel }
        if isToday { return Palette.today }
        return isPast ? Palette.textTertiary : Palette.textPrimary
    }

    private var accessibility: String {
        var text = isToday ? String(localized: "Hoy, \(Cal.weekdayLong(day))") : Cal.weekdayLong(day)
        if !priorities.isEmpty { text = String(localized: "\(text), con tareas") }
        return text
    }
}

/// A month to pick a day from, drawn like the week strip: today in the accent colour, the chosen day
/// in a filled circle. Days before `from`, if given, cannot be picked.
struct MonthCalendar: View {
    let selected: Date?
    var from: Date? = nil
    let pick: (Date) -> Void
    /// First day of the month shown.
    @State private var month: Date

    init(selected: Date?, from: Date? = nil, pick: @escaping (Date) -> Void) {
        self.selected = selected
        self.from = from
        self.pick = pick
        _month = State(initialValue: Self.firstOfMonth(selected ?? from ?? Cal.today))
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 2) {
                Text(Cal.monthTitle(month))
                    .font(.wHeadline)
                    .padding(.leading, 4)
                    .foregroundStyle(Palette.textPrimary)
                    .contentTransition(.opacity)
                Spacer()
                IconButton(symbol: "chevron.left", label: "Mes anterior") { shift(-1) }
                    .disabled(from.map { month <= Self.firstOfMonth($0) } ?? false)
                IconButton(symbol: "chevron.right", label: "Mes siguiente") { shift(1) }
            }
            HStack(spacing: 0) {
                ForEach(Cal.letters.indices, id: \.self) { i in
                    Text(Cal.letters[i])
                        .font(.system(size: 12 * Font.textScale, weight: .medium))
                        .foregroundStyle(Palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 6) {
                ForEach(days, id: \.self) { day in
                    if Cal.cal.isDate(day, equalTo: month, toGranularity: .month) {
                        MonthDay(day: day, selected: day == selected, enabled: from.map { day >= $0 } ?? true) { pick(day) }
                    } else {
                        Color.clear.frame(height: 36)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.card))
    }

    /// Whole weeks, Monday first, that cover the month.
    private var days: [Date] {
        let start = Cal.startOfWeek(month)
        let next = Cal.cal.date(byAdding: .month, value: 1, to: month)!
        let count = (Cal.cal.dateComponents([.day], from: start, to: next).day! + 6) / 7 * 7
        return (0..<count).map { Cal.add(days: $0, to: start) }
    }

    private func shift(_ months: Int) {
        withAnimation(Motion.snappy) { month = Cal.cal.date(byAdding: .month, value: months, to: month)! }
    }

    private static func firstOfMonth(_ date: Date) -> Date {
        Cal.cal.date(from: Cal.cal.dateComponents([.year, .month], from: date))!
    }
}

private struct MonthDay: View {
    let day: Date
    let selected: Bool
    let enabled: Bool
    let action: () -> Void
    @State private var hovering = false

    private var isToday: Bool { day == Cal.today }

    var body: some View {
        Button(action: action) {
            Text("\(Cal.cal.component(.day, from: day))")
                .font(.system(size: 16 * Font.textScale, weight: isToday || selected ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(color)
                .frame(width: 36, height: 36)
                .background {
                    if selected {
                        Circle().fill(Palette.accent)
                    } else if hovering && enabled {
                        Circle().fill(Palette.cardHover)
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .disabled(!enabled)
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .accessibilityLabel(isToday ? String(localized: "Hoy, \(Cal.weekdayLong(day))") : Cal.weekdayLong(day))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var color: Color {
        if selected { return Palette.onAccent }
        if !enabled { return Palette.textTertiary.opacity(0.45) }
        return isToday ? Palette.today : Palette.textPrimary
    }
}
