import SwiftUI

/// Searchable project filter. Scales to dozens of projects across both spaces.
struct ProjectPicker: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @State private var query = ""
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

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(spaces) { space in
                        let list = filtered.filter { $0.space == space }
                        if !list.isEmpty { section(space.label, list) }
                    }
                    if filtered.isEmpty {
                        Text("No hay proyectos con «\(query)»")
                            .font(.wCaption)
                            .foregroundStyle(Palette.textSecondary)
                            .padding(.vertical, 8)
                    }
                    if !query.trimmingCharacters(in: .whitespaces).isEmpty && !exactMatch {
                        Divider().padding(.vertical, 4)
                        ForEach(spaces) { space in
                            Button {
                                let p = store.addProject(name: query, space: space)
                                ui.projectFilter.insert(p.id)
                                query = ""
                            } label: {
                                Label(String(localized: "Crear «\(query)» en \(space.label)"), systemImage: "plus")
                                    .font(.wBody)
                                    .foregroundStyle(Palette.accentText)
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxHeight: 320)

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

    /// Only the selected space, or both when the filter is "Todo".
    private var spaces: [Space] { ui.space.map { [$0] } ?? Space.allCases }

    private var filtered: [Project] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return store.projects
            .filter { spaces.contains($0.space) }
            .filter { q.isEmpty || $0.name.localizedStandardContains(q) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var exactMatch: Bool {
        store.projects.contains { $0.name.localizedCaseInsensitiveCompare(query.trimmingCharacters(in: .whitespaces)) == .orderedSame }
    }

    private func heading(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.wCaptionStrong)
            .foregroundStyle(Palette.textSecondary)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }

    @ViewBuilder
    private func section(_ title: String, _ projects: [Project]) -> some View {
        heading(title)
        ForEach(projects) { project in
            ProjectPickerRow(project: project,
                             selected: ui.projectFilter.contains(project.id),
                             count: store.pendingCount(project: project.id)) {
                if ui.projectFilter.contains(project.id) {
                    ui.projectFilter.remove(project.id)
                } else {
                    ui.projectFilter.insert(project.id)
                }
            }
        }
    }
}

struct ProjectPickerRow: View {
    let project: Project
    let selected: Bool
    let count: Int
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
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
        }
        .padding(.horizontal, 6)
        .frame(minHeight: 28)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Palette.cardHover : .clear))
        .onHover { hovering = $0 }
    }
}
