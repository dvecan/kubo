import SwiftUI

struct TaskFormView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState

    @State private var task = TodoTask()
    @State private var original: TodoTask?
    @State private var projectQuery = ""
    @State private var customReminder = false
    @State private var newLink = ""
    @FocusState private var titleFocused: Bool
    @FocusState private var projectFocused: Bool
    @StateObject private var recorder = AudioRecorder()

    private var canSave: Bool { !task.title.trimmingCharacters(in: .whitespaces).isEmpty && !recorder.isRecording }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                IconButton(symbol: "chevron.left", label: "Volver") { cancel() }
                Text(ui.draftIsNew ? String(localized: "Nueva tarea") : String(localized: "Editar tarea"))
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                if !ui.draftIsNew {
                    IconButton(symbol: "trash", label: "Eliminar tarea") {
                        withAnimation(Motion.spring) {
                            store.delete(task.id)
                            ui.draft = nil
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
                            Picker("Prioridad", selection: $task.priority) {
                                ForEach(Priority.allCases) { p in
                                    Text(p.marks.isEmpty ? p.label : "\(p.marks)  \(p.label)").tag(p)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .fixedSize()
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

            HStack(spacing: 8) {
                Spacer()
                Button("Cancelar") { cancel() }
                    .buttonStyle(CapsuleButtonStyle(prominent: false))
                Button(ui.draftIsNew ? String(localized: "Añadir") : String(localized: "Guardar")) { save() }
                    .buttonStyle(CapsuleButtonStyle(prominent: true))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSave)
                    .help("⌘↩")
            }
        }
        .onAppear(perform: load)
    }

    // MARK: Title and notes

    private var titleAndNotes: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Título", text: $task.title, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .semibold))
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
        ForEach(task.links, id: \.self) { url in
            HStack(spacing: 10) {
                Image(systemName: "link").font(.system(size: 14)).foregroundStyle(Palette.textSecondary).frame(width: 18)
                Text(url.absoluteString).font(.wBody).foregroundStyle(Palette.accentText)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                Button { task.links.removeAll { $0 == url } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13)).symbolRenderingMode(.hierarchical)
                        .foregroundStyle(Palette.textSecondary)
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
        .help("También puedes arrastrar archivos aquí")
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async { attach(url) }
                }
            }
            return true
        }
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
        if !task.links.contains(url) { task.links.append(url) }
        newLink = ""
    }

    // MARK: Date, time and reminder

    @ViewBuilder
    private var dateRows: some View {
        FormRow(symbol: "calendar", title: "Fecha") {
            if task.day != nil {
                Text(dayLabel).font(.wBody).foregroundStyle(Palette.accentText)
                    .transition(.opacity)
            }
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
                Spacer()
                DatePicker("Fecha", selection: Binding(
                    get: { task.day ?? Cal.today },
                    set: { task.day = Cal.cal.startOfDay(for: $0); fixReminder() }
                ), displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.field)
                .fixedSize()
            }
            .padding(.leading, 40)
            .padding(.trailing, 12)
            .padding(.bottom, 10)
            .transition(.opacity)
        }
        RowDivider()
        FormRow(symbol: "clock", title: "Hora") {
            if task.timeMinutes != nil {
                DatePicker("Hora", selection: Binding(
                    get: { Cal.date(Cal.today, minutes: task.timeMinutes ?? 9 * 60) },
                    set: { task.timeMinutes = Cal.minutes(of: $0) }
                ), displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.field)
                .fixedSize()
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
            HStack {
                Spacer()
                DatePicker("Avisar el", selection: Binding(
                    get: { task.reminderDate ?? defaultReminderDate() },
                    set: { task.reminder = .at($0) }
                ), in: Date()...)
                .labelsHidden()
                .datePickerStyle(.field)
                .fixedSize()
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

    private var dayLabel: String {
        guard let day = task.day else { return "" }
        if day == Cal.today { return String(localized: "Hoy") }
        if day == Cal.add(days: 1, to: Cal.today) { return String(localized: "Mañana") }
        return Cal.weekdayLong(day).prefix(1).uppercased() + Cal.weekdayLong(day).dropFirst()
    }

    private func quickDay(_ label: LocalizedStringKey, _ day: Date) -> some View {
        let selected = task.day == day
        return Button {
            task.day = day
            fixReminder()
        } label: {
            Text(label)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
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
        Menu {
            ForEach(reminderOptions, id: \.0) { option in
                Button(option.0) { task.reminder = option.1; customReminder = false }
            }
            Divider()
            Button("Fecha y hora concretas…") {
                customReminder = true
                if case .before = task.reminder { task.reminder = .at(task.reminderDate ?? defaultReminderDate()) }
            }
        } label: {
            Text(reminderLabel).font(.wBody)
        }
        .menuStyle(.button)
        .fixedSize()
    }

    // MARK: Projects

    private var projectsRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "folder")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.textSecondary)
                    .frame(width: 18, height: 22)
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(task.projectIDs.compactMap(store.project)) { project in
                        ProjectTag(project: project) {
                            withAnimation(Motion.snappy) { task.projectIDs.removeAll { $0 == project.id } }
                        }
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                    }
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Palette.textSecondary)
                        TextField(task.projectIDs.isEmpty ? String(localized: "Buscar o crear proyecto") : String(localized: "Añadir otro"), text: $projectQuery)
                            .textFieldStyle(.plain)
                            .font(.wBody)
                            .focused($projectFocused)
                            .onSubmit(addFirstSuggestion)
                    }
                    .frame(width: 180, height: 22)
                }
            }
            // Shown as soon as the field is focused, so the projects can be picked without typing.
            if !query.isEmpty || (projectFocused && !suggestions.isEmpty) {
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(suggestions) { project in
                                suggestionRow(icon: project.symbol, text: project.name, detail: project.space.label, tint: project.color) {
                                    add(project.id)
                                }
                            }
                        }
                    }
                    .scrollIndicators(.automatic)
                    .frame(maxHeight: min(CGFloat(suggestions.count) * 26, 182))
                    if !query.isEmpty, !store.projects.contains(where: { $0.name.localizedCaseInsensitiveCompare(query) == .orderedSame }) {
                        ForEach(Space.allCases) { space in
                            suggestionRow(icon: "plus.circle.fill", text: String(localized: "Crear «\(query)»"), detail: String(localized: "en \(space.label)"), accent: true) {
                                add(store.addProject(name: query, space: space).id)
                            }
                        }
                    }
                }
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.control))
                .padding(.leading, 28)
                .transition(.opacity.combined(with: .offset(y: -4)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Motion.snappy, value: query.isEmpty)
        .animation(Motion.snappy, value: projectFocused)
    }

    private var query: String { projectQuery.trimmingCharacters(in: .whitespaces) }

    private var suggestions: [Project] {
        store.projects
            .filter { !task.projectIDs.contains($0.id) && (query.isEmpty || $0.name.localizedStandardContains(query)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func add(_ id: UUID) {
        withAnimation(Motion.snappy) { task.projectIDs.append(id) }
        projectQuery = ""
    }

    private func addFirstSuggestion() {
        if let first = suggestions.first {
            add(first.id)
        } else if !query.isEmpty {
            add(store.addProject(name: query, space: ui.space ?? .personal).id)
        }
    }

    private func suggestionRow(icon: String, text: String, detail: String, accent: Bool = false, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        SuggestionRow(icon: icon, text: text, detail: detail, accent: accent, tint: tint, action: action)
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
        original = ui.draftIsNew ? nil : store.task(draft.id)
        if case .at = draft.reminder, !reminderOptions.contains(where: { $0.1 == draft.reminder }) { customReminder = true }
        if ui.draftIsNew { titleFocused = true }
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

private struct SuggestionRow: View {
    let icon: String
    let text: String
    let detail: String
    let accent: Bool
    let tint: Color?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(tint ?? (accent ? Palette.accentText : Palette.textPrimary)).frame(width: 16)
                Text(text).lineLimit(1)
                Spacer()
                Text(detail).font(.wCaption).foregroundStyle(Palette.textSecondary)
            }
            .font(.wBody)
            .foregroundStyle(accent ? Palette.accentText : Palette.textPrimary)
            .padding(.horizontal, 8)
            .frame(minHeight: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? Palette.cardHover : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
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
    @State private var permissionDenied = false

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
                        permissionDenied = !ok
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
        .alert("Kubo no puede usar el micrófono", isPresented: $permissionDenied) {
            Button("Abrir Ajustes") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Comprueba que hay un micrófono disponible y que Kubo tiene permiso en Ajustes del Sistema › Privacidad y seguridad › Micrófono.")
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
                    .foregroundStyle(.white, Palette.accent)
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
