import SwiftUI

/// Every completed task, searchable, by the day it was completed and then by project.
struct CompletedHistoryView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let days = store.completedByDay(matching: query)
        VStack(spacing: 20) {
            HStack {
                IconButton(symbol: "chevron.left", label: "Volver") {
                    withAnimation(Motion.spring) { ui.showHistory = false }
                }
                Text("Completadas")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.textSecondary)
                TextField("Buscar en completadas", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.textTertiary)
                            .frame(width: 24, height: 24).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Borrar búsqueda")
                }
            }
            .font(.wBody)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline))

            if days.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: query.isEmpty ? "checkmark.circle" : "magnifyingglass")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(Palette.textTertiary)
                        .padding(.bottom, 4)
                    Text(query.isEmpty ? String(localized: "Nada completado todavía") : String(localized: "Nada coincide con «\(query)»"))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 40)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 26) {
                        ForEach(days, id: \.day) { day in
                            VStack(alignment: .leading, spacing: 14) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text(Cal.pastDay(day.day))
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(Palette.textPrimary)
                                    Spacer()
                                    Text(day.tasks.count == 1 ? String(localized: "1 tarea") : String(localized: "\(day.tasks.count) tareas"))
                                        .font(.wCaption)
                                        .monospacedDigit()
                                        .foregroundStyle(Palette.textSecondary)
                                }
                                .padding(.horizontal, 4)
                                .accessibilityAddTraits(.isHeader)

                                ForEach(store.byProject(day.tasks), id: \.id) { group in
                                    VStack(spacing: 10) {
                                        HStack(spacing: 6) {
                                            ProjectIcon(project: group.project)
                                            Text(group.project?.name ?? String(localized: "Sin proyecto"))
                                                .font(.system(size: 13, weight: .semibold))
                                                .lineLimit(1)
                                            Spacer()
                                        }
                                        .foregroundStyle(Palette.textSecondary)
                                        .padding(.horizontal, 4)
                                        ForEach(group.tasks) { TaskRow(task: $0) }
                                    }
                                }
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
        .animation(Motion.spring, value: days.flatMap { $0.tasks.map(\.id) })
        .onAppear { searchFocused = true }
    }
}
