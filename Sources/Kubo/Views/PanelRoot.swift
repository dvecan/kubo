import SwiftUI

struct PanelRoot: View {
    let close: () -> Void
    @EnvironmentObject private var layout: PanelLayout
    @EnvironmentObject private var ui: UIState
    @EnvironmentObject private var store: Store

    private var shape: PanelMorphShape {
        PanelMorphShape(edge: layout.edge, from: layout.tabRect, progress: layout.progress)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Drawn shadow, only outside the panel, so nothing shows along the screen edge.
            shape.fill(Color.black)
                .shadow(color: .black.opacity(0.55), radius: 16, x: 0, y: 6)
                .padding(layout.margins)
                .mask(OutsideShape(inner: shape, insets: layout.margins).fill(style: FillStyle(eoFill: true)))
                .opacity(Double(Self.ramp(layout.progress, 0, 0.4)))
                .allowsHitTesting(false)
            GeometryReader { geo in
                let puff = layout.puff
                ZStack(alignment: .topLeading) {
                    panel
                        // The tab swells, blurs and fades from its own centre…
                        .scaleEffect(1 + 0.35 * puff, anchor: UnitPoint(x: layout.tabRect.midX / max(1, geo.size.width),
                                                                        y: layout.tabRect.midY / max(1, geo.size.height)))
                        .blur(radius: 8 * puff)
                        .opacity(Double(1 - puff))
                    // …while a few wisps fly off it.
                    if puff > 0 {
                        PuffCloud(progress: puff)
                            .position(x: layout.tabRect.midX, y: layout.tabRect.midY)
                            .allowsHitTesting(false)
                    }
                }
            }
            .padding(layout.margins)
        }
    }

    private var panel: some View {
        let p = layout.progress
        return ZStack(alignment: .topLeading) {
            // The same brown as the tab, so it grows without a colour change.
            shape.fill(Palette.panel)

            ZStack {
                if let draft = ui.draft {
                    TaskFormView()
                        .id(draft.id)
                        .transition(Motion.slide(.trailing))
                } else if let id = ui.detail, let task = store.task(id) {
                    TaskDetailView(task: task)
                        .transition(Motion.slide(.trailing))
                } else if ui.showHistory {
                    CompletedHistoryView()
                        .transition(Motion.slide(.trailing))
                } else if ui.showProjects {
                    ProjectsManagerView()
                        .transition(Motion.slide(.trailing))
                } else if ui.selection == .undated && ui.search == nil {
                    // Its own page, without the logo or the week: the header comes from TaskList.
                    VStack(spacing: 20) {
                        TaskList()
                        NewTaskBar()
                    }
                    .transition(Motion.slide(.trailing))
                } else {
                    PanelContent()
                        .transition(Motion.slide(.leading))
                }
            }
            .overlay(alignment: .bottom) { UndoToast().padding(.bottom, 44 + 16) }  // over "Nueva tarea" (44 tall), 16 apart like the rest of the scale
            .tint(Palette.switchOn)  // switches in black, not the system blue
            .padding(layout.insets)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(Double(Self.ramp(p, 0.4, 0.9)))
            .offset(contentOffset(p))
            .clipShape(shape)

            if let confirmation = ui.confirmation {
                ZStack {
                    Color.black.opacity(0.5)
                        .onTapGesture { ui.confirmation = nil }
                    ConfirmationCard(confirmation: confirmation)
                        .padding(layout.insets)
                }
                .clipShape(shape)
                .transition(.opacity)
            }

            // The tab's face, fading as the tab becomes the panel.
            Group {
                if let project = layout.project {
                    ProjectTabFace(project: project, count: layout.badge, edge: layout.edge)
                } else {
                    TabFace(edge: layout.edge, badge: layout.badge)
                }
            }
                .frame(width: layout.tabRect.width, height: layout.tabRect.height)
                .offset(x: layout.tabRect.minX, y: layout.tabRect.minY)
                .opacity(Double(1 - Self.ramp(p, 0, 0.25)))
                .allowsHitTesting(false)

            // Esc closes the form, then the details, then the completed list or the projects, then the panel.
            Button("") {
                if ui.confirmation != nil { ui.confirmation = nil } else if ui.draft != nil { if let leave = ui.leaveDraft { leave() } else { ui.draft = nil } } else if ui.detail != nil { ui.detail = nil }
                else if ui.showHistory { ui.showHistory = false } else if ui.showProjects { ui.showProjects = false }
                else if ui.selection == .undated && ui.search == nil { withAnimation(Motion.spring) { ui.goToday() } }
                else if ui.search != nil { withAnimation(Motion.snappy) { ui.search = nil } } else { close() }
            }
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .animation(Motion.spring, value: ui.draft?.id)
        .animation(Motion.spring, value: ui.detail)
        .animation(Motion.spring, value: ui.selection == .undated)
        .animation(Motion.snappy, value: ui.confirmation != nil)
        // No keyboard focus ring on the buttons when the panel opens.
        .focusEffectDisabled()
    }

    /// Content drifts out from the edge while it appears.
    private func contentOffset(_ p: CGFloat) -> CGSize {
        let d = 24 * (1 - Self.ramp(p, 0.4, 1))
        switch layout.edge {
        case .right: return CGSize(width: d, height: 0)
        case .left: return CGSize(width: -d, height: 0)
        case .bottom: return CGSize(width: 0, height: d)
        }
    }

    /// The lowest opacity that still catches clicks (1/255).
    static let clickable = 1.0 / 255.0

    /// 0 before `a`, 1 after `b`, smooth in between.
    static func ramp(_ x: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let t = min(1, max(0, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }
}

/// Wisps of the tab's colour flying out and fading, for a tab that vanishes in a puff.
private struct PuffCloud: View, Animatable {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        ZStack {
            ForEach(0..<9) { i in
                let angle = Double(i) / 9 * 2 * .pi + 0.3
                let reach = 14 + 34 * progress * (i.isMultiple(of: 2) ? 1 : 0.7)
                Circle()
                    .fill(Palette.tabBg)
                    .frame(width: 12 * (1 - progress) + 3, height: 12 * (1 - progress) + 3)
                    .offset(x: cos(angle) * reach, y: sin(angle) * reach)
            }
        }
        .opacity(Double(1 - progress))
    }
}

/// Everything in the rectangle except `inner` placed within `insets` (fill it with even-odd).
struct OutsideShape<Inner: Shape>: Shape {
    var inner: Inner
    var insets: EdgeInsets

    var animatableData: Inner.AnimatableData {
        get { inner.animatableData }
        set { inner.animatableData = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path(rect)
        let r = CGRect(x: rect.minX + insets.leading, y: rect.minY + insets.top,
                       width: rect.width - insets.leading - insets.trailing,
                       height: rect.height - insets.top - insets.bottom)
        p.addPath(inner.path(in: r))
        return p
    }
}

/// The panel outline at any point between the tab and the full panel.
/// The tab first widens away from the edge, then lengthens along it.
struct PanelMorphShape: Shape {
    var edge: ScreenEdge
    var from: CGRect
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let p = max(0, progress)
        let across = PanelRoot.ramp(p, 0, 0.7)    // away from the edge
        let along = PanelRoot.ramp(p, 0.12, 1)    // along the edge
        let start = from == .zero ? rect : TabController.outline(of: from, edge: edge)
        func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

        let tx = edge == .bottom ? along : across
        let ty = edge == .bottom ? across : along
        let current = CGRect(x: lerp(start.minX, rect.minX, tx),
                             y: lerp(start.minY, rect.minY, ty),
                             width: lerp(start.width, rect.width, tx),
                             height: lerp(start.height, rect.height, ty))
        return NotchShape(edge: edge,
                          radius: lerp(TabController.cornerRadius, PanelLayout.radius, across),
                          flare: lerp(TabController.flare, PanelLayout.flare, along))
            .path(in: current)
    }
}

struct PanelContent: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState

    var body: some View {
        // On a 4 pt scale, by what belongs together: the week title sits close to its strip (12),
        // the day's list starts a new block (32), and "Nueva tarea" closes it (16).
        VStack(spacing: 0) {
            PanelHeader().zIndex(1)  // its buttons' bubbles go over what is below
            if let query = ui.search, !query.trimmingCharacters(in: .whitespaces).isEmpty {
                SearchResults(query: query).transition(.opacity).padding(.top, 24)
            } else {
                WeekStrip()
                    .padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.card))
                    .padding(.top, 12)
                TaskList().padding(.top, 32)
            }
            NewTaskBar().padding(.top, 16)
        }
    }
}

struct NewTaskBar: View {
    @EnvironmentObject private var ui: UIState
    @State private var hovering = false

    var body: some View {
        Button {
            ui.newTask()
        } label: {
            // The main action: a solid black button, like the reference's "Continue".
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 14, weight: .semibold))
                Text("Nueva tarea").font(.system(size: 15 * Font.textScale, weight: .semibold))
                Text("⌘N").font(.system(size: 12 * Font.textScale, weight: .medium)).opacity(0.55)
            }
            .foregroundStyle(Palette.onAccent)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(Capsule().fill(Palette.accent).opacity(hovering ? 0.88 : 1))
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .keyboardShortcut("n", modifiers: .command)
    }
}

struct PanelHeader: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @EnvironmentObject private var layout: PanelLayout
    @State private var launchAtLogin = LoginItem.isEnabled
    @State private var moreOpen = false
    @State private var shortcutsOpen = false
    @State private var claudeOpen = false
    @State private var aboutOpen = false
    @AppStorage(PomodoroTab.shownKey) private var showPomodoro = true

    var body: some View {
        let title = ui.monthView ? Cal.monthTitleParts(ui.focusDay) : Cal.weekTitle(weekStart: ui.weekStart)
        VStack(spacing: 24) {
            HStack(spacing: 8) {
                // Opened from a project's tab: that project, and only a way to take it off the edge.
                if let project = layout.project.flatMap({ store.project($0.id) }) {
                    ProjectIcon(project: project, size: 16)
                    Text(project.name)
                        .font(.system(size: 18 * Font.textScale, weight: .semibold))
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    IconButton(symbol: "pin.slash", label: "Quitar del borde") {
                        layout.closeInPuff()  // first, while its tab is still there to shrink into
                        store.toggleDocked(project.id)
                    }
                } else {
                    mainBar
                }
            }
            .animation(Motion.snappy, value: ui.search == nil)
            HStack(alignment: .center) {
                // Where the strip is, for moving around: below the day's own heading, which is what is read.
                (Text(title.range).font(.system(size: 16 * Font.textScale, weight: .medium)).foregroundColor(Palette.textPrimary)
                 + Text(" \(title.year)").font(.system(size: 16 * Font.textScale, weight: .regular)).foregroundColor(Palette.textSecondary))
                    .contentTransition(.opacity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .animation(Motion.spring, value: ui.weekStart)
                Spacer()
                HStack(spacing: 2) {
                    IconButton(symbol: "calendar", label: ui.monthView ? "Ver semana" : "Ver mes", active: ui.monthView, tip: true) {
                        ui.weekDirection = 0  // opening or closing the month, not moving: no slide
                        withAnimation(Motion.spring) { ui.monthView.toggle() }
                    }
                    IconButton(symbol: "chevron.left", label: ui.monthView ? "Mes anterior" : "Semana anterior") {
                        withAnimation(Motion.spring) { ui.monthView ? ui.shiftMonth(-1) : ui.shiftWeek(-1) }
                    }
                    TodayButton()
                    IconButton(symbol: "chevron.right", label: ui.monthView ? "Mes siguiente" : "Semana siguiente") {
                        withAnimation(Motion.spring) { ui.monthView ? ui.shiftMonth(1) : ui.shiftWeek(1) }
                    }
                }
            }
        }
    }

    /// Logo, search, tasks with no date and the "…" menu.
    @ViewBuilder
    private var mainBar: some View {
        if ui.search != nil {
            SearchField().transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .trailing)))
        } else {
            KuboWordmark(horizontal: true)
                .fill(Palette.accent)
                .frame(width: 61, height: 19.4)
                .accessibilityLabel("Kubo")
            Spacer()
            IconButton(symbol: "magnifyingglass", label: "Buscar") {
                withAnimation(Motion.snappy) { ui.search = "" }
            }
            .keyboardShortcut("f", modifiers: .command)
        }
        IconButton(symbol: "tray", label: "Ver tareas sin fecha", tip: true) {
            withAnimation(Motion.spring) {
                ui.search = nil
                ui.selection = .undated
            }
        }
        IconButton(symbol: "clock", label: showPomodoro ? "Ocultar pomodoro" : "Mostrar pomodoro",
                   active: showPomodoro, tip: true) {
            showPomodoro.toggle()
            if showPomodoro { layout.close() }  // so it is seen coming out of the edge
        }
        moreMenu
    }

    /// In the panel's style, like the chips' lists.
    private var moreMenu: some View {
        IconButton(symbol: "ellipsis", label: "Más opciones") { moreOpen = true }
            .popover(isPresented: $moreOpen, arrowEdge: .bottom) {
                VStack(spacing: 2) {
                    item(String(localized: "Tareas completadas")) { withAnimation(Motion.spring) { ui.showHistory = true } }
                    item(String(localized: "Gestionar proyectos")) { withAnimation(Motion.spring) { ui.showProjects = true } }
                    item(String(localized: "Atajos de teclado")) { shortcutsOpen = true }
                    item(String(localized: "Usar con Claude")) { claudeOpen = true }
                    Divider().overlay(Palette.separator).padding(.vertical, 4)
                    setting("Abrir al iniciar sesión") {
                        Toggle("Abrir al iniciar sesión", isOn: Binding(
                            get: { launchAtLogin },
                            set: { LoginItem.set($0); launchAtLogin = LoginItem.isEnabled }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(Palette.switchOn)
                    }
                    setting("Idioma") {
                        let chosen = AppLanguage.current.map { String($0.prefix(2)) }
                        ChipMenu(label: "Idioma",
                                 title: AppLanguage.options.first { $0.code == chosen }?.name ?? AppLanguage.options[0].name,
                                 options: AppLanguage.options.map { option in
                                     .init(title: option.name, selected: option.code == chosen) { AppLanguage.set(option.code) }
                                 })
                    }
                    Divider().overlay(Palette.separator).padding(.vertical, 4)
                    item(String(localized: "Borrar todo…")) { confirmDeleteEverything() }
                    item(String(localized: "Acerca de Kubo")) { aboutOpen = true }
                    item(String(localized: "Salir de Kubo")) { NSApp.terminate(nil) }
                }
                .padding(6)
                .frame(width: 260)
                .presentationBackground(Palette.panel)
            }
            .background {
                Color.clear.popover(isPresented: $shortcutsOpen, arrowEdge: .bottom) {
                    ShortcutsList().presentationBackground(Palette.panel)
                }
                Color.clear.popover(isPresented: $claudeOpen, arrowEdge: .bottom) {
                    ClaudeGuide().presentationBackground(Palette.panel)
                }
                Color.clear.popover(isPresented: $aboutOpen, arrowEdge: .bottom) {
                    AboutKubo().presentationBackground(Palette.panel)
                }
            }
    }

    private func item(_ title: String, _ action: @escaping () -> Void) -> some View {
        // After the popover closes, so an alert or a new page doesn't open under it.
        ListRow(title: title, selected: false) { moreOpen = false; DispatchQueue.main.async(execute: action) }
    }

    private func setting(_ title: LocalizedStringKey, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title).font(.system(size: 14 * Font.textScale)).foregroundStyle(Palette.textPrimary)
            Spacer()
            control()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 30)
    }

    /// Two confirmations in a row before anything is deleted.
    private func confirmDeleteEverything() {
        let count = store.tasks.count
        let first = NSAlert()
        first.alertStyle = .warning
        first.messageText = String(localized: "¿Borrar todas las tareas?")
        first.informativeText = count == 1
            ? String(localized: "Se borrará 1 tarea, tus proyectos y todas las notas de voz.")
            : String(localized: "Se borrarán \(count) tareas, tus proyectos y todas las notas de voz.")
        first.addButton(withTitle: String(localized: "Continuar"))
        first.addButton(withTitle: String(localized: "Cancelar"))
        guard first.runModal() == .alertFirstButtonReturn else { return }

        let second = NSAlert()
        second.alertStyle = .critical
        second.messageText = String(localized: "¿Seguro? No se puede deshacer.")
        second.informativeText = String(localized: "También se borran las copias de seguridad. Kubo quedará vacía.")
        let destroy = second.addButton(withTitle: String(localized: "Borrar todo"))
        destroy.hasDestructiveAction = true
        let cancel = second.addButton(withTitle: String(localized: "Cancelar"))
        cancel.keyEquivalent = "\r"
        destroy.keyEquivalent = ""
        guard second.runModal() == .alertFirstButtonReturn else { return }

        ui.projectFilter = []
        ui.draft = nil
        withAnimation(Motion.spring) { store.deleteEverything() }
    }
}

private struct TodayButton: View {
    @EnvironmentObject private var ui: UIState
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(Motion.spring) { ui.goToday() }
        } label: {
            Text("Hoy")
                .font(.system(size: 13 * Font.textScale, weight: .medium))
                .foregroundStyle(Palette.textPrimary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background(Capsule().fill(hovering ? Palette.cardHover : Palette.control))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .keyboardShortcut("t", modifiers: .command)
        .help("Ir a hoy (⌘T)")
    }
}

/// Project filter. When on it says which projects, with a × to clear it.
struct FilterButton: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState
    @State private var hovering = false

    private var summary: String? {
        var parts: [String] = []
        if ui.projectFilter.count == 1, let p = ui.projectFilter.first.flatMap(store.project) {
            parts.append(p.name)
        } else if !ui.projectFilter.isEmpty {
            parts.append(String(localized: "\(ui.projectFilter.count) proyectos"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        let active = summary != nil
        HStack(spacing: 0) {
            Button {
                ui.showProjectPicker.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 12, weight: .medium))
                    Text(summary ?? String(localized: "Filtrar")).lineLimit(1).truncationMode(.tail)
                }
                .padding(.leading, 10)
                .padding(.trailing, active ? 4 : 10)
                .frame(height: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .keyboardShortcut("p", modifiers: .command)
            .help("Filtrar por proyecto (⌘P)")
            .accessibilityLabel(summary.map { String(localized: "Filtro: \($0)") } ?? String(localized: "Filtrar"))

            if active {
                Button {
                    withAnimation(Motion.spring) { ui.projectFilter = [] }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help("Quitar filtro")
                .accessibilityLabel("Quitar filtro")
                .transition(.opacity)
            }
        }
        .font(.system(size: 13 * Font.textScale, weight: active ? .semibold : .regular))
        .foregroundStyle(active ? Palette.accentText : Palette.textSecondary)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(active ? Palette.accentBg : (hovering ? Palette.cardHover : Palette.control)))
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .animation(Motion.snappy, value: summary)
        .popover(isPresented: $ui.showProjectPicker, arrowEdge: .bottom) {
            ProjectPicker()
                .environmentObject(store)
                .environmentObject(ui)
        }
    }
}

/// Every keyboard shortcut in Kubo, from the "…" menu.
private struct ShortcutsList: View {
    private let shortcuts: [(keys: String, action: LocalizedStringKey)] = [
        ("⌃⌘K", "Abrir o cerrar el panel, desde cualquier app"),
        ("⌘N", "Nueva tarea (o proyecto, en Gestionar proyectos)"),
        ("⌘↩", "Guardar la tarea"),
        ("⌘E", "Editar la tarea abierta"),
        ("⌘F", "Buscar"),
        ("⌘P", "Filtrar por proyecto"),
        ("⌘T", "Ir a hoy"),
        ("⌘Z", "Deshacer el borrado de una tarea"),
        ("Esc", "Cerrar el formulario, la búsqueda, la página o el panel"),
        ("⌘Q", "Salir de Kubo"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Atajos de teclado")
                .font(.wHeadline)
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(shortcuts.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(shortcuts[i].keys)
                            .font(.system(size: 13 * Font.textScale, weight: .semibold))
                            .foregroundStyle(Palette.textPrimary)
                            .frame(width: 44 * Font.textScale, alignment: .leading)
                        Text(shortcuts[i].action)
                            .font(.system(size: 13 * Font.textScale))
                            .foregroundStyle(Palette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}

/// The app's icon, name, version and a link to its code, from the "…" menu.
private struct AboutKubo: View {
    private let info = Bundle.main.infoDictionary ?? [:]

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
                .padding(.bottom, 10)
            Text(verbatim: "Kubo")
                .font(.system(size: 30 * Font.textScale, weight: .semibold, design: .serif))
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Versión \(info["CFBundleShortVersionString"] as? String ?? "") (\(info["CFBundleVersion"] as? String ?? ""))")
                .font(.wBody)
                .foregroundStyle(Palette.textSecondary)
            Button("Ver en GitHub") { NSWorkspace.shared.open(URL(string: "https://github.com/dvecan/kubo")!) }
                .buttonStyle(CapsuleButtonStyle(prominent: false, wide: true))
                .padding(.top, 18)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 28)
        .frame(width: 300)
    }
}

/// What Claude can do with Kubo through kubo-mcp, and how to connect it, from the "…" menu.
private struct ClaudeGuide: View {

    private let abilities: [LocalizedStringKey] = [
        "Añadir, editar, programar, completar y borrar tareas, también varias a la vez",
        "Buscar tareas y ver las que has completado",
        "Mover lo atrasado a otro día y duplicar tareas",
        "Leer tus notas de voz y los archivos adjuntos",
        "Gestionar proyectos y ordenar las tareas de un día",
        "Empezar un pomodoro",
        "Enseñarte un día o una tarea en Kubo",
        "Ver estadísticas y exportar días en Markdown",
        "Borrar las tareas completadas hace tiempo",
        "Deshacer sus últimos cambios mientras Kubo esté abierta",
    ]
    private let guided: [LocalizedStringKey] = [
        "Planificar el día o la semana con tu calendario",
        "Preparar el resumen para la daily",
        "Hacer la revisión de la semana",
        "Limpiar la lista: programar, unir o borrar lo que se acumula",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Usar con Claude")
                .font(.wHeadline)
                .foregroundStyle(Palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            section("Puedes pedirle que", abilities)
            section("Y te guía para", guided)
            Button("Instalar en Claude") { install() }
                .buttonStyle(CapsuleButtonStyle(prominent: true, wide: true))
        }
        .padding(20)
        .frame(width: 400)
    }

    /// Opens the Kubo.mcpb that ships inside the app: Claude asks to install it. Without the Claude app, its download page.
    private func install() {
        guard let mcpb = Bundle.main.url(forResource: "Kubo", withExtension: "mcpb"),
              NSWorkspace.shared.urlForApplication(toOpen: mcpb) != nil else {
            NSWorkspace.shared.open(URL(string: "https://claude.ai/download")!)
            return
        }
        NSWorkspace.shared.open(mcpb)
    }

    private func section(_ title: LocalizedStringKey, _ lines: [LocalizedStringKey]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13 * Font.textScale, weight: .semibold))
                .foregroundStyle(Palette.textPrimary)
            ForEach(lines.indices, id: \.self) { i in
                Text(lines[i])
                    .font(.system(size: 13 * Font.textScale))
                    .foregroundStyle(Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 12)
                    .overlay(alignment: .topLeading) { Text("·").foregroundStyle(Palette.textSecondary) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The question of a `Confirmation`, in the panel's style.
private struct ConfirmationCard: View {
    let confirmation: Confirmation
    @EnvironmentObject private var ui: UIState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(confirmation.title)
                .font(.wHeadline)
                .foregroundStyle(Palette.textPrimary)
            Text(confirmation.message)
                .font(.wBody)
                .foregroundStyle(Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Cancelar") { ui.confirmation = nil }
                    .buttonStyle(CapsuleButtonStyle(prominent: false, wide: true))
                Button(confirmation.action) {
                    ui.confirmation = nil
                    confirmation.run()
                }
                .buttonStyle(CapsuleButtonStyle(prominent: true, wide: true))
            }
            .padding(.top, 12)
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.panel))
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.card))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// "Tarea eliminada · Deshacer" for a few seconds after a delete; ⌘Z does the same outside the form.
private struct UndoToast: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState

    var body: some View {
        ZStack {
            if let task = store.deleted?.task {
                HStack(spacing: 12) {
                    Text("Tarea eliminada")
                        .font(.system(size: 13 * Font.textScale, weight: .medium))
                        .foregroundStyle(Palette.panel)
                    Button("Deshacer") { withAnimation(Motion.spring) { store.undoDelete() } }
                        .buttonStyle(PressStyle())
                        .font(.system(size: 13 * Font.textScale, weight: .semibold))
                        .foregroundStyle(Palette.onAccent)
                        .keyboardShortcut(ui.draft == nil ? KeyboardShortcut("z", modifiers: .command) : nil)
                        .help("⌘Z")
                }
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(Capsule().fill(Palette.textPrimary))
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                .transition(Motion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .task(id: task.id) {
                    AccessibilityNotification.Announcement(String(localized: "Tarea eliminada. ⌘Z para deshacer")).post()
                    try? await Task.sleep(for: .seconds(6))
                    withAnimation(Motion.spring) { store.forgetDeleted(task.id) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Tarea eliminada")
            }
        }
        .animation(Motion.spring, value: store.deleted?.task.id)
    }
}
