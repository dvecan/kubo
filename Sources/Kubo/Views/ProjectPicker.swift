import SwiftUI

/// Searchable project filter. Scales to dozens of projects.
struct ProjectPicker: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @State private var query = ""
    @State private var editing: Project?
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.textSecondary)
                TextField("Buscar proyecto", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
            }
            .font(.wBody)
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8).fill(Palette.card))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.hairline))

            if let draft = editing {
                // In place of the list, so the popover grows to show the whole editor.
                // As in Gestionar proyectos. Not Binding($editing)!: the card is still read after it is nil.
                ProjectEditorCard(project: Binding(get: { editing ?? draft }, set: { if editing != nil { editing = $0 } }),
                                  confirmTitle: "Guardar") {
                    withAnimation(Motion.snappy) { editing = nil }
                } confirm: {
                    if let editing { store.updateProject(editing) }
                    withAnimation(Motion.snappy) { editing = nil }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(filtered) { project in row(project) }
                        if filtered.isEmpty {
                            Text("No hay proyectos con «\(query)»")
                                .font(.wCaption)
                                .foregroundStyle(Palette.textSecondary)
                                .padding(.vertical, 8)
                        }
                        if !query.trimmingCharacters(in: .whitespaces).isEmpty && !exactMatch {
                            Divider().padding(.vertical, 4)
                            Button {
                                let p = store.addProject(name: query)
                                ui.projectFilter.insert(p.id)
                                query = ""
                            } label: {
                                Label(String(localized: "Crear «\(query)»"), systemImage: "plus")
                                    .font(.wBody)
                                    .foregroundStyle(Palette.accentText)
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }

            HStack {
                Text(ui.projectFilter.isEmpty ? String(localized: "Mostrando todo") : String(localized: "Filtro activo"))
                    .font(.wCaption)
                    .foregroundStyle(Palette.textSecondary)
                Spacer()
                Button { ui.projectFilter = [] } label: {
                    Text("Limpiar").frame(minHeight: 24).padding(.horizontal, 4).contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .font(.wCaptionStrong)
                    .foregroundStyle(Palette.accentText)
                    .disabled(ui.projectFilter.isEmpty)
            }
        }
        .padding(12)
        .frame(width: 300)
        .background(Palette.panel)
        .onAppear { searchFocused = true }
    }

    private var filtered: [Project] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return store.projects
            .filter { q.isEmpty || $0.name.localizedStandardContains(q) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var exactMatch: Bool {
        store.projects.contains { $0.name.localizedCaseInsensitiveCompare(query.trimmingCharacters(in: .whitespaces)) == .orderedSame }
    }

    private func row(_ project: Project) -> some View {
        ProjectPickerRow(project: project,
                         selected: ui.projectFilter.contains(project.id),
                         count: store.pendingCount(project: project.id),
                         edit: { withAnimation(Motion.snappy) { editing = project } }) {
            if ui.projectFilter.contains(project.id) {
                ui.projectFilter.remove(project.id)
            } else {
                ui.projectFilter.insert(project.id)
            }
        }
    }
}

struct ProjectPickerRow: View {
    let project: Project
    let selected: Bool
    let count: Int
    let edit: () -> Void
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 2) {
            Button(action: toggle) {
                HStack(spacing: 8) {
                    Image(systemName: selected ? "checkmark.square.fill" : "square")
                        .foregroundStyle(selected ? Palette.accentText : Palette.textSecondary)
                    ProjectIcon(project: project)
                    Text(project.name).foregroundStyle(Palette.textPrimary).lineLimit(1)
                    Spacer()
                    if count > 0 {
                        Text("\(count)").foregroundStyle(Palette.textSecondary).monospacedDigit()
                    }
                }
                .font(.wBody)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            IconButton(symbol: "pencil", label: "Editar \(project.name)", action: edit)
        }
        .padding(.leading, 6)
        .frame(minHeight: 28)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Palette.cardHover : .clear))
        .onHover { hovering = $0 }
    }
}
