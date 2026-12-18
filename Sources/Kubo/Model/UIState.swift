import Foundation

/// A question asked over the panel before an action, in place of a system alert.
struct Confirmation {
    let title: String
    let message: String
    let action: String
    let run: () -> Void
}

enum DaySelection: Hashable {
    case day(Date)
    case undated
}

/// What the panel is showing. Not saved between launches, except the filters.
@MainActor
final class UIState: ObservableObject {
    @Published var weekStart = Cal.startOfWeek(Date())
    @Published var selection: DaySelection = .day(Cal.today)
    @Published var projectFilter: Set<UUID> = []
    /// Whether the "Completadas" section at the end of the list is unfolded.
    @Published var showCompleted = false
    /// The task being created or edited. When set, the panel shows the form.
    @Published var draft: TodoTask?
    @Published var draftIsNew = false
    /// The task shown read-only. The form, when open, goes on top of it.
    @Published var detail: UUID?
    /// Project groups folded in the list (`nil`: tasks without a project).
    @Published var collapsed: Set<UUID?> = []
    @Published var showProjectPicker = false
    /// The list of every completed task, opened from the "…" menu.
    @Published var showHistory = false
    @Published var showProjects = false
    /// What the search field holds; `nil` while the search is closed.
    @Published var search: String?
    /// Shown over the whole panel, which dims behind it.
    @Published var confirmation: Confirmation?
    /// Set by the open task form: leaves it, asking first if there are changes.
    var leaveDraft: (() -> Void)?
    /// +1 when moving to a later week, -1 to an earlier one (for the slide direction).
    @Published var weekDirection = 1
    /// The date module shows the whole month instead of one week.
    @Published var monthView = false

    /// What one panel was showing (the Kubo panel, or a project's), kept while another one is in use.
    struct Saved {
        var weekStart = Cal.startOfWeek(Date())
        var selection: DaySelection = .day(Cal.today)
        var projectFilter: Set<UUID> = []
        var showCompleted = false
        var draft: TodoTask?
        var draftIsNew = false
        var detail: UUID?
        var collapsed: Set<UUID?> = []
        var showHistory = false
        var showProjects = false
        var search: String?
        var monthView = false
    }

    var saved: Saved {
        get {
            Saved(weekStart: weekStart, selection: selection, projectFilter: projectFilter,
                  showCompleted: showCompleted, draft: draft, draftIsNew: draftIsNew, detail: detail,
                  collapsed: collapsed, showHistory: showHistory, showProjects: showProjects, search: search, monthView: monthView)
        }
        set {
            weekStart = newValue.weekStart; selection = newValue.selection
            projectFilter = newValue.projectFilter; showCompleted = newValue.showCompleted
            draft = newValue.draft; draftIsNew = newValue.draftIsNew; detail = newValue.detail
            collapsed = newValue.collapsed; showHistory = newValue.showHistory; showProjects = newValue.showProjects
            search = newValue.search; monthView = newValue.monthView
            showProjectPicker = false
            confirmation = nil
        }
    }

    /// Asks before deleting `task`; `delete` runs only if the user confirms.
    func confirmDelete(_ task: TodoTask, _ delete: @escaping () -> Void) {
        confirmation = Confirmation(
            title: String(localized: "¿Eliminar «\(task.title)»?"),
            message: String(localized: "Podrás deshacerlo durante unos segundos."),
            action: String(localized: "Eliminar"), run: delete)
    }

    func goToday() { go(to: Cal.today) }

    /// The panel's first screen: today's list, with the filters kept.
    func backToStart() {
        goToday()
        detail = nil
        showHistory = false
        showProjects = false
        search = nil
        monthView = false
    }

    /// Shows the week of `day`, with `day` selected.
    func go(to day: Date) {
        let target = Cal.startOfWeek(day)
        if target != weekStart { weekDirection = target > weekStart ? 1 : -1 }
        weekStart = target
        selection = .day(day)
    }

    /// The day the date module is about: the selected one, or the middle of the week shown.
    var focusDay: Date {
        if case .day(let day) = selection { return day }
        return Cal.add(days: 3, to: weekStart)
    }

    /// Month view's arrows: the same day number in the next or previous month.
    func shiftMonth(_ months: Int) {
        go(to: Cal.cal.date(byAdding: .month, value: months, to: focusDay)!)
    }

    func shiftWeek(_ weeks: Int) {
        weekDirection = weeks > 0 ? 1 : -1
        weekStart = Cal.add(days: 7 * weeks, to: weekStart)
        if case .day(let d) = selection {
            selection = .day(Cal.add(days: 7 * weeks, to: d))
        }
    }

    func newTask() {
        var task = TodoTask()
        if case .day(let d) = selection { task.day = d }
        // Start with the projects the list is filtered by.
        task.projectIDs = Array(projectFilter)
        draft = task
        draftIsNew = true
    }

    func edit(_ task: TodoTask) {
        draft = task
        draftIsNew = false
        if let day = task.day {
            weekStart = Cal.startOfWeek(day)
            selection = .day(day)
        } else {
            selection = .undated
        }
    }
}

extension Store {
    /// Whether a task passes the project filter.
    func passesFilters(_ task: TodoTask, ui: UIState) -> Bool {
        ui.projectFilter.isEmpty || !Set(task.projectIDs).isDisjoint(with: ui.projectFilter)
    }

    func tasks(for selection: DaySelection, done: Bool, ui: UIState) -> [TodoTask] {
        let list = tasks.filter { task in
            guard task.isDone == done, passesFilters(task, ui: ui) else { return false }
            switch selection {
            case .day(let d): return task.day == d
            case .undated: return task.day == nil
            }
        }
        if done {
            return list.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
        }
        // Pending tasks keep the order the user gave them by dragging; new ones go last.
        return list
    }
}

extension Store {
    /// Tasks under their project, in the order of the projects; those without one go last.
    /// A task in several projects goes under the first (the first in `preferring`, if any).
    func byProject(_ tasks: [TodoTask], preferring: Set<UUID> = []) -> [(id: UUID?, project: Project?, tasks: [TodoTask])] {
        var byProject: [UUID?: [TodoTask]] = [:]
        for task in tasks {
            let known = task.projectIDs.filter { project($0) != nil }
            let key = known.first { preferring.contains($0) } ?? known.first
            byProject[key, default: []].append(task)
        }
        var out = projects.compactMap { p in byProject[p.id].map { (id: Optional(p.id), project: Optional(p), tasks: $0) } }
        if let rest = byProject[nil] { out.append((id: nil, project: nil, tasks: rest)) }
        return out
    }

    /// Completed tasks whose title, notes or project name contain `query`,
    /// by the day they were completed, newest first.
    /// With `ui`, only the tasks its project filter lets through.
    func completedByDay(matching query: String = "", ui: UIState? = nil) -> [(day: Date, tasks: [TodoTask])] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let done = tasks
            .filter { task in
                task.isDone && (ui.map { passesFilters(task, ui: $0) } ?? true) && (q.isEmpty
                    || task.title.localizedStandardContains(q)
                    || task.notes.localizedStandardContains(q)
                    || task.projectIDs.contains { project($0)?.name.localizedStandardContains(q) == true })
            }
            .sorted { $0.completedAt! > $1.completedAt! }
        var out: [(day: Date, tasks: [TodoTask])] = []
        for task in done {
            let day = Cal.cal.startOfDay(for: task.completedAt!)
            if out.last?.day == day { out[out.count - 1].tasks.append(task) } else { out.append((day, [task])) }
        }
        return out
    }
}
