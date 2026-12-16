import SwiftUI

/// The magnifying glass of the header, opened into a field.
struct SearchField: View {
    @EnvironmentObject private var ui: UIState
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.textSecondary)
                .accessibilityHidden(true)
            TextField("Buscar tareas", text: Binding(get: { ui.search ?? "" }, set: { ui.search = $0 }))
                .textFieldStyle(.plain)
                .font(.wBody)
                .foregroundStyle(Palette.textPrimary)
                .focused($focused)
                .accessibilityLabel("Buscar tareas")
            Button {
                withAnimation(Motion.snappy) { ui.search = nil }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 14))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Palette.textSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .help("Cerrar búsqueda")
            .accessibilityLabel("Cerrar búsqueda")
        }
        .padding(.leading, 10)
        .padding(.trailing, 3)
        .frame(height: 30)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(Palette.control))
        .onAppear { focused = true }
        // An empty search closes as soon as the field loses focus.
        .onChange(of: focused) { _, now in
            if !now, ui.search?.isEmpty == true { withAnimation(Motion.snappy) { ui.search = nil } }
        }
    }
}

/// Every task that matches, pending first and by day, then the completed ones.
struct SearchResults: View {
    let query: String
    @EnvironmentObject private var store: Store

    var body: some View {
        let groups = grouped(store.search(query))
        ZStack(alignment: .top) {
            if groups.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(Palette.textTertiary)
                        .padding(.bottom, 4)
                    Text("Sin resultados")
                        .font(.system(size: 14 * Font.textScale, weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 40)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(groups, id: \.title) { group in
                            VStack(alignment: .leading, spacing: 10) {
                                Text(group.title)
                                    .font(.system(size: 13 * Font.textScale, weight: .semibold))
                                    .foregroundStyle(Palette.textSecondary)
                                    .padding(.horizontal, 4)
                                    .accessibilityAddTraits(.isHeader)
                                ForEach(group.tasks) { TaskRow(task: $0) }
                            }
                        }
                    }
                    .padding(.bottom, 4)
                }
                .scrollIndicators(.never)
                .fadingBottomEdge()
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(Motion.spring, value: groups.flatMap { $0.tasks.map(\.id) })
    }

    private func grouped(_ tasks: [TodoTask]) -> [(title: String, tasks: [TodoTask])] {
        var out: [(title: String, tasks: [TodoTask])] = []
        for task in tasks {
            let title: String
            if task.isDone { title = String(localized: "Completadas") }
            else if let day = task.day { title = Cal.pastDay(day) }
            else { title = String(localized: "Sin fecha") }
            if out.last?.title == title { out[out.count - 1].tasks.append(task) } else { out.append((title, [task])) }
        }
        return out
    }
}
