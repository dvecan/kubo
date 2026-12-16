import SwiftUI

/// Every completed task, searchable, by the day it was completed and then by project.
struct CompletedHistoryView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @EnvironmentObject private var layout: PanelLayout
    /// The project being renamed in place of its group's header, as in the other lists.
    @State private var editingProject: Project?
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        let days = store.completedByDay(matching: query, ui: ui)
        VStack(spacing: 20) {
            HStack {
                IconButton(symbol: "chevron.left", label: "Volver") {
                    withAnimation(Motion.spring) { ui.showHistory = false }
                }
                Text("Completadas")
                    .font(.system(size: 18 * Font.textScale, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                // As in the other lists: a project's panel is already filtered by its project.
                if layout.project == nil {
                    SpaceToggles()
                    FilterButton()
                }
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
                        .font(.system(size: 14 * Font.textScale, weight: .semibold))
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
                                        .font(.system(size: 16 * Font.textScale, weight: .semibold))
                                        .foregroundStyle(Palette.textPrimary)
                                    Spacer()
                                    Text(day.tasks.count == 1 ? String(localized: "1 tarea") : String(localized: "\(day.tasks.count) tareas"))
                                        .font(.wCaption)
                                        .monospacedDigit()
                                        .foregroundStyle(Palette.textSecondary)
                                }
                                .padding(.horizontal, 4)
                                .accessibilityAddTraits(.isHeader)

                                ForEach(store.byProject(day.tasks, preferring: ui.projectFilter), id: \.id) { group in
                                    // Folded with the same project in the other lists.
                                    let folded = layout.project == nil && ui.collapsed.contains(group.id)
                                    VStack(spacing: 10) {
                                        if layout.project != nil {
                                        } else if let project = group.project, editingProject?.id == project.id {
                                            ProjectEditorCard(project: Binding(get: { editingProject ?? project }, set: { if editingProject != nil { editingProject = $0 } }),
                                                              confirmTitle: "Guardar") {
                                                withAnimation(Motion.snappy) { editingProject = nil }
                                            } confirm: {
                                                if let editingProject { store.updateProject(editingProject) }
                                                withAnimation(Motion.snappy) { editingProject = nil }
                                            }
                                        } else {
                                            GroupHeader(name: group.project?.name ?? String(localized: "Sin proyecto"), icon: ProjectIcon(project: group.project),
                                                        count: group.tasks.count, folded: folded,
                                                        accessory: group.project.map { AnyView(PinButton(project: $0)) },
                                                        rename: group.project.map { project in { withAnimation(Motion.snappy) { editingProject = project } } }) {
                                                withAnimation(Motion.spring) {
                                                    if folded { ui.collapsed.remove(group.id) } else { ui.collapsed.insert(group.id) }
                                                }
                                            }
                                        }
                                        if !folded { ForEach(group.tasks) { TaskRow(task: $0) } }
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
