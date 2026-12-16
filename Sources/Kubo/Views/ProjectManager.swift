import SwiftUI

/// Name, space, colour and icon of a project. Used to edit one and to create one from a task.
struct ProjectEditor: View {
    @Binding var project: Project
    @FocusState private var nameFocused: Bool

    private static let colorNames = [
        String(localized: "Naranja"), String(localized: "Verde"), String(localized: "Rojo"), String(localized: "Rosa"),
        String(localized: "Amarillo"), String(localized: "Morado"), String(localized: "Azul"), String(localized: "Turquesa"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProjectIcon(project: project, size: 14).frame(width: 18)
                TextField("Nombre del proyecto", text: $project.name)
                    .textFieldStyle(.plain)
                    .font(.wBodyMedium)
                    .focused($nameFocused)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.control))

            heading("Espacio")
            HStack(spacing: 6) {
                ForEach(Space.allCases) { space in
                    let on = project.space == space
                    Button { project.space = space } label: {
                        Label(space.label, systemImage: space.symbol)
                            .font(.system(size: 13 * Font.textScale, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? Palette.onAccent : Palette.textPrimary)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(Capsule().fill(on ? Palette.accent : Palette.control))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }

            heading("Color")
            HStack(spacing: 6) {
                ForEach(Palette.projectColors.indices, id: \.self) { i in
                    let on = project.paletteIndex == i
                    Button { project.colorIndex = i } label: {
                        Circle()
                            .fill(Color(hex: Palette.projectColors[i]))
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

            heading("Icono")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 10), spacing: 2) {
                ForEach(Project.icons, id: \.self) { icon in
                    let on = project.symbol == icon
                    Button { project.icon = icon } label: {
                        Image(systemName: icon)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(project.color)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Palette.control : .clear))
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(on ? Palette.hairline : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    // shortcut: VoiceOver reads the symbol name; give each icon a real name if this gets translated
                    .accessibilityLabel(icon.replacingOccurrences(of: ".", with: " "))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .onAppear { nameFocused = true }
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title).font(.wCaptionStrong).foregroundStyle(Palette.textSecondary).padding(.top, 4)
    }
}

/// The editor in a card, with its two buttons.
struct ProjectEditorCard: View {
    @Binding var project: Project
    let confirmTitle: LocalizedStringKey
    let cancel: () -> Void
    let confirm: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ProjectEditor(project: $project)
            VStack(spacing: 8) {
                Button(confirmTitle, action: confirm)
                    .buttonStyle(CapsuleButtonStyle(prominent: true, wide: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(project.name.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Cancelar", action: cancel)
                    .buttonStyle(CapsuleButtonStyle(prominent: false, wide: true))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
    }
}

/// Every project, under its space. Work and Personal are fixed; the projects can be edited or deleted.
struct ProjectsManagerView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @State private var editing: Project?
    /// The project being created, in a card in place of the button at the bottom.
    @State private var newProject: Project?

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                IconButton(symbol: "chevron.left", label: "Volver") {
                    withAnimation(Motion.spring) { ui.showProjects = false }
                }
                Text("Proyectos")
                    .font(.system(size: 18 * Font.textScale, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    ForEach(Space.allCases) { space in
                        let projects = store.projects.filter { $0.space == space }
                        VStack(alignment: .leading, spacing: 8) {
                            Label(space.label, systemImage: space.symbol)
                                .font(.system(size: 16 * Font.textScale, weight: .semibold))
                                .foregroundStyle(Palette.textPrimary)
                                .padding(.horizontal, 4)
                                .accessibilityAddTraits(.isHeader)
                            if projects.isEmpty {
                                Text("Sin proyectos").font(.wBody).foregroundStyle(Palette.textSecondary).padding(.horizontal, 4)
                            }
                            ForEach(projects) { project in
                                if editing?.id == project.id {
                                    // Not Binding($editing)!: the card is still read, and its name field still writes, after editing is nil.
                                    ProjectEditorCard(project: Binding(get: { editing ?? project }, set: { if editing != nil { editing = $0 } }), confirmTitle: "Guardar") {
                                        withAnimation(Motion.snappy) { editing = nil }
                                    } confirm: {
                                        if let editing { store.updateProject(editing) }
                                        withAnimation(Motion.snappy) { editing = nil }
                                    }
                                } else {
                                    row(project)
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.never)
            .fadingBottomEdge()

            if let draft = newProject {
                // Not Binding($newProject)!: the card is still read, and its name field still writes, after newProject is nil.
                ProjectEditorCard(project: Binding(get: { newProject ?? draft }, set: { if newProject != nil { newProject = $0 } }),
                                  confirmTitle: "Crear proyecto") {
                    withAnimation(Motion.snappy) { newProject = nil }
                } confirm: {
                    if let newProject { _ = store.createProject(newProject) }
                    withAnimation(Motion.snappy) { newProject = nil }
                }
                .transition(.opacity.combined(with: .offset(y: 8)))
            } else {
                Button {
                    withAnimation(Motion.snappy) { newProject = Project(name: "", space: ui.space ?? .personal) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                        Text("Nuevo proyecto")
                        Text("⌘N").font(.system(size: 12 * Font.textScale, weight: .medium)).opacity(0.55)
                    }
                }
                .buttonStyle(CapsuleButtonStyle(prominent: true, wide: true))
                .keyboardShortcut("n", modifiers: .command)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .animation(Motion.snappy, value: store.projects)
    }

    private func row(_ project: Project) -> some View {
        let count = store.taskCount(project: project.id)
        return HStack(spacing: 10) {
            ProjectIcon(project: project, size: 14).frame(width: 18)
            Text(project.name).font(.wBody).foregroundStyle(Palette.textPrimary).lineLimit(1)
            Spacer(minLength: 8)
            Text(count == 1 ? String(localized: "1 tarea") : String(localized: "\(count) tareas"))
                .font(.wCaption).monospacedDigit().foregroundStyle(Palette.textSecondary)
            PinButton(project: project, size: 30)
            IconButton(symbol: "pencil", label: "Editar \(project.name)") {
                withAnimation(Motion.snappy) { editing = project }
            }
            IconButton(symbol: "trash", label: "Eliminar \(project.name)") {
                ui.confirmation = Confirmation(
                    title: String(localized: "¿Eliminar «\(project.name)»?"),
                    message: count == 0 ? String(localized: "No tiene tareas.")
                        : count == 1 ? String(localized: "1 tarea se quedará sin este proyecto. La tarea no se borra.")
                        : String(localized: "\(count) tareas se quedarán sin este proyecto. Las tareas no se borran."),
                    action: String(localized: "Eliminar")
                ) { store.deleteProject(project.id) }
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
    }
}
