import SwiftUI
import UniformTypeIdentifiers

struct TaskFormView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState

    @State private var task = TodoTask()
    @State private var original: TodoTask?
    /// The task as the form opened, to tell whether anything was changed.
    @State private var opened: TodoTask?
    /// A project being made from this task, shown in the editor until it is created or cancelled.
    @State private var newProject: Project?
    @State private var customReminder = false
    /// The month calendar under the date's quick days.
    @State private var pickingDay = false
    @State private var newLink = ""
    @State private var dropTargeted = false
    @FocusState private var titleFocused: Bool
    @StateObject private var recorder = AudioRecorder()

    private var canSave: Bool { !task.title.trimmingCharacters(in: .whitespaces).isEmpty && !recorder.isRecording }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                IconButton(symbol: "chevron.left", label: "Volver") { leave() }
                Text(ui.draftIsNew ? String(localized: "Nueva tarea") : String(localized: "Editar tarea"))
                    .font(.system(size: 18 * Font.textScale, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                if !ui.draftIsNew {
                    IconButton(symbol: "trash", label: "Eliminar tarea") {
                        ui.confirmDelete(task) {
                            withAnimation(Motion.spring) {
                                store.delete(task.id)
                                ui.draft = nil
                            }
                        }
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FormSection {
                        titleAndNotes
                        RowDivider(inset: 12)
                        VoiceNoteField(audio: $task.audio, recorder: recorder)
                    }
                    FormSection { linksField }
                    FormSection { filesField }
                    FormSection {
                        dateRows
                    }
                    FormSection {
                        FormRow(symbol: "exclamationmark.circle", title: "Prioridad") {
                            ChipMenu(label: "Prioridad", title: Self.priorityTitle(task.priority),
                                     options: Priority.allCases.map { p in
                                         .init(title: Self.priorityTitle(p), selected: task.priority == p) { task.priority = p }
                                     })
                        }
                        RowDivider()
                        projectsRow
                    }
                }
                .padding(.bottom, 4)
                .animation(Motion.spring, value: task.day)
                .animation(Motion.spring, value: task.timeMinutes)
                .animation(Motion.spring, value: task.reminder)
                .animation(Motion.spring, value: customReminder)
            }
            .scrollIndicators(.never)
            .fadingBottomEdge()

            // Full width and stacked, the main action first.
            VStack(spacing: 8) {
                Button(ui.draftIsNew ? String(localized: "Añadir") : String(localized: "Guardar")) { save() }
                    .buttonStyle(CapsuleButtonStyle(prominent: true, wide: true))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSave)
                    .help("⌘↩")
                Button("Cancelar") { cancel() }
                    .buttonStyle(CapsuleButtonStyle(prominent: false, wide: true))
            }
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted, perform: drop)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.panel.opacity(0.85)))
                    .overlay {
                        Label("Suelta para adjuntar", systemImage: "paperclip")
                            .font(.wHeadline)
                            .foregroundStyle(Palette.textPrimary)
                    }
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(Motion.hover, value: dropTargeted)
        .onAppear(perform: load)
        .onDisappear { ui.leaveDraft = nil }
    }

    // MARK: Title and notes

    private var titleAndNotes: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Título", text: $task.title, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 16 * Font.textScale, weight: .semibold))
                .foregroundStyle(Palette.textPrimary)
                .lineLimit(1...3)
                .focused($titleFocused)
                .onSubmit { if canSave { save() } }
                .accessibilityLabel("Título")
            TextField("Notas", text: $task.notes, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.wBody)
                .foregroundStyle(Palette.textSecondary)
                .lineLimit(1...6)
                .accessibilityLabel("Notas")
        }
        .padding(12)
    }

    // MARK: Links

    @ViewBuilder
    private var linksField: some View {
        // The name is typed on the row itself; the address stays under it.
        ForEach($task.links, id: \.url) { $link in
            HStack(spacing: 10) {
                Image(systemName: "link").font(.system(size: 14)).foregroundStyle(Palette.textSecondary).frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    TextField("Nombre (opcional)", text: Binding(get: { link.name ?? "" }, set: { link.name = $0.isEmpty ? nil : $0 }))
                        .textFieldStyle(.plain)
                        .font(.wBody)
                        .accessibilityLabel("Nombre del enlace")
                    Text(link.url.absoluteString).font(.wCaption).foregroundStyle(Palette.accentText)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 8)
                Button { task.links.removeAll { $0.url == link.url } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13)).symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 24, height: 24).padding(-4)  // 24×24 target without moving the row
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quitar enlace")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            RowDivider()
        }
        HStack(spacing: 10) {
            Image(systemName: "plus").font(.system(size: 13)).foregroundStyle(Palette.textSecondary).frame(width: 18)
            TextField("Añadir enlace", text: $newLink)
                .textFieldStyle(.plain)
                .font(.wBody)
                .onSubmit(addLink)
                .accessibilityLabel("Añadir enlace")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var filesField: some View {
        ForEach(task.files, id: \.self) { file in
            HStack(spacing: 10) {
                FileIcon()
                Text(file.name).font(.wBody).foregroundStyle(Palette.textPrimary)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Button { task.files.removeAll { $0 == file } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13)).symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Palette.textSecondary)
                        .frame(width: 24, height: 24).padding(-4)  // 24×24 target without moving the row
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Quitar \(file.name)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            RowDivider()
        }
        Button(action: chooseFiles) {
            HStack(spacing: 10) {
                Image(systemName: "paperclip").font(.system(size: 13)).foregroundStyle(Palette.textSecondary).frame(width: 18)
                Text("Adjuntar archivo…").font(.wBody).foregroundStyle(Palette.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("También puedes arrastrar archivos y capturas a cualquier parte del formulario")
    }

    /// Files from the Finder, or images such as a screenshot's thumbnail, dropped anywhere on the form.
    private func drop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.isFileURL else { return }
                    DispatchQueue.main.async { attach(url) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data, let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else { return }
                    DispatchQueue.main.async { attachImage(png) }
                }
            }
        }
        return true
    }

    /// An image with no file behind it: written to a temporary file, then copied in like any file.
    private func attachImage(_ png: Data) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(String(localized: "Imagen \(f.string(from: Date()))") + ".png")
        guard (try? png.write(to: url)) != nil else { return }
        attach(url)
        try? FileManager.default.removeItem(at: url)
    }

    private func chooseFiles() {
        let chooser = NSOpenPanel()
        chooser.allowsMultipleSelection = true
        chooser.canChooseDirectories = false
        chooser.level = .popUpMenu  // above the panel, which floats over other windows
        NSApp.activate(ignoringOtherApps: true)
        PanelController.choosingFiles = true
        defer { PanelController.choosingFiles = false }
        guard chooser.runModal() == .OK else { return }
        chooser.urls.forEach(attach)
    }

    private func attach(_ url: URL) {
        if let file = store.addFile(from: url) { withAnimation(Motion.spring) { task.files.append(file) } }
    }

    /// Adds what is typed if it is a link; otherwise leaves it there to fix.
    private func addLink() {
        guard let url = TodoTask.link(from: newLink) else { return }
        if !task.links.contains(where: { $0.url == url }) { task.links.append(WebLink(url)) }
        newLink = ""
    }

    // MARK: Date, time and reminder

    @ViewBuilder
    private var dateRows: some View {
        FormRow(symbol: "calendar", title: "Fecha") {
            Toggle("Fecha", isOn: Binding(
                get: { task.day != nil },
                set: { on in
                    task.day = on ? (ui.selection.dayValue ?? Cal.today) : nil
                    if !on { task.timeMinutes = nil }
                    fixReminder()
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        if task.day != nil {
            HStack(spacing: 6) {
                quickDay("Hoy", Cal.today)
                quickDay("Mañana", Cal.add(days: 1, to: Cal.today))
                quickDay("Lunes", Cal.add(days: 7, to: Cal.startOfWeek(Date())))
                // Shows the day picked in the calendar, which no other chip shows.
                let custom = task.day.flatMap { quickDays.contains($0) ? nil : $0 }
                chip(custom.map { Text(Cal.dayMonth($0)) } ?? Text("Otro día"), selected: pickingDay || custom != nil) {
                    withAnimation(Motion.snappy) { pickingDay.toggle() }
                }
                Spacer()
            }
            .padding(.leading, 40)
            .padding(.trailing, 12)
            .padding(.bottom, 10)
            .transition(.opacity)
            if pickingDay {
                MonthCalendar(selected: task.day) { day in
                    task.day = day
                    fixReminder()
                    withAnimation(Motion.snappy) { pickingDay = false }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .transition(.opacity)
            }
        }
        RowDivider()
        FormRow(symbol: "clock", title: "Hora") {
            if task.timeMinutes != nil {
                TimeChip(minutes: Binding(get: { task.timeMinutes ?? 9 * 60 }, set: { task.timeMinutes = $0 }))
                    .transition(.opacity)
            }
            Toggle("Hora", isOn: Binding(
                get: { task.timeMinutes != nil },
                set: { on in
                    if on && task.day == nil { task.day = ui.selection.dayValue ?? Cal.today }
                    task.timeMinutes = on ? defaultTime() : nil
                    fixReminder()
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        if task.day != nil {
            RowDivider()
            FormRow(symbol: "repeat", title: "Repetir") {
                ChipMenu(label: "Repetir", title: task.repeats?.label ?? String(localized: "Nunca"),
                         options: [ChipMenu.Option(title: String(localized: "Nunca"), selected: task.repeats == nil) { task.repeats = nil }]
                             + Repeat.allCases.map { r in .init(title: r.label, selected: task.repeats == r) { task.repeats = r } })
            }
            .transition(.opacity)
        }
        RowDivider()
        FormRow(symbol: "bell", title: "Recordatorio") {
            if task.reminder != nil {
                reminderMenu.transition(.opacity)
            }
            Toggle("Recordatorio", isOn: Binding(
                get: { task.reminder != nil },
                set: { on in
                    customReminder = false
                    task.reminder = on ? (task.timeMinutes != nil ? .before(minutes: 15) : .at(defaultReminderDate())) : nil
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        if customReminder, case .at = task.reminder {
            let date = task.reminderDate ?? defaultReminderDate()
            VStack(spacing: 8) {
                MonthCalendar(selected: Cal.cal.startOfDay(for: date), from: Cal.today) { day in
                    task.reminder = .at(Cal.date(day, minutes: Cal.minutes(of: date)))
                }
                HStack {
                    Text("Hora").font(.wBody).foregroundStyle(Palette.textPrimary)
                    Spacer()
                    TimeChip(minutes: Binding(
                        get: { Cal.minutes(of: date) },
                        set: { task.reminder = .at(Cal.date(Cal.cal.startOfDay(for: date), minutes: $0)) }
                    ))
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .transition(.opacity)
        }
        if let date = task.reminderDate {
            Text(date < Date()
                 ? String(localized: "Esa hora ya ha pasado. Elige otra.")
                 : String(localized: "Te avisaremos \(Cal.relativeDay(date)) a las \(Cal.time(of: date))."))
                .font(.wCaption)
                .foregroundStyle(date < Date() ? Palette.recording : Palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 40)
                .padding(.trailing, 12)
                .padding(.bottom, 10)
                .transition(.opacity)
        }
    }

    private var quickDays: [Date] {
        [Cal.today, Cal.add(days: 1, to: Cal.today), Cal.add(days: 7, to: Cal.startOfWeek(Date()))]
    }

    private func quickDay(_ label: LocalizedStringKey, _ day: Date) -> some View {
        chip(Text(label), selected: task.day == day && !pickingDay) {
            task.day = day
            fixReminder()
            withAnimation(Motion.snappy) { pickingDay = false }
        }
    }

    private func chip(_ label: Text, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            label
                .font(.system(size: 13 * Font.textScale, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Palette.onAccent : Palette.textPrimary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(selected ? Palette.accent : Palette.control))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .animation(Motion.snappy, value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var reminderMenu: some View {
        ChipMenu(label: "Recordatorio", title: reminderLabel,
                 options: reminderOptions.map { option in
                     .init(title: option.0, selected: !customReminder && task.reminder == option.1) {
                         task.reminder = option.1
                         customReminder = false
                     }
                 },
                 extra: .init(title: String(localized: "Fecha y hora concretas…"), selected: customReminder) {
                     customReminder = true
                     if case .before = task.reminder { task.reminder = .at(task.reminderDate ?? defaultReminderDate()) }
                 })
    }

    private static func priorityTitle(_ p: Priority) -> String { p.marks.isEmpty ? p.label : "\(p.marks)  \(p.label)" }

    // MARK: Projects

    private var projectsRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            FormRow(symbol: "folder", title: "Proyectos") {
                AddProjectButton(selected: $task.projectIDs, create: startCreating)
            }
            if !task.projectIDs.isEmpty {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(task.projectIDs.compactMap(store.project)) { project in
                        ProjectTag(project: project) {
                            withAnimation(Motion.snappy) { task.projectIDs.removeAll { $0 == project.id } }
                        }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                }
                .padding(.leading, 42)
                .padding(.trailing, 12)
                .padding(.bottom, 12)
            }
            if let draft = newProject {
                // Not Binding($newProject)!: the card is still read, and its name field still writes, after newProject is nil.
                ProjectEditorCard(project: Binding(get: { newProject ?? draft }, set: { if newProject != nil { newProject = $0 } }), confirmTitle: "Crear proyecto") {
                    withAnimation(Motion.snappy) { newProject = nil }
                } confirm: {
                    finishCreating()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .transition(.opacity.combined(with: .offset(y: -4)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.snappy, value: task.projectIDs)
        .animation(Motion.snappy, value: newProject == nil)
    }

    /// Opens the editor, so the new project gets its name, colour and icon before it exists.
    private func startCreating(_ name: String) {
        withAnimation(Motion.snappy) {
            newProject = Project(name: name)
        }
    }

    private func finishCreating() {
        guard let draft = newProject else { return }
        let project = store.createProject(draft)
        withAnimation(Motion.snappy) {
            newProject = nil
            if !task.projectIDs.contains(project.id) { task.projectIDs.append(project.id) }
        }
    }

    // MARK: Helpers

    private func defaultTime() -> Int {
        // Next full hour, or 9:00 for days other than today.
        guard task.day == Cal.today else { return 9 * 60 }
        let now = Cal.minutes(of: Date())
        return min(23 * 60, (now / 60 + 1) * 60)
    }

    private func defaultReminderDate() -> Date {
        if let day = task.day, day > Cal.today { return Cal.date(day, minutes: 9 * 60) }
        let next = Date().addingTimeInterval(3600)
        return Cal.date(next, minutes: Cal.cal.component(.hour, from: next) * 60)
    }

    /// Keeps the reminder valid when day or time change.
    private func fixReminder() {
        guard let reminder = task.reminder else { return }
        if case .before = reminder, task.timeMinutes == nil {
            task.reminder = .at(defaultReminderDate())
        }
    }

    private var reminderOptions: [(String, Reminder)] {
        if task.timeMinutes != nil {
            return [0, 5, 15, 30, 60, 1440].map { m in
                let name = Self.beforeLabel(m)
                var copy = task
                copy.reminder = .before(minutes: m)
                let time = copy.reminderDate.map { " · \(Cal.time(of: $0))" } ?? ""
                return (name + time, Reminder.before(minutes: m))
            }
        }
        let day = task.day ?? Cal.today
        return [(9 * 60, String(localized: "Por la mañana · 9:00")), (13 * 60, String(localized: "A mediodía · 13:00")), (18 * 60, String(localized: "Por la tarde · 18:00"))]
            .map { m, name in (name, Reminder.at(Cal.date(day, minutes: m))) }
    }

    private static func beforeLabel(_ m: Int) -> String {
        switch m {
        case 0: String(localized: "A la hora")
        case 60: String(localized: "1 hora antes")
        case 1440: String(localized: "1 día antes")
        default: String(localized: "\(m) min antes")
        }
    }

    private var reminderLabel: String {
        switch task.reminder {
        case .before(let m)?:
            return Self.beforeLabel(m)
        case .at(let d)?:
            return Cal.cal.isDate(d, inSameDayAs: task.day ?? d) ? Cal.time(of: d) : "\(Cal.weekdayShort(d)) \(Cal.time(of: d))"
        case nil:
            return ""
        }
    }

    private func load() {
        guard let draft = ui.draft else { return }
        task = draft
        opened = draft
        original = ui.draftIsNew ? nil : store.task(draft.id)
        ui.leaveDraft = { leave() }
        if case .at = draft.reminder, !reminderOptions.contains(where: { $0.1 == draft.reminder }) { customReminder = true }
        if ui.draftIsNew { titleFocused = true }
    }

    private var hasChanges: Bool { task != opened || !newLink.isEmpty || recorder.isRecording }

    /// Going back (‹ or Esc) asks first when something would be lost.
    private func leave() {
        guard hasChanges else { return cancel() }
        ui.confirmation = Confirmation(
            title: String(localized: "¿Descartar los cambios?"),
            message: String(localized: "Si sales ahora, se perderá lo que has cambiado en esta tarea."),
            action: String(localized: "Descartar")
        ) { cancel() }
    }

    private func cancel() {
        recorder.cancel()
        // Remove a voice note recorded in this form but not saved.
        if let audio = task.audio, audio != original?.audio { store.deleteAudio(audio) }
        for file in task.files where !(original?.files.contains(file) ?? false) { store.deleteFile(file) }
        ui.draft = nil
    }

    private func save() {
        guard canSave else { return }
        addLink()  // a link typed but not yet added with ↩
        if let old = original?.audio, old != task.audio { store.deleteAudio(old) }
        for file in original?.files ?? [] where !task.files.contains(file) { store.deleteFile(file) }
        if case .at(let d)? = task.reminder, d < Date(), task.reminder != original?.reminder { task.reminder = nil }
        store.upsert(task)
        if let day = task.day {
            ui.weekStart = Cal.startOfWeek(day)
            ui.selection = .day(day)
        } else {
            ui.selection = .undated
        }
        if task.isDone { ui.showCompleted = true }
        ui.draft = nil
    }
}

/// "+ Añadir" in the projects row: a search over every project, grouped by space, where a click
/// adds or removes one and anything typed that does not exist yet can be created.
private struct AddProjectButton: View {
    @Binding var selected: [UUID]
    let create: (String) -> Void
    @State private var open = false
    @State private var hovering = false

    var body: some View {
        Button { open = true } label: {
            Label("Añadir", systemImage: "plus")
                .font(.system(size: 13 * Font.textScale, weight: .semibold))
                .foregroundStyle(open ? Palette.onAccent : Palette.textPrimary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(open ? Palette.accent : (hovering ? Palette.cardHover : Palette.control)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .accessibilityLabel("Añadir proyecto")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            ProjectSearch(selected: $selected) { name in
                open = false
                create(name)
            }
            .presentationBackground(Palette.panel)
        }
    }
}

private struct ProjectSearch: View {
    @Binding var selected: [UUID]
    let create: (String) -> Void
    @EnvironmentObject private var store: Store
    @State private var text = ""
    @FocusState private var focused: Bool

    private var query: String { text.trimmingCharacters(in: .whitespaces) }

    private var matches: [Project] {
        store.projects
            .filter { query.isEmpty || $0.name.localizedStandardContains(query) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var canCreate: Bool {
        !query.isEmpty && !store.projects.contains { $0.name.localizedCaseInsensitiveCompare(query) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.textSecondary)
                    .accessibilityHidden(true)
                TextField("Buscar o crear proyecto", text: $text)
                    .textFieldStyle(.plain)
                    .font(.wBody)
                    .foregroundStyle(Palette.textPrimary)
                    .focused($focused)
                    .onSubmit(submit)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Capsule().fill(Palette.control))

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(matches) { project in
                        ProjectChoice(project: project, on: selected.contains(project.id)) { toggle(project.id) }
                    }
                    if matches.isEmpty && !canCreate {
                        Text("Sin proyectos").font(.wBody).foregroundStyle(Palette.textSecondary).padding(.horizontal, 10)
                    }
                }
            }
            .scrollIndicators(.never)
            .frame(maxHeight: 260)
            .fixedSize(horizontal: false, vertical: true)

            if canCreate {
                Button { create(query) } label: {
                    Label("Crear «\(query)»", systemImage: "plus")
                        .font(.system(size: 14 * Font.textScale, weight: .semibold))
                        .lineLimit(1)
                }
                .buttonStyle(CapsuleButtonStyle(prominent: true, wide: true))
            }
        }
        .padding(10)
        .frame(width: 300)
        .onAppear { focused = true }
    }

    private func toggle(_ id: UUID) {
        withAnimation(Motion.snappy) {
            if let i = selected.firstIndex(of: id) { selected.remove(at: i) } else { selected.append(id) }
        }
        text = ""
    }

    /// Return adds the first project found, or creates the one typed.
    private func submit() {
        if let first = matches.first(where: { !selected.contains($0.id) }) { toggle(first.id) }
        else if canCreate { create(query) }
    }
}

private struct ProjectChoice: View {
    let project: Project
    let on: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ProjectIcon(project: project, size: 13).frame(width: 18)
                Text(project.name).font(.wBody).foregroundStyle(Palette.textPrimary).lineLimit(1)
                Spacer(minLength: 8)
                if on {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Palette.accent)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Palette.cardHover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension DaySelection {
    var dayValue: Date? {
        if case .day(let d) = self { return d }
        return nil
    }
}

/// Record, play or delete the voice note of a task.
struct VoiceNoteField: View {
    @Binding var audio: AudioNote?
    @ObservedObject var recorder: AudioRecorder
    @EnvironmentObject private var store: Store
    @ObservedObject private var player = AudioPlayback.shared
    @EnvironmentObject private var ui: UIState

    var body: some View {
        ZStack {
            if recorder.isRecording {
                recording.transition(.opacity)
            } else if let audio {
                playback(audio).transition(.opacity)
            } else {
                Button {
                    Task {
                        let ok = await recorder.start(in: store.audioDirectory)
                        if !ok { askForMicrophone() }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "mic")
                            .font(.system(size: 14))
                            .frame(width: 18)
                        Text("Grabar nota de voz")
                        Spacer()
                    }
                    .font(.wBody)
                    .foregroundStyle(Palette.accentText)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .transition(.opacity)
            }
        }
        .animation(Motion.spring, value: recorder.isRecording)
        .animation(Motion.spring, value: audio)
        // Recording reached the 5-minute limit: keep what was recorded.
        .onReceive(recorder.$autoStopped.compactMap { $0 }) { audio = $0 }
    }

    private func askForMicrophone() {
        ui.confirmation = Confirmation(
            title: String(localized: "Kubo no puede usar el micrófono"),
            message: String(localized: "Comprueba que hay un micrófono disponible y que Kubo tiene permiso en Ajustes del Sistema › Privacidad y seguridad › Micrófono."),
            action: String(localized: "Abrir Ajustes")
        ) {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
    }

    private var recording: some View {
        HStack(spacing: 10) {
            Circle().fill(Palette.recording).frame(width: 8, height: 8)
                .phaseAnimator([1.0, 0.35]) { view, phase in view.opacity(phase) } animation: { _ in .easeInOut(duration: 0.7) }
            Text(formatDuration(recorder.elapsed)).font(.wBody).monospacedDigit().foregroundStyle(Palette.textPrimary)
            Waveform(levels: recorder.levels.map(Float.init), color: Palette.recording)
            Button {
                if let note = recorder.stop() { audio = note }
            } label: {
                Image(systemName: "stop.circle.fill")
                    .font(.system(size: 24))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Palette.recording)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Detener grabación")
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Grabando")
    }

    private func playback(_ note: AudioNote) -> some View {
        let url = store.audioURL(note)
        let playing = player.playingURL == url
        return HStack(spacing: 10) {
            Button { player.toggle(url) } label: {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 24))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Palette.onAccent, Palette.accent)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(playing ? String(localized: "Pausar") : String(localized: "Reproducir nota de voz"))
            Waveform(levels: note.waveform, color: Palette.accent, progress: playing ? player.elapsed / max(0.1, note.duration) : 0)
            Text(formatDuration(playing ? player.elapsed : note.duration))
                .font(.wCaption).monospacedDigit().foregroundStyle(Palette.textSecondary)
            Button {
                if playing { player.stop() }
                audio = nil
            } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 15))
                    .foregroundStyle(Palette.textTertiary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .help("Borrar nota de voz")
            .accessibilityLabel("Borrar nota de voz")
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
    }
}

struct Waveform: View {
    let levels: [Float]
    let color: Color
    var progress: Double = 0

    var body: some View {
        GeometryReader { geo in
            let count = max(1, Int(geo.size.width / 4))
            let samples = resample(count)
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<count, id: \.self) { i in
                    Capsule()
                        .fill(color.opacity(progress > 0 && Double(i) / Double(count) > progress ? 0.3 : 1))
                        .frame(width: 2, height: max(3, CGFloat(samples[i]) * geo.size.height))
                }
            }
            .frame(maxHeight: .infinity)
            .animation(.linear(duration: 0.08), value: samples)
        }
        .frame(height: 22)
        .accessibilityHidden(true)
    }

    private func resample(_ count: Int) -> [Float] {
        guard !levels.isEmpty else { return Array(repeating: 0.15, count: count) }
        return (0..<count).map { i in levels[min(levels.count - 1, i * levels.count / count)] }
    }
}
