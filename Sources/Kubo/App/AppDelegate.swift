import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) static var shared: AppDelegate!

    let store: Store
    let ui = UIState()
    private var tab: TabController!
    private var panel: PanelController!
    private let projectTabs = ProjectTabs()
    /// The project whose tab the open panel grew from; nil for the Kubo tab.
    private var openedFrom: UUID?
    private var cancellables = Set<AnyCancellable>()
    private var clock: Timer?
    private var currentDay = Cal.today

    override init() {
        store = Store(demo: CommandLine.arguments.contains("--demo"))
        super.init()
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()

        panel = PanelController(store: store, ui: ui)
        tab = TabController()
        tab.onClick = { [weak self] in self?.togglePanel() }
        tab.onPlus = { [weak self] in self?.newTaskToday() }
        // When the Kubo tab is let go, the project tabs slide to their places next to it.
        tab.onDragChanged = { [weak self] dragging in
            if !dragging { self?.layoutProjectTabs(animated: true) }
        }
        projectTabs.onReorder = { [weak self] ids in self?.store.reorderProjects(ids) }
        projectTabs.onOpen = { [weak self] id in self?.openPanel(project: id) }
        projectTabs.onUndock = { [weak self] id in self?.store.toggleDocked(id) }
        projectTabs.onNewTask = { [weak self] id in self?.openPanel(project: id, newTask: true) }
        // The panel shrinks back into the tab it came from, which shows at once; the rest appear after.
        panel.onClose = { [weak self] in
            guard let self else { return }
            tab.show(animated: openedFrom != nil)
            projectTabs.reveal(except: openedFrom)
            openedFrom = nil
        }
        panel.restingTabRect = { [weak self] in
            guard let self else { return nil }
            if let id = openedFrom, let rect = projectTabs.restingRect(id) { return rect }
            return tab.restingScreenRect
        }

        store.$tasks
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshBadge() }
            .store(in: &cancellables)
        store.$projects
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.layoutProjectTabs(animated: true) }
            .store(in: &cancellables)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layoutProjectTabs() }
        }

        // The demo must not touch the real reminders or the login item.
        if !CommandLine.arguments.contains("--demo") {
            Reminders.shared.setUp(store: store)
            store.onTaskChange = { id, task in Reminders.shared.sync(id: id, task: task) }
            LoginItem.enableOnFirstLaunch()
        }

        // The app starts collapsed: only the tab is shown.
        tab.show()
        refreshBadge()

        clock = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkDayChange() }
        }
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.timeZoneChanged() }
        }

        if CommandLine.arguments.contains("--open") { openPanel() }
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--snapshots"), i + 1 < CommandLine.arguments.count {
            takeSnapshots(into: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
        }
        #endif
    }

    #if DEBUG
    /// Debug only: renders the main states in light and dark mode, then quits.
    private func takeSnapshots(into dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        tab.snapshots(into: dir)
        let vf = tab.screen.visibleFrame
        projectTabs.layout(store.projects, counts: projectCounts(), after: CGRect(x: vf.maxX - 42, y: vf.midY, width: 42, height: 132),
                           edge: .right, screen: tab.screen)
        projectTabs.snapshots(into: dir, name: "right")
        layoutProjectTabs()
        projectTabs.snapshots(into: dir, name: tab.edge.rawValue)
        for scheme in [ColorScheme.light, .dark] {
            let picker = HStack(alignment: .top, spacing: 20) {
                VStack(spacing: 2) {
                    ForEach(store.projects.prefix(4)) { p in
                        ProjectPickerRow(project: p, selected: p.docked, count: self.store.pendingCount(project: p.id), toggle: {}, pin: {})
                    }
                }
                .frame(width: 300)
                ProjectStylePicker(project: store.projects[0])
            }
            .environmentObject(store).padding(10).background(Palette.panel).environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: picker)
            renderer.scale = 2
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) {
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("style-\(scheme == .light ? "light" : "dark").png"))
            }
        }
        let steps: [(String, () -> Void)] = [
            ("list", { self.ui.goToday() }),
            ("tomorrow", { self.ui.selection = .day(Cal.add(days: 1, to: Cal.today)) }),
            ("undated", { self.ui.selection = .undated }),
            ("completed", { self.ui.goToday(); self.ui.showCompleted = true }),
            ("detail", { self.ui.showCompleted = false; self.ui.detail = self.store.tasks.first?.id }),
            ("form", { if let t = self.store.tasks.first { self.ui.edit(t) } }),
            ("new", { self.ui.draft = nil; self.ui.newTask() }),
            ("history", { self.ui.draft = nil; self.ui.detail = nil; self.ui.showHistory = true }),
            ("undo", { self.ui.showHistory = false; self.ui.draft = nil; self.ui.detail = nil; if let t = self.store.tasks.last { self.store.delete(t.id) } }),
        ]
        var queue: [(String, () -> Void)] = []
        // The snapshots switch the appearance; give the user's choice back when they end.
        let savedAppearance = UserDefaults.standard.string(forKey: "appearance")
        for mode in ["light", "dark"] {
            queue.append(("mode-\(mode)", {
                UserDefaults.standard.set(mode, forKey: "appearance")
                self.applyAppearance()
                self.ui.draft = nil
                self.ui.detail = nil
                self.store.undoDelete()
            }))
            queue += steps.map { name, step in ("\(mode)-\(name)", step) }
            // Stages of the tab turning into the panel.
            for stage in [8, 25, 50, 75] {
                queue.append(("\(mode)-morph-\(stage)", {
                    self.ui.draft = nil
                    self.panel.debugMorph(CGFloat(stage) / 100)
                }))
            }
            queue.append(("mode-reset-\(mode)", {
                self.panel.debugMorph(nil)
            }))
        }
        var index = 0
        func next() {
            guard index < queue.count else {
                UserDefaults.standard.set(savedAppearance, forKey: "appearance")
                NSApp.terminate(nil)
                return
            }
            let (name, step) = queue[index]
            index += 1
            step()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if !name.hasPrefix("mode-") { self.panel.snapshot(to: dir.appendingPathComponent("\(name).png")) }
                next()
            }
        }
        if !panel.isOpen { openPanel() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { next() }
    }
    #endif

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPanel()
        return false
    }

    func togglePanel() {
        if panel.isOpen { return panel.close() }
        openPanel()
    }

    /// The tab's plus: the panel opens on a new task for today.
    func newTaskToday() {
        if ui.draft == nil {
            ui.goToday()
            ui.newTask()
        }
        openPanel()
    }

    func openPanel(editing task: TodoTask? = nil) {
        if let task { ui.edit(task) }
        if panel.isOpen {
            panel.focus()
            return
        }
        panel.open(from: tab.screenRect, edge: tab.edge, badge: tab.model.badge, screen: tab.screen)
        tab.hide()
        projectTabs.setHidden(true)
    }

    /// From a project tab: the panel shows that project's pending tasks for today.
    /// With `newTask`, it opens on a new task for today in that project.
    func openPanel(project id: UUID, newTask: Bool = false) {
        ui.space = nil
        ui.projectFilter = [id]
        if ui.draft == nil {
            ui.goToday()
            if newTask { ui.newTask() }  // takes the project from the filter
        }
        guard !panel.isOpen, let rect = projectTabs.restingRect(id), let project = store.project(id) else { return openPanel() }
        openedFrom = id
        panel.open(from: rect, edge: tab.edge, badge: projectCounts()[id] ?? 0, screen: tab.screen, project: project)
        tab.hide()
        projectTabs.setHidden(true)
    }

    private func layoutProjectTabs(animated: Bool = false) {
        guard let tab = tab else { return }
        projectTabs.layout(store.projects, counts: projectCounts(), after: tab.restingScreenRect, edge: tab.edge, screen: tab.screen, animated: animated)
    }

    func applyAppearance() { panel.applyAppearance() }

    private func refreshBadge() {
        let today = Cal.today
        tab.model.badge = store.tasks.filter { !$0.isDone && $0.day == today }.count
        layoutProjectTabs(animated: true)
    }

    /// Today's pending tasks per project, like the Kubo tab's count.
    private func projectCounts() -> [UUID: Int] {
        let today = Cal.today
        var counts: [UUID: Int] = [:]
        for task in store.tasks where !task.isDone && task.day == today {
            for id in task.projectIDs { counts[id, default: 0] += 1 }
        }
        return counts
    }

    /// Moves saved days to the new zone, reschedules reminders and shows the new today.
    private func timeZoneChanged() {
        store.timeZoneChanged()
        Reminders.shared.resyncAll()
        currentDay = Cal.today
        if ui.draft == nil { ui.goToday() }
        refreshBadge()
    }

    private func checkDayChange() {
        guard Cal.today != currentDay else { return }
        let wasOnToday = ui.selection == .day(currentDay)
        currentDay = Cal.today
        store.backUpDaily()
        if wasOnToday && ui.draft == nil { ui.goToday() }
        refreshBadge()
    }
}

/// A minimal main menu so copy, paste and undo work in text fields.
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "Salir de Kubo"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: String(localized: "Edición"))
        edit.addItem(withTitle: String(localized: "Deshacer"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: String(localized: "Rehacer"), action: Selector(("redo:")), keyEquivalent: "z")
            .keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: String(localized: "Cortar"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: String(localized: "Copiar"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: String(localized: "Pegar"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: String(localized: "Seleccionar todo"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        return main
    }
}
