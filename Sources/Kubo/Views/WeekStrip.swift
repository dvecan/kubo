import SwiftUI

struct WeekStrip: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @Namespace private var selectionNS

    var body: some View {
        HStack(spacing: 0) {
            ZStack {
                days
                    .id(ui.weekStart)
                    .transition(weekTransition)
            }
            .clipped()
            Rectangle().fill(Palette.separator).frame(width: 0.5, height: 34).padding(.horizontal, 4)
            UndatedCell(priorities: priorities(store.tasks(for: .undated, done: false, ui: ui)),
                        selected: ui.selection == .undated, namespace: selectionNS) {
                withAnimation(Motion.snappy) { ui.selection = .undated }
            }
        }
    }

    private var days: some View {
        HStack(spacing: 0) {
            ForEach(Array(Cal.days(ofWeek: ui.weekStart).enumerated()), id: \.offset) { i, day in
                DayCell(letter: Cal.letters[i], day: day,
                        priorities: priorities(store.tasks(for: .day(day), done: false, ui: ui)),
                        selected: ui.selection == .day(day), namespace: selectionNS) {
                    withAnimation(Motion.snappy) { ui.selection = .day(day) }
                }
            }
        }
    }

    private var weekTransition: AnyTransition {
        guard !Motion.reduce else { return .opacity }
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
                Circle().fill(p.color).frame(width: 4, height: 4).transition(.scale.combined(with: .opacity))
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
    let letter: String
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
                Text(letter)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isToday ? Palette.today : Palette.textSecondary)
                Text("\(Cal.cal.component(.day, from: day))")
                    .font(.system(size: 16, weight: isToday || selected ? .semibold : .regular))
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
        if selected { return isToday ? .white : Palette.panel }
        if isToday { return Palette.today }
        return isPast ? Palette.textTertiary : Palette.textPrimary
    }

    private var accessibility: String {
        var text = isToday ? String(localized: "Hoy, \(Cal.weekdayLong(day))") : Cal.weekdayLong(day)
        if !priorities.isEmpty { text = String(localized: "\(text), con tareas") }
        return text
    }
}

private struct UndatedCell: View {
    let priorities: [Priority]
    let selected: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Text("s/f").font(.system(size: 12, weight: .medium)).foregroundStyle(Palette.textSecondary)
                Image(systemName: "tray")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(selected ? Palette.panel : Palette.textPrimary)
                    .frame(width: 32, height: 32)
                    .background {
                        if selected {
                            SelectionCircle(today: false, namespace: namespace)
                        } else if hovering {
                            Circle().fill(Palette.cardHover)
                        }
                    }
                Dots(priorities: priorities)
            }
            .frame(width: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .help("Sin fecha")
        .accessibilityLabel("Tareas sin fecha")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
