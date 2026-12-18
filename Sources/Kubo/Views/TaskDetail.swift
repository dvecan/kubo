import SwiftUI

/// A task, read-only. "Editar" opens the form; going back from it returns here.
struct TaskDetailView: View {
    let task: TodoTask
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                IconButton(symbol: "chevron.left", label: "Volver") { ui.detail = nil }
                Text("Detalles")
                    .font(.system(size: 18 * Font.textScale, weight: .semibold))
                    .foregroundStyle(Palette.textPrimary)
                Spacer()
                IconButton(symbol: "trash", label: "Eliminar tarea") {
                    ui.confirmDelete(task) {
                        withAnimation(Motion.spring) {
                            store.delete(task.id)
                            ui.detail = nil
                        }
                    }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FormSection {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(task.title)
                                    .font(.system(size: 16 * Font.textScale, weight: .semibold))
                                    .foregroundStyle(Palette.textPrimary)
                                    .strikethrough(task.isDone, color: Palette.textSecondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if !task.priority.marks.isEmpty {
                                    Text(task.priority.marks)
                                        .font(.system(size: 14 * Font.textScale, weight: .semibold))
                                        .foregroundStyle(task.priority.color)
                                        .accessibilityLabel("Prioridad \(task.priority.label.lowercased())")
                                }
                            }
                            if !task.notes.isEmpty {
                                Text(task.notes)
                                    .font(.wBody)
                                    .foregroundStyle(Palette.textSecondary)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12)
                        if let audio = task.audio {
                            RowDivider(inset: 12)
                            FormRow(symbol: "waveform", title: "Nota de voz") {
                                AudioPill(audio: audio, url: store.audioURL(audio))
                            }
                        }
                    }

                    if !task.links.isEmpty {
                        FormSection {
                            ForEach(Array(task.links.enumerated()), id: \.offset) { i, link in
                                if i > 0 { RowDivider() }
                                Link(destination: link.url) {
                                    HStack(spacing: 10) {
                                        Image(systemName: "link").font(.system(size: 14)).foregroundStyle(Palette.textSecondary).frame(width: 18)
                                        Text(link.title).font(.wBody).foregroundStyle(Palette.accentText)
                                            .lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 8)
                                        Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Palette.textSecondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(link.url.absoluteString)
                            }
                        }
                    }

                    if !task.files.isEmpty {
                        FormSection {
                            ForEach(Array(task.files.enumerated()), id: \.offset) { i, file in
                                if i > 0 { RowDivider() }
                                Button { NSWorkspace.shared.open(store.fileURL(file)) } label: {
                                    HStack(spacing: 10) {
                                        FileIcon()
                                        Text(file.name).font(.wBody).foregroundStyle(Palette.textPrimary)
                                            .lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 8)
                                        Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Palette.textSecondary)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Abrir \(file.name)")
                                .contextMenu {
                                    Button("Mostrar en el Finder") { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL(file)]) }
                                }
                            }
                        }
                    }

                    FormSection {
                        FormRow(symbol: "calendar", title: "Fecha") { value(task.day.map { Cal.relativeDay($0).capitalizedSentence } ?? String(localized: "Sin fecha")) }
                        if let minutes = task.timeMinutes {
                            RowDivider()
                            FormRow(symbol: "clock", title: "Hora") { value(Cal.time(minutes)) }
                        }
                        if !task.isDone, let date = task.reminderDate {
                            RowDivider()
                            FormRow(symbol: "bell", title: "Recordatorio") { value(Cal.time(of: date)) }
                        }
                        if let rule = task.repeats {
                            RowDivider()
                            FormRow(symbol: "repeat", title: "Repetir") { value(rule.label) }
                        }
                        let projects = task.projectIDs.compactMap(store.project)
                        if !projects.isEmpty {
                            RowDivider()
                            // Full width, like in the form: next to a title long names had no room.
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "folder")
                                    .font(.system(size: 14))
                                    .foregroundStyle(Palette.textSecondary)
                                    .frame(width: 18, height: 22)
                                    .accessibilityLabel("Proyectos")
                                FlowLayout(spacing: 6, lineSpacing: 6) {
                                    ForEach(projects, id: \.id) { ProjectTag(project: $0) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                        }
                    }
                }
                .padding(.bottom, 4)
            }
            .scrollIndicators(.never)
            .fadingBottomEdge()

            VStack(spacing: 8) {
                Button("Editar") { ui.edit(task) }
                    .buttonStyle(CapsuleButtonStyle(prominent: true, wide: true))
                    .keyboardShortcut("e", modifiers: .command)
                    .help("⌘E")
                if task.isDone {
                    Button("Marcar pendiente") { withAnimation(Motion.spring) { store.setDone(task.id, false) } }
                        .buttonStyle(CapsuleButtonStyle(prominent: false, wide: true))
                } else {
                    HoldButton(title: String(localized: "Completar")) {
                        withAnimation(Motion.spring) { store.setDone(task.id, true) }
                    }
                }
            }
        }
    }

    private func value(_ text: String) -> some View {
        Text(text).font(.wBody).foregroundStyle(Palette.textSecondary)
    }
}

private extension String {
    /// "hoy" → "Hoy"
    var capitalizedSentence: String { prefix(1).uppercased() + dropFirst() }
}
