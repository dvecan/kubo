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
                    let docked = filtered.filter(\.docked)
                    if !docked.isEmpty && query.isEmpty {
                        section(String(localized: "En el borde"), docked)
                    }
                    ForEach(spaces) { space in
                        let list = filtered.filter { $0.space == space && (!query.isEmpty || !$0.docked) }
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
                Button("Limpiar") { ui.projectFilter = [] }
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
            } pin: {
                store.toggleDocked(project.id)
            }
        }
    }
}

struct ProjectPickerRow: View {
    let project: Project
    let selected: Bool
    let count: Int
    let toggle: () -> Void
    /// Takes the project out to the screen edge as its own tab, or back.
    let pin: () -> Void
    @EnvironmentObject private var store: Store
    @State private var hovering = false
    @State private var styling = false
    @State private var styleHover = false

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggle) {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .foregroundStyle(selected ? Palette.accentText : Palette.textSecondary)
                    .font(.wBody)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)

            // The icon opens the colour and icon picker.
            Button { styling = true } label: {
                ProjectIcon(project: project, size: 13)
                    .frame(width: 22, height: 22)
                    .background(RoundedRectangle(cornerRadius: 5).fill(styleHover ? Palette.cardHover : .clear))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { styleHover = $0 }
            .help(String(localized: "Cambiar color e icono"))
            .accessibilityLabel(String(localized: "Cambiar color e icono de \(project.name)"))
            .popover(isPresented: $styling, arrowEdge: .trailing) {
                ProjectStylePicker(project: project).environmentObject(store)
            }

            Button(action: toggle) {
                HStack(spacing: 8) {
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

            Button(action: pin) {
                Image(systemName: project.docked ? "pin.fill" : "pin")
                    .font(.system(size: 11))
                    .foregroundStyle(project.docked ? Palette.accentText : Palette.textSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(project.docked ? String(localized: "Quitar del borde") : String(localized: "Sacar al borde"))
            .accessibilityLabel(project.docked ? String(localized: "Quitar \(project.name) del borde") : String(localized: "Sacar \(project.name) al borde"))
        }
        .padding(.horizontal, 6)
        .frame(minHeight: 28)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Palette.cardHover : .clear))
        .onHover { hovering = $0 }
    }
}

/// Picks a project's colour (from the palette) and its icon. Changes apply at once.
struct ProjectStylePicker: View {
    let project: Project
    @EnvironmentObject private var store: Store

    private static let colorNames = [
        String(localized: "Naranja"), String(localized: "Verde"), String(localized: "Rojo"), String(localized: "Rosa"),
        String(localized: "Amarillo"), String(localized: "Morado"), String(localized: "Azul"), String(localized: "Turquesa"),
    ]

    var body: some View {
        // Read live, so the picker shows the change as soon as it is made.
        let current = store.project(project.id) ?? project
        VStack(alignment: .leading, spacing: 10) {
            Text("Color").font(.wCaptionStrong).foregroundStyle(Palette.textSecondary)
            HStack(spacing: 8) {
                ForEach(Palette.projectColors.indices, id: \.self) { i in
                    let pair = Palette.projectColors[i]
                    let on = current.paletteIndex == i
                    Button {
                        store.setStyle(current.id, colorIndex: i, icon: current.icon)
                    } label: {
                        Circle()
                            .fill(Color(light: pair.light, dark: pair.dark))
                            .frame(width: 20, height: 20)
                            .padding(3)
                            .overlay(Circle().strokeBorder(on ? Palette.textPrimary : .clear, lineWidth: 2))
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressStyle())
                    .help(Self.colorNames[i])
                    .accessibilityLabel(Self.colorNames[i])
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }

            Text("Icono").font(.wCaptionStrong).foregroundStyle(Palette.textSecondary).padding(.top, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: 4), count: 6), spacing: 4) {
                ForEach(Project.icons, id: \.self) { icon in
                    let on = current.symbol == icon
                    Button {
                        store.setStyle(current.id, colorIndex: current.colorIndex, icon: icon)
                    } label: {
                        Image(systemName: icon)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(current.color)
                            .frame(width: 32, height: 32)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(on ? Palette.control : .clear))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(on ? Palette.hairline : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel(icon)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .padding(14)
    }
}
