import SwiftUI

struct PanelRoot: View {
    let close: () -> Void
    @EnvironmentObject private var layout: PanelLayout
    @EnvironmentObject private var ui: UIState
    @EnvironmentObject private var store: Store
    @Environment(\.colorScheme) private var colorScheme

    private var shape: PanelMorphShape {
        PanelMorphShape(edge: layout.edge, from: layout.tabRect, progress: layout.progress)
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Drawn shadow, only outside the panel, so nothing shows along the screen edge.
            shape.fill(Color.black)
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.55 : 0.2), radius: 16, x: 0, y: 6)
                .padding(layout.margins)
                .mask(OutsideShape(inner: shape, insets: layout.margins).fill(style: FillStyle(eoFill: true)))
                .opacity(Double(Self.ramp(layout.progress, 0, 0.4)))
                .allowsHitTesting(false)
            panel.padding(layout.margins)
        }
    }

    private var panel: some View {
        let p = layout.progress
        return ZStack(alignment: .topLeading) {
            // Starts as the black tab and turns into the panel colour as it grows.
            shape.fill(Palette.panel)
            shape.fill(Palette.tabBg).opacity(Double(1 - Self.ramp(p, 0.15, 0.75)))
            // Soft hairline instead of a hard border.
            // Light mode only: on the black panel any light edge would read as a grey line.
            if colorScheme == .light {
                shape.openOutline.stroke(Palette.hairline, lineWidth: 0.5)
            }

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
                } else {
                    PanelContent()
                        .transition(Motion.slide(.leading))
                }
            }
            .overlay(alignment: .bottom) { UndoToast().padding(.bottom, 48) }
            .tint(Palette.switchOn)  // switches in black, not the system blue
            .padding(layout.insets)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(Double(Self.ramp(p, 0.4, 0.9)))
            .offset(contentOffset(p))
            .clipShape(shape)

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

            // Esc closes the form, then the details, then the completed list, then the panel.
            Button("") {
                if ui.draft != nil { ui.draft = nil } else if ui.detail != nil { ui.detail = nil }
                else if ui.showHistory { ui.showHistory = false } else { close() }
            }
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .animation(Motion.spring, value: ui.draft?.id)
        .animation(Motion.spring, value: ui.detail)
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
    /// Leave out the side along the screen edge.
    var open = false

    /// The same outline without the side along the screen edge, for the hairline.
    var openOutline: PanelMorphShape {
        var copy = self
        copy.open = true
        return copy
    }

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
                          flare: lerp(TabController.flare, PanelLayout.flare, along),
                          open: open)
            .path(in: current)
    }
}

struct PanelContent: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var ui: UIState

    var body: some View {
        VStack(spacing: 20) {
            PanelHeader()
            WeekStrip()
            TaskList()
            NewTaskBar()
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
                Text("Nueva tarea").font(.system(size: 15, weight: .semibold))
                Text("⌘N").font(.system(size: 12, weight: .medium)).opacity(0.55)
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
    @AppStorage("appearance") private var appearance = Appearance.system.rawValue
    @State private var launchAtLogin = LoginItem.isEnabled

    var body: some View {
        let title = Cal.weekTitle(weekStart: ui.weekStart)
        VStack(spacing: 16) {
            HStack {
                KuboWordmark(horizontal: true)
                    .fill(Palette.textPrimary)
                    .frame(width: 61, height: 19.4)
                    .accessibilityLabel("Kubo")
                Spacer()
                moreMenu
            }
            HStack(alignment: .center) {
                (Text(title.range).font(.system(size: 24, weight: .bold)).foregroundColor(Palette.textPrimary)
                 + Text(" \(title.year)").font(.system(size: 24, weight: .regular)).foregroundColor(Palette.textSecondary))
                    .contentTransition(.opacity)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .animation(Motion.spring, value: ui.weekStart)
                Spacer()
                HStack(spacing: 2) {
                    IconButton(symbol: "chevron.left", label: "Semana anterior") {
                        withAnimation(Motion.spring) { ui.shiftWeek(-1) }
                    }
                    TodayButton()
                    IconButton(symbol: "chevron.right", label: "Semana siguiente") {
                        withAnimation(Motion.spring) { ui.shiftWeek(1) }
                    }
                }
            }
        }
    }

    private var moreMenu: some View {
        IconButton(symbol: "ellipsis", label: "Más opciones") { showMoreMenu() }
    }

    /// A native menu, opened under the pointer.
    private func showMoreMenu() {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(title: String(localized: "Tareas completadas")) {
            withAnimation(Motion.spring) { ui.showHistory = true }
        })
        menu.addItem(.separator())
        let login = ClosureMenuItem(title: String(localized: "Abrir al iniciar sesión")) {
            LoginItem.set(!LoginItem.isEnabled)
            launchAtLogin = LoginItem.isEnabled
        }
        login.state = LoginItem.isEnabled ? .on : .off
        menu.addItem(login)

        let appearanceItem = NSMenuItem(title: String(localized: "Apariencia"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for option in Appearance.allCases {
            let item = ClosureMenuItem(title: option.label) {
                appearance = option.rawValue
                AppDelegate.shared.applyAppearance()
            }
            item.state = appearance == option.rawValue ? .on : .off
            sub.addItem(item)
        }
        appearanceItem.submenu = sub
        menu.addItem(appearanceItem)

        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: String(localized: "Borrar todo…")) { confirmDeleteEverything() })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: String(localized: "Salir de Kubo")) { NSApp.terminate(nil) })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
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
                .font(.system(size: 13, weight: .medium))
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

/// One icon per space, to see only work or only personal tasks. The chosen one again shows both.
struct SpaceToggles: View {
    @EnvironmentObject private var ui: UIState

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Space.allCases) { space in
                let on = ui.space == space
                Button {
                    withAnimation(Motion.spring) { ui.space = on ? nil : space }
                } label: {
                    Image(systemName: space.symbol)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(on ? Palette.onAccent : Palette.textSecondary)
                        .frame(width: 30, height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Palette.accent : Palette.control))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .animation(Motion.hover, value: on)
                .help(space == .work ? String(localized: "Solo trabajo") : String(localized: "Solo personal"))
                .accessibilityLabel(space == .work ? String(localized: "Solo trabajo") : String(localized: "Solo personal"))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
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
        .font(.system(size: 13, weight: active ? .semibold : .regular))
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

/// NSMenuItem that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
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
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Palette.panel)
                    Button("Deshacer") { withAnimation(Motion.spring) { store.undoDelete() } }
                        .buttonStyle(PressStyle())
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Palette.toastAction)
                        .keyboardShortcut(ui.draft == nil ? KeyboardShortcut("z", modifiers: .command) : nil)
                        .help("⌘Z")
                }
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(Capsule().fill(Palette.textPrimary))
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                .transition(Motion.reduce ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .task(id: task.id) {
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
