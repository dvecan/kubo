import SwiftUI

struct TaskList: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    /// The task being dragged to another place.
    @State private var dragging: UUID?
    /// The project group being dragged to another place.
    @State private var draggingGroup: UUID?

    var body: some View {
        let tasks = store.tasks(for: ui.selection, done: false, ui: ui)
        let done = store.tasks(for: ui.selection, done: true, ui: ui)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 6) {
                Text(title.main)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Palette.textPrimary)
                if let detail = title.detail {
                    Text(detail).font(.system(size: 14)).foregroundStyle(Palette.textSecondary)
                }
                Spacer()
                SpaceToggles()
                FilterButton()
            }
            .padding(.horizontal, 4)

            ZStack(alignment: .top) {
                if tasks.isEmpty && done.isEmpty {
                    empty
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else {
                    ScrollView {
                        let groups = groups(tasks)
                        LazyVStack(spacing: 22) {
                            ForEach(groups, id: \.id) { group in
                                let folded = ui.collapsed.contains(group.id)
                                VStack(spacing: 10) {
                                    GroupHeader(name: group.project?.name ?? String(localized: "Sin proyecto"), icon: ProjectIcon(project: group.project),
                                                count: group.tasks.count, folded: folded) {
                                        withAnimation(Motion.spring) {
                                            if folded { ui.collapsed.remove(group.id) } else { ui.collapsed.insert(group.id) }
                                        }
                                    }
                                    .onDrag {
                                        dragging = nil
                                        draggingGroup = group.id  // nil for "Sin proyecto": it stays last
                                        return NSItemProvider(object: (group.id?.uuidString ?? "") as NSString)
                                    }
                                    .onDrop(of: [.text], delegate: GroupDrop(target: group.id, ids: groups.compactMap(\.id),
                                                                             dragging: $draggingGroup, store: store))
                                    if !folded {
                                        ForEach(group.tasks) { task in
                                            TaskRow(task: task)
                                                .onDrag {
                                                    draggingGroup = nil
                                                    dragging = task.id
                                                    return NSItemProvider(object: task.id.uuidString as NSString)
                                                }
                                                .onDrop(of: [.text], delegate: RowDrop(target: task.id, ids: group.tasks.map(\.id),
                                                                                       dragging: $dragging, store: store))
                                                .transition(rowTransition)
                                        }
                                    }
                                }
                            }
                            if !done.isEmpty {
                                // Out of the way at the end, folded until asked for; in the order they were done.
                                VStack(spacing: 10) {
                                    GroupHeader(name: String(localized: "Completadas"), icon: Image(systemName: "checkmark.circle").font(.system(size: 12, weight: .medium)),
                                                count: done.count, folded: !ui.showCompleted) {
                                        withAnimation(Motion.spring) { ui.showCompleted.toggle() }
                                    }
                                    if ui.showCompleted {
                                        ForEach(done) { TaskRow(task: $0).transition(rowTransition) }
                                    }
                                }
                            }
                        }
                        .padding(.bottom, 4)
                    }
                    .scrollIndicators(.never)
                    .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .animation(Motion.spring, value: tasks.map(\.id) + done.map(\.id))
            .animation(Motion.spring, value: ui.selection)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func groups(_ tasks: [TodoTask]) -> [(id: UUID?, project: Project?, tasks: [TodoTask])] {
        store.byProject(tasks, preferring: ui.projectFilter)
    }

    private var rowTransition: AnyTransition {
        Motion.reduce ? .opacity : .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -6)),
            removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .top))
        )
    }

    private var title: (main: String, detail: String?) {
        switch ui.selection {
        case .undated: return (String(localized: "Sin fecha"), nil)
        case .day(let d):
            let name = Cal.weekdayLong(d)
            if d == Cal.today { return (String(localized: "Hoy"), name) }
            if d == Cal.add(days: 1, to: Cal.today) { return (String(localized: "Mañana"), name) }
            if d == Cal.add(days: -1, to: Cal.today) { return (String(localized: "Ayer"), name) }
            return (name.prefix(1).uppercased() + name.dropFirst(), nil)
        }
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "sun.max")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Palette.textTertiary)
                .padding(.bottom, 4)
            Text("Todo despejado")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.textPrimary)
            Text("Añade una tarea con ⌘N.")
                .font(.wCaption)
                .foregroundStyle(Palette.textSecondary)
        }
        .padding(.bottom, 40)
    }
}

struct TaskRow: View {
    let task: TodoTask
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @State private var hovering = false
    /// True between the click on the circle and the row leaving the list.
    @State private var completing = false

    private var looksDone: Bool { task.isDone || completing }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            CheckButton(priority: task.priority, done: looksDone, title: task.title, action: toggle)

            VStack(alignment: .leading, spacing: 5) {
                Text(task.title)
                    .font(.system(size: 14))
                    .foregroundStyle(looksDone ? Palette.textSecondary : Palette.textPrimary)
                    .strikethrough(looksDone, color: Palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)

                if hasMeta {
                    FlowLayout(spacing: 10, lineSpacing: 3) {
                        if let minutes = task.timeMinutes {
                            Meta(symbol: "clock", text: Cal.time(minutes))
                        }
                        if !task.isDone, let date = task.reminderDate {
                            Meta(symbol: "bell.fill", text: Cal.time(of: date), color: Palette.accentText)
                                .help("Recordatorio")
                        }
                        // What the task holds; its content is in the details.
                        if !task.notes.isEmpty { Attachment(symbol: "note.text", label: "Tiene notas") }
                        if task.audio != nil { Attachment(symbol: "waveform", label: "Tiene nota de voz") }
                        if !task.links.isEmpty { Attachment(symbol: "link", label: "Tiene enlaces") }
                        if !task.files.isEmpty { Attachment(symbol: "paperclip", label: "Tiene archivos") }
                    }
                    .padding(.top, 1)
                }
            }

            if !task.priority.marks.isEmpty {
                Text(task.priority.marks)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(looksDone ? Palette.textSecondary : task.priority.color)
                    .accessibilityLabel("Prioridad \(task.priority.label.lowercased())")
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.card)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hovering ? Palette.cardHover : .clear))
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .onTapGesture { ui.detail = task.id }
        .contextMenu {
            Button("Ver detalles") { ui.detail = task.id }
            Button("Editar") { ui.edit(task) }
            Button(task.isDone ? String(localized: "Marcar como pendiente") : String(localized: "Completar")) { toggle() }
            Divider()
            Button("Eliminar", role: .destructive) { withAnimation(Motion.spring) { store.delete(task.id) } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Ver detalles") { ui.detail = task.id }
        .accessibilityAction(named: "Editar") { ui.edit(task) }
    }

    /// Shows the check first, then lets the row leave the list.
    private func toggle() {
        if task.isDone {
            withAnimation(Motion.spring) { store.setDone(task.id, false) }
            return
        }
        withAnimation(Motion.snappy) { completing = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + (Motion.reduce ? 0.1 : 0.55)) {
            withAnimation(Motion.spring) { store.setDone(task.id, true) }
        }
    }

    private var hasMeta: Bool {
        task.timeMinutes != nil || !task.notes.isEmpty || !task.links.isEmpty || !task.files.isEmpty || task.audio != nil || (!task.isDone && task.reminderDate != nil)
    }
}

/// Moves the dragged task to the place of the row it passes over.
private struct RowDrop: DropDelegate {
    let target: UUID
    let ids: [UUID]
    @Binding var dragging: UUID?
    let store: Store

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target,
              let from = ids.firstIndex(of: dragging), let to = ids.firstIndex(of: target) else { return }
        var order = ids
        order.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
        withAnimation(Motion.snappy) { store.reorderTasks(order) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

/// A project's name over its tasks; a click folds or unfolds them.
private struct GroupHeader<Icon: View>: View {
    let name: String
    let icon: Icon
    let count: Int
    let folded: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .rotationEffect(.degrees(folded ? -90 : 0))
                    .frame(width: 12)
                icon
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer()
            }
            .foregroundStyle(Palette.textSecondary)
            .padding(.horizontal, 4)
            .frame(minHeight: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(String(localized: "\(name), \(count) tareas"))
        .accessibilityValue(folded ? String(localized: "plegado") : String(localized: "desplegado"))
    }
}

/// Moves the dragged project group to the place of the group it passes over.
private struct GroupDrop: DropDelegate {
    let target: UUID?
    let ids: [UUID]
    @Binding var dragging: UUID?
    let store: Store

    func dropEntered(info: DropInfo) {
        guard let dragging, let target, dragging != target,
              let from = ids.firstIndex(of: dragging), let to = ids.firstIndex(of: target) else { return }
        var order = ids
        order.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
        withAnimation(Motion.snappy) { store.reorderProjects(order) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

private struct Attachment: View {
    let symbol: String
    let label: LocalizedStringKey
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Palette.textSecondary)
            .accessibilityLabel(label)
    }
}

private struct Meta: View {
    let symbol: String
    let text: String
    var color: Color = Palette.textSecondary

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 10, weight: .medium))
            Text(text).monospacedDigit()
        }
        .font(.wCaption)
        .foregroundStyle(color)
    }
}

/// 18 px ring inside a 24×24 target. Fills and bounces when completed.
private struct CheckButton: View {
    let priority: Priority
    let done: Bool
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(done ? Palette.success : priority.color, lineWidth: 1.5)
                if done {
                    Circle().fill(Palette.success).transition(.scale(scale: 0.6).combined(with: .opacity))
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else if hovering {
                    Circle().fill(priority.color.opacity(0.15)).padding(3)
                }
            }
            .frame(width: 18, height: 18)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
            .scaleEffect(done && !Motion.reduce ? 1.0 : (hovering ? 1.06 : 1))
            .animation(Motion.snappy, value: done)
            .animation(Motion.hover, value: hovering)
        }
        .buttonStyle(PressStyle())
        .padding(.top, -3)
        .onHover { hovering = $0 }
        .accessibilityLabel(done ? String(localized: "Marcar como pendiente") : String(localized: "Completar \(title)"))
    }
}

/// Play button and duration for a task's voice note.
struct AudioPill: View {
    let audio: AudioNote
    let url: URL
    @ObservedObject private var player = AudioPlayback.shared

    var body: some View {
        let playing = player.playingURL == url
        Button {
            player.toggle(url)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 15))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Palette.onAccent, Palette.accent)
                    .contentTransition(.symbolEffect(.replace))
                Text(formatDuration(playing ? player.elapsed : audio.duration))
                    .font(.wCaption)
                    .monospacedDigit()
                    .foregroundStyle(Palette.textSecondary)
            }
            .frame(minHeight: 18)
            .padding(.vertical, -3)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(playing ? String(localized: "Pausar nota de voz") : String(localized: "Reproducir nota de voz de \(formatDuration(audio.duration))"))
    }
}

func formatDuration(_ t: TimeInterval) -> String {
    let s = Int(t.rounded())
    return String(format: "%d:%02d", s / 60, s % 60)
}
