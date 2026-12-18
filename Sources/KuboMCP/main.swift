import AppKit
import PDFKit

// kubo-mcp: an MCP server over stdio that lets Claude read Kubo's tasks and search, add, change, schedule, complete, reopen or delete them,
// manage projects, attach files, start a focus, do several changes at once, move what is overdue, duplicate tasks,
// see stats, export days as Markdown, read attached files, clear old completed tasks, undo its changes,
// plan, review or clean up (prompts), and read a day, the week or a project (resources).
// It only reads kubo.json. Changes go as small files to Inbox/, which Kubo applies (at once if it is open,
// otherwise when it opens), so Kubo stays the only writer of its data.

let folder = ProcessInfo.processInfo.environment["KUBO_DIR"].map { URL(fileURLWithPath: $0) }  // for tests
    ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Kubo", isDirectory: true)
let inbox = folder.appendingPathComponent("Inbox", isDirectory: true)

let dayFormat: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f
}()

// MARK: Tools

let idOnly: [String: Any] = ["type": "object", "properties": ["id": ["type": "string"]], "required": ["id"]]
let priorityField: [String: Any] = ["type": "string", "enum": ["none", "low", "medium", "high"]]
let repeatField: [String: Any] = ["type": "string", "enum": ["none", "daily", "weekdays", "weekly", "monthly", "yearly"],
                                   "description": "Completing the task adds the next one. Needs a day."]
let projectsField: [String: Any] = ["type": "array", "items": ["type": "string"], "description": "Project names; a missing one is created"]
let linksField: [String: Any] = [
    "type": "array",
    "description": "Web links, each with an optional name shown instead of the address. A link already on the task gets the new name.",
    "items": ["type": "object", "properties": ["url": ["type": "string"], "name": ["type": "string"]], "required": ["url"]],
]
let focusMinutes = [1, 5, 10, 15, 25, 45, 50, 60, 90]
let reminderField: [String: Any] = ["type": "integer", "minimum": 0, "description": "A reminder this many minutes before the task's time. Needs a day and a time."]
let reminderAtField: [String: Any] = ["type": "string", "description": "A reminder at a fixed moment, yyyy-MM-dd HH:mm, any day. Instead of reminder_minutes_before."]

let tools: [[String: Any]] = [
    [
        "name": "list_tasks",
        "description": "Lists Kubo's pending tasks (with their id, day, time, projects, priority, reminder, repeat, notes, links and voice notes), the tasks without a date, and the projects. Also says today's date. Filter by days or project to read less.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "from": ["type": "string", "description": "yyyy-MM-dd, first day included"],
                "to": ["type": "string", "description": "yyyy-MM-dd, last day included"],
                "project": ["type": "string", "description": "Only this project's tasks"],
                "include_undated": ["type": "boolean", "description": "Also tasks without a date. Default: true, false when from or to is given."],
            ],
        ],
        "annotations": ["readOnlyHint": true],
    ],
    [
        "name": "search_tasks",
        "description": "Finds tasks whose title, notes or project contain the text, pending ones first.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "query": ["type": "string"],
                "include_done": ["type": "boolean", "description": "Also completed tasks. Default true."],
            ],
            "required": ["query"],
        ],
        "annotations": ["readOnlyHint": true],
    ],
    [
        "name": "list_done",
        "description": "Lists the tasks completed between two days, both included, grouped by day. Default: the last 7 days.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "from": ["type": "string", "description": "yyyy-MM-dd"],
                "to": ["type": "string", "description": "yyyy-MM-dd"],
            ],
        ],
        "annotations": ["readOnlyHint": true],
    ],
    [
        "name": "add_task",
        "description": "Adds a task to Kubo. Without a day it goes to the tasks without a date.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "title": ["type": "string"],
                "notes": ["type": "string"],
                "day": ["type": "string", "description": "yyyy-MM-dd"],
                "time": ["type": "string", "description": "HH:mm, only with a day"],
                "priority": priorityField,
                "projects": projectsField,
                "reminder_minutes_before": reminderField,
                "reminder_at": reminderAtField,
                "repeat": repeatField,
                "links": linksField,
            ],
            "required": ["title"],
        ],
    ],
    [
        "name": "schedule_task",
        "description": "Moves a task (id from list_tasks) to a day, optionally at a time. Without a day it goes back to the tasks without a date.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "id": ["type": "string"],
                "day": ["type": "string", "description": "yyyy-MM-dd"],
                "time": ["type": "string", "description": "HH:mm"],
            ],
            "required": ["id"],
        ],
    ],
    [
        "name": "update_task",
        "description": "Changes a task (id from list_tasks). Only the fields given change.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "id": ["type": "string"],
                "title": ["type": "string"],
                "priority": priorityField,
                "notes": ["type": "string", "description": "Replaces the notes"],
                "append_notes": ["type": "string", "description": "Added on a new line at the end of the notes"],
                "links": linksField,
                "remove_links": ["type": "array", "items": ["type": "string"], "description": "Addresses of links to take off"],
                "reminder_minutes_before": reminderField,
                "reminder_at": reminderAtField,
                "remove_reminder": ["type": "boolean"],
                "remove_files": ["type": "array", "items": ["type": "string"], "description": "Names of attached files to take off"],
                "projects": ["type": "array", "items": ["type": "string"], "description": "Replaces the task's projects; a missing one is created. [] takes them all off."],
                "repeat": repeatField,
            ],
            "required": ["id"],
        ],
    ],
    ["name": "complete_task", "description": "Marks a task (id from list_tasks) as done.", "inputSchema": idOnly],
    ["name": "reopen_task", "description": "Marks a completed task (id from search_tasks or list_done) as pending again.", "inputSchema": idOnly],
    [
        "name": "add_project",
        "description": "Creates a project. One with the same name is reused.",
        "inputSchema": ["type": "object", "properties": ["name": ["type": "string"]], "required": ["name"]],
    ],
    [
        "name": "update_project",
        "description": "Renames a project, or pins it to (or unpins it from) the screen edge as its own tab. At most 8 pinned.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "name": ["type": "string", "description": "The project's current name"],
                "new_name": ["type": "string"],
                "pinned": ["type": "boolean"],
            ],
            "required": ["name"],
        ],
    ],
    [
        "name": "delete_project",
        "description": "Deletes a project. Its tasks stay, without that project. Confirm with the user first.",
        "inputSchema": ["type": "object", "properties": ["name": ["type": "string"]], "required": ["name"]],
        "annotations": ["destructiveHint": true],
    ],
    [
        "name": "order_tasks",
        "description": "Puts some tasks, usually those of one day, in a new order. They swap among the places they already had.",
        "inputSchema": [
            "type": "object",
            "properties": ["ids": ["type": "array", "items": ["type": "string"], "description": "Task ids in the new order"]],
            "required": ["ids"],
        ],
    ],
    [
        "name": "attach_file",
        "description": "Copies a file from this Mac into Kubo and attaches it to a task. Only a file the user named.",
        "inputSchema": [
            "type": "object",
            "properties": ["id": ["type": "string"], "path": ["type": "string", "description": "Full path; ~ allowed"]],
            "required": ["id", "path"],
        ],
    ],
    [
        "name": "undo_delete",
        "description": "Brings back the last deleted task, if Kubo still keeps it.",
        "inputSchema": ["type": "object", "properties": [String: Any]()],
    ],
    [
        "name": "batch",
        "description": "Applies several changes at once, in order, after one approval: for example scheduling a whole week or adding all of today's meetings. Each change is a write tool of this server and its arguments. All are checked first; if one is wrong, nothing changes. Confirm with the user first if it deletes anything.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "changes": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": ["tool": ["type": "string"], "arguments": ["type": "object"]],
                        "required": ["tool", "arguments"],
                    ],
                ],
            ],
            "required": ["changes"],
        ],
        "annotations": ["destructiveHint": true],
    ],
    [
        "name": "start_focus",
        "description": "Starts Kubo's pomodoro now.",
        "inputSchema": [
            "type": "object",
            "properties": ["minutes": ["type": "integer", "enum": focusMinutes, "description": "Default 25"]],
        ],
    ],
    [
        "name": "delete_task",
        "description": "Deletes a task (id from list_tasks). Confirm with the user first.",
        "inputSchema": idOnly,
        "annotations": ["destructiveHint": true],
    ],    [
        "name": "read_attachment",
        "description": "Reads a file attached to a task: text, PDF, Word, RTF or HTML as text, images as images.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "id": ["type": "string"],
                "name": ["type": "string", "description": "The file's name, as list_tasks shows it. Needed if the task has several."],
            ],
            "required": ["id"],
        ],
        "annotations": ["readOnlyHint": true],
    ],
    [
        "name": "clear_done",
        "description": "Deletes the tasks completed more than some days ago. Tell the user how many first and confirm. undo_change brings them back while Kubo stays open.",
        "inputSchema": [
            "type": "object",
            "properties": ["older_than_days": ["type": "integer", "minimum": 1, "maximum": 36500, "description": "Default 30"]],
        ],
        "annotations": ["destructiveHint": true],
    ],
    [
        "name": "undo_change",
        "description": "Undoes the last change made through these tools (a whole batch at once), then the one before, up to 20. Tasks the user changed since are left as they are. Kubo forgets the changes when it quits.",
        "inputSchema": ["type": "object", "properties": [String: Any]()],
    ],
    [
        "name": "show_in_kubo",
        "description": "Opens Kubo's panel on a day, or on a task's details, so the user sees it. Give day or id.",
        "inputSchema": [
            "type": "object",
            "properties": ["day": ["type": "string", "description": "yyyy-MM-dd"], "id": ["type": "string", "description": "A task id"]],
        ],
    ],
    [
        "name": "reschedule_overdue",
        "description": "Moves every pending task from a past day to today, or to another day, keeping its time.",
        "inputSchema": [
            "type": "object",
            "properties": ["day": ["type": "string", "description": "yyyy-MM-dd, today or later. Default today."]],
        ],
    ],
    [
        "name": "duplicate_task",
        "description": "Adds a copy of a task with its notes, links, projects, priority and reminder, on its day or another. Files, voice note and repeat aren't copied.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "id": ["type": "string"],
                "day": ["type": "string", "description": "yyyy-MM-dd. Default: the task's day"],
                "time": ["type": "string", "description": "HH:mm. Default: the task's time"],
            ],
            "required": ["id"],
        ],
    ],
    [
        "name": "stats",
        "description": "Tasks completed per week and per project, how many were done after their day, and what is overdue now.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "from": ["type": "string", "description": "yyyy-MM-dd. Default: Monday 3 weeks ago"],
                "to": ["type": "string", "description": "yyyy-MM-dd. Default today"],
            ],
        ],
        "annotations": ["readOnlyHint": true],
    ],
    [
        "name": "export",
        "description": "Returns the tasks of a range of days as Markdown, grouped by day, ready to paste in a document or a chat.",
        "inputSchema": [
            "type": "object",
            "properties": [
                "from": ["type": "string", "description": "yyyy-MM-dd. Default: this Monday"],
                "to": ["type": "string", "description": "yyyy-MM-dd. Default: this Sunday"],
                "include_done": ["type": "boolean", "description": "Default true"],
                "project": ["type": "string", "description": "Only this project's tasks"],
            ],
        ],
        "annotations": ["readOnlyHint": true],
    ],
]

struct ToolError: Error { let message: String }

/// Kubo's tasks and project names, read from kubo.json. `nil` when Kubo has no data yet.
func loadData() throws -> (tasks: [[String: Any]], projects: [String: String], pinned: Set<String>)? {
    guard let data = try? Data(contentsOf: folder.appendingPathComponent("kubo.json")) else { return nil }
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw ToolError(message: "Could not read Kubo's data.")
    }
    var names: [String: String] = [:]
    var pinned = Set<String>()
    for p in root["projects"] as? [[String: Any]] ?? [] {
        guard let id = p["id"] as? String else { continue }
        names[id] = p["name"] as? String ?? ""
        if p["docked"] as? Bool == true { pinned.insert(names[id]!) }
    }
    return (root["tasks"] as? [[String: Any]] ?? [], names, pinned)
}

let iso = ISO8601DateFormatter()
func date(_ task: [String: Any], _ key: String) -> Date? { (task[key] as? String).flatMap(iso.date) }

/// One task as a line for Claude, with what it needs to talk about it or change it.
func describe(_ t: [String: Any], _ names: [String: String]) -> String {
    var line = "- [\(t["id"] as? String ?? "")] \(t["title"] as? String ?? "")"
    if let day = date(t, "day") {
        line += " — \(dayFormat.string(from: day))"
        if let m = t["timeMinutes"] as? Int { line += String(format: " %02d:%02d", m / 60, m % 60) }
    }
    let tags = (t["projectIDs"] as? [String] ?? []).compactMap { names[$0] }
    if !tags.isEmpty { line += " (\(tags.joined(separator: ", ")))" }
    if let p = t["priority"] as? Int, (1...3).contains(p) { line += " [priority: \(["", "low", "medium", "high"][p])]" }
    if let before = (t["reminder"] as? [String: Any])?["before"] as? [String: Any], let m = before["minutes"] as? Int {
        line += " [reminder: \(m) min before]"
    } else if let at = ((t["reminder"] as? [String: Any])?["at"] as? [String: Any])?["_0"] as? String, let when = iso.date(from: at) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        line += " [reminder at \(f.string(from: when))]"
    } else if t["reminder"] != nil {
        line += " [reminder]"
    }
    if let rule = t["repeats"] as? String { line += " [repeats: \(rule)]" }
    if let done = date(t, "completedAt") { line += " [done \(dayFormat.string(from: done))]" }
    // For triage: pending tasks that have waited a while without being done.
    if t["completedAt"] == nil, let added = date(t, "createdAt"), added < Date(timeIntervalSinceNow: -14 * 86400) {
        line += " [added \(dayFormat.string(from: added))]"
    }
    if let notes = t["notes"] as? String, !notes.isEmpty { line += "\n  Notes: \(notes)" }
    // Links were bare addresses before they could have a name.
    let links = (t["links"] as? [Any] ?? []).compactMap { link -> String? in
        if let url = link as? String { return url }
        guard let l = link as? [String: Any], let url = l["url"] as? String else { return nil }
        return (l["name"] as? String).map { "\($0) <\(url)>" } ?? url
    }
    if !links.isEmpty { line += "\n  Links: \(links.joined(separator: ", "))" }
    let files = (t["files"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
    if !files.isEmpty { line += "\n  Files: \(files.joined(separator: ", "))" }
    if let audio = t["audio"] as? [String: Any] {
        switch audio["transcript"] as? String {
        case nil: line += "\n  Voice note: not transcribed yet"
        case "": line += "\n  Voice note: nothing could be heard"
        case let text?: line += "\n  Voice note: \(text)"
        }
    }
    return line
}

/// Day first, then time; tasks without a day last.
func moment(_ t: [String: Any]) -> Date {
    date(t, "day").map { $0.addingTimeInterval(Double(t["timeMinutes"] as? Int ?? 0) * 60) } ?? .distantFuture
}

/// Pending tasks, optionally only those of some days or of a project.
func listTasks(_ args: [String: Any]) throws -> String {
    let from = try (args["from"] as? String).map(parseDay)
    let to = try (args["to"] as? String).map(parseDay)
    let ranged = from != nil || to != nil
    let includeUndated = args["include_undated"] as? Bool ?? !ranged
    guard let (tasks, names, pinned) = try loadData() else { return "Kubo has no tasks yet." }
    var pending = tasks.filter { $0["completedAt"] == nil }
    if let project = args["project"] as? String {
        let id = try projectID(project, names)
        pending = pending.filter { ($0["projectIDs"] as? [String] ?? []).contains(id) }
    }
    let dated = pending
        .filter { t in
            guard let day = date(t, "day") else { return false }
            let d = dayFormat.string(from: day)  // compared as text: same format, same order
            return from.map { d >= dayFormat.string(from: $0) } ?? true && to.map { d <= dayFormat.string(from: $0) } ?? true
        }
        .sorted { moment($0) < moment($1) }
    let undated = includeUndated ? pending.filter { $0["day"] == nil } : []
    let weekday = DateFormatter()
    weekday.dateFormat = "EEEE"
    func lines(_ list: [[String: Any]]) -> String { list.isEmpty ? "(none)" : list.map { describe($0, names) }.joined(separator: "\n") }
    var text = """
        Today: \(dayFormat.string(from: Date())) (\(weekday.string(from: Date())))

        Pending with a date\(ranged ? " (\(from.map(dayFormat.string) ?? "…") to \(to.map(dayFormat.string) ?? "…"))" : ""):
        \(lines(dated))
        """
    if includeUndated { text += "\n\nWithout a date:\n\(lines(undated))" }
    text += "\n\nProjects: \(names.values.sorted().map { pinned.contains($0) ? "\($0) (pinned)" : $0 }.joined(separator: ", "))"
    return text
}

func parseDay(_ text: String) throws -> Date {
    guard let day = dayFormat.date(from: text) else { throw ToolError(message: "Days must be yyyy-MM-dd.") }
    return day
}

func searchTasks(_ query: String, includeDone: Bool) throws -> String {
    let q = query.trimmingCharacters(in: .whitespaces)
    guard !q.isEmpty else { throw ToolError(message: "query is required.") }
    guard let (tasks, names, _) = try loadData() else { return "Kubo has no tasks yet." }
    let found = tasks
        .filter { includeDone || $0["completedAt"] == nil }
        .filter { t in
            [t["title"], t["notes"]].compactMap { $0 as? String }.contains { $0.localizedStandardContains(q) }
                || (t["projectIDs"] as? [String] ?? []).contains { names[$0]?.localizedStandardContains(q) == true }
        }
        .sorted { a, b in
            let (aDone, bDone) = (a["completedAt"] != nil, b["completedAt"] != nil)
            return aDone != bDone ? !aDone : moment(a) < moment(b)
        }
    return found.isEmpty ? "No tasks match \"\(q)\"." : found.map { describe($0, names) }.joined(separator: "\n")
}

func listDone(from: String?, to: String?) throws -> String {
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    guard let start = from.map({ dayFormat.date(from: $0) }) ?? cal.date(byAdding: .day, value: -6, to: today),
          let last = to.map({ dayFormat.date(from: $0) }) ?? today,
          let end = cal.date(byAdding: .day, value: 1, to: last) else {
        throw ToolError(message: "from and to must be yyyy-MM-dd.")
    }
    guard let (tasks, names, _) = try loadData() else { return "Kubo has no tasks yet." }
    let done = tasks
        .compactMap { t in date(t, "completedAt").map { (t, $0) } }
        .filter { $0.1 >= start && $0.1 < end }
        .sorted { $0.1 < $1.1 }
    let range = "\(dayFormat.string(from: start)) to \(dayFormat.string(from: last))"
    guard !done.isEmpty else { return "No tasks completed from \(range)." }
    var text = "Completed from \(range):"
    var current = ""
    for (t, when) in done {
        let day = dayFormat.string(from: when)
        if day != current { text += "\n\n\(day)"; current = day }
        text += "\n" + describe(t, names)
    }
    return text
}

/// Weeks start on Monday, as in Kubo.
let weekCal: Calendar = { var c = Calendar.current; c.firstWeekday = 2; return c }()
func startOfToday() -> Date { weekCal.startOfDay(for: Date()) }
func thisWeek() -> (monday: Date, sunday: Date) {
    let monday = weekCal.dateInterval(of: .weekOfYear, for: Date())!.start
    return (monday, weekCal.date(byAdding: .day, value: 6, to: monday)!)
}
func isOverdue(_ t: [String: Any]) -> Bool {
    t["completedAt"] == nil && (date(t, "day").map { $0 < startOfToday() } ?? false)
}
func projectID(_ name: String, _ names: [String: String]) throws -> String {
    guard let id = names.first(where: { $0.value.localizedCaseInsensitiveCompare(name) == .orderedSame })?.key else {
        throw ToolError(message: "There is no project called \(name).")
    }
    return id
}

func stats(_ args: [String: Any]) throws -> String {
    let today = startOfToday()
    let start = try (args["from"] as? String).map(parseDay)
        ?? weekCal.date(byAdding: .weekOfYear, value: -3, to: thisWeek().monday)!
    let last = try (args["to"] as? String).map(parseDay) ?? today
    let end = weekCal.date(byAdding: .day, value: 1, to: last)!
    guard let (tasks, names, _) = try loadData() else { return "Kubo has no tasks yet." }
    let done = tasks.compactMap { t in date(t, "completedAt").map { (t, $0) } }.filter { $0.1 >= start && $0.1 < end }
    var text = "Completed from \(dayFormat.string(from: start)) to \(dayFormat.string(from: last)): \(done.count)"

    var weeks: [Date: Int] = [:]
    for (_, when) in done { weeks[weekCal.dateInterval(of: .weekOfYear, for: when)!.start, default: 0] += 1 }
    var week = weekCal.dateInterval(of: .weekOfYear, for: start)!.start
    text += "\n\nPer week (starting Monday):"
    while week < end {
        text += "\n- \(dayFormat.string(from: week)): \(weeks[week] ?? 0)"
        week = weekCal.date(byAdding: .weekOfYear, value: 1, to: week)!
    }

    var projects: [String: Int] = [:]
    for (t, _) in done {
        let tags = (t["projectIDs"] as? [String] ?? []).compactMap { names[$0] }
        for name in tags.isEmpty ? ["No project"] : tags { projects[name, default: 0] += 1 }
    }
    if !projects.isEmpty {
        text += "\n\nPer project (a task can be in several):"
        for (name, n) in projects.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) {
            text += "\n- \(name): \(n)"
        }
    }

    let late = done.filter { t, when in date(t, "day").map { weekCal.startOfDay(for: when) > $0 } ?? false }
    text += "\n\nCompleted after their day: \(late.count) of \(done.count)"
    let pending = tasks.filter { $0["completedAt"] == nil }
    let overdue = pending.filter(isOverdue).sorted { moment($0) < moment($1) }
    text += "\nPending now: \(pending.count), \(pending.filter { $0["day"] == nil }.count) without a date"
    text += "\nOverdue now: \(overdue.count)"
    if !overdue.isEmpty { text += "\n" + overdue.map { describe($0, names) }.joined(separator: "\n") }
    return text
}

func export(_ args: [String: Any]) throws -> String {
    let start = try (args["from"] as? String).map(parseDay) ?? thisWeek().monday
    let last = try (args["to"] as? String).map(parseDay) ?? thisWeek().sunday
    guard start <= last else { throw ToolError(message: "from must be before to.") }
    let includeDone = args["include_done"] as? Bool ?? true
    guard let (tasks, names, _) = try loadData() else { return "Kubo has no tasks yet." }
    let project = try (args["project"] as? String).map { try projectID($0, names) }
    let (first, final) = (dayFormat.string(from: start), dayFormat.string(from: last))
    // A done task without a day goes on the day it was completed.
    let shown = tasks
        .filter { includeDone || $0["completedAt"] == nil }
        .filter { t in project.map { (t["projectIDs"] as? [String] ?? []).contains($0) } ?? true }
        .compactMap { t -> (String, [String: Any])? in
            guard let when = date(t, "day") ?? date(t, "completedAt") else { return nil }
            let d = dayFormat.string(from: when)
            return d >= first && d <= final ? (d, t) : nil
        }
        .sorted { $0.0 != $1.0 ? $0.0 < $1.0 : moment($0.1) < moment($1.1) }
    guard !shown.isEmpty else { return "Nothing from \(first) to \(final)." }
    let heading = DateFormatter()
    heading.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
    var text = ""
    var current = ""
    for (d, t) in shown {
        if d != current {
            let title = heading.string(from: dayFormat.date(from: d)!)
            text += (current.isEmpty ? "" : "\n") + "**\(title.prefix(1).uppercased() + title.dropFirst())**\n"
            current = d
        }
        var line = "- [\(t["completedAt"] == nil ? " " : "x")] "
        if let m = t["timeMinutes"] as? Int, t["day"] != nil { line += String(format: "%02d:%02d ", m / 60, m % 60) }
        line += t["title"] as? String ?? ""
        let tags = (t["projectIDs"] as? [String] ?? []).compactMap { names[$0] }
        if !tags.isEmpty, project == nil { line += " · " + tags.joined(separator: ", ") }
        let links = (t["links"] as? [Any] ?? []).compactMap { link -> String? in
            if let url = link as? String { return url }
            guard let l = link as? [String: Any], let url = l["url"] as? String else { return nil }
            return (l["name"] as? String).flatMap { $0.isEmpty ? nil : "[\($0)](\(url))" } ?? url
        }
        if !links.isEmpty { line += " — " + links.joined(separator: ", ") }
        text += line + "\n"
    }
    return text
}

/// A file attached to a task, as MCP content: text for documents, an image for pictures.
func readAttachment(_ args: [String: Any]) throws -> [[String: Any]] {
    let id = try taskID(args)
    guard let (tasks, _, _) = try loadData(), let t = tasks.first(where: { $0["id"] as? String == id }) else {
        throw ToolError(message: "There is no task with that id.")
    }
    let files = (t["files"] as? [[String: Any]] ?? []).compactMap { f -> (folder: String, name: String)? in
        guard let folder = f["folder"] as? String, let name = f["name"] as? String else { return nil }
        return (folder, name)
    }
    guard !files.isEmpty else { throw ToolError(message: "That task has no files.") }
    let wanted = args["name"] as? String
    guard let file = wanted.map({ w in files.first { $0.name.localizedCaseInsensitiveCompare(w) == .orderedSame } })
        ?? (files.count == 1 ? files.first : nil) else {
        throw ToolError(message: "Say which file: \(files.map(\.name).joined(separator: ", ")).")
    }
    // Only files inside Kubo's Files folder, whatever the data file says.
    let root = folder.appendingPathComponent("Files", isDirectory: true).resolvingSymlinksInPath()
    let url = root.appendingPathComponent(file.folder, isDirectory: true).appendingPathComponent(file.name).resolvingSymlinksInPath()
    guard url.path.hasPrefix(root.path + "/"), let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
        throw ToolError(message: "\(file.name) is missing from Kubo's folder.")
    }
    let ext = url.pathExtension.lowercased()
    let images = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp"]
    if let mime = images[ext] {
        guard size <= 5_000_000, let data = try? Data(contentsOf: url) else { throw ToolError(message: "\(file.name) is over 5 MB.") }
        return [["type": "image", "data": data.base64EncodedString(), "mimeType": mime]]
    }
    var text: String?
    if ext == "pdf" {
        text = PDFDocument(url: url)?.string
    } else if ["doc", "docx", "rtf", "rtfd", "html", "htm", "odt", "webarchive"].contains(ext) {
        text = (try? NSAttributedString(url: url, options: [:], documentAttributes: nil))?.string
    } else if size <= 2_000_000 {
        text = try? String(contentsOf: url, encoding: .utf8)
    }
    guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw ToolError(message: "Kubo can't read \(file.name) as text or as an image.")
    }
    let limit = 100_000  // shortcut: long documents are cut, not paged; add an offset if that falls short
    let cut = text.count > limit ? String(text.prefix(limit)) + "\n\n[Cut: the file goes on for \(text.count - limit) more characters.]" : text
    return [["type": "text", "text": "\(file.name):\n\n\(cut)"]]
}

let bundleID = "io.github.dvecan.kubo"
func kuboIsOpen() -> Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

/// Opens Kubo in the background, without taking the focus, so it applies what is in Inbox/. False if it isn't installed.
/// Not in tests (KUBO_DIR), which must never touch the real Kubo.
func openKubo() -> Bool {
    guard ProcessInfo.processInfo.environment["KUBO_DIR"] == nil else { return false }
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = ["-g", "-b", bundleID]
    open.standardError = FileHandle.nullDevice
    guard (try? open.run()) != nil else { return false }
    open.waitUntilExit()
    return open.terminationStatus == 0
}

/// Leaves the requests in Inbox/ as one file, so Kubo applies them together and in order.
/// Written under another name first, so Kubo never reads half a file.
/// Returns whether Kubo applied them within a moment, which it does when it is open.
/// `cancelIfLate`: if Kubo doesn't apply them in time, take them back, so they don't run later, after newer changes.
@discardableResult
func queue(_ requests: [[String: Any]], cancelIfLate: Bool = false) throws -> Bool {
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString)"
    let temp = inbox.appendingPathComponent(name + ".tmp")
    let file = inbox.appendingPathComponent(name + ".json")
    try JSONSerialization.data(withJSONObject: requests).write(to: temp)
    try FileManager.default.moveItem(at: temp, to: file)
    let opening = !kuboIsOpen() && openKubo()
    for _ in 0..<(opening ? 150 : 20) {  // a Kubo just opened gets up to 15 s to start
        if !FileManager.default.fileExists(atPath: file.path) { return true }
        Thread.sleep(forTimeInterval: 0.1)
    }
    // If the file is already gone, Kubo took it just now.
    if cancelIfLate { return (try? FileManager.default.removeItem(at: file)) == nil }
    return false
}

/// Checks the fields Claude may send and returns them in the inbox's names.
func fields(_ args: [String: Any]) throws -> [String: Any] {
    if let day = args["day"] as? String, dayFormat.date(from: day) == nil {
        throw ToolError(message: "day must be yyyy-MM-dd.")
    }
    if let time = args["time"] as? String {
        let p = time.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, (0..<24).contains(p[0]), (0..<60).contains(p[1]) else {
            throw ToolError(message: "time must be HH:mm.")
        }
    }
    if let p = args["priority"] as? String, !["none", "low", "medium", "high"].contains(p) {
        throw ToolError(message: "priority must be none, low, medium or high.")
    }
    func isWebAddress(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = t.contains("://") ? t : "https://" + t
        return !t.isEmpty && !t.contains(" ") && ["http", "https"].contains(URL(string: full)?.scheme?.lowercased() ?? "")
            && URL(string: full)?.host?.contains(".") == true
    }
    if let links = args["links"] {
        guard let list = links as? [[String: Any]], list.allSatisfy({ ($0["url"] as? String).map(isWebAddress) == true }) else {
            throw ToolError(message: "links must be a list of {url, name}, each url a web address.")
        }
    }
    if let gone = args["remove_links"], !(gone is [String]) { throw ToolError(message: "remove_links must be a list of addresses.") }
    if let gone = args["remove_files"], !(gone is [String]) { throw ToolError(message: "remove_files must be a list of file names.") }
    if let at = args["reminder_at"] {
        let parts = (at as? String)?.split(separator: " ") ?? []
        guard parts.count == 2, dayFormat.date(from: String(parts[0])) != nil,
              let hm = Optional(parts[1].split(separator: ":").compactMap { Int($0) }), hm.count == 2,
              (0..<24).contains(hm[0]), (0..<60).contains(hm[1]) else {
            throw ToolError(message: "reminder_at must be yyyy-MM-dd HH:mm.")
        }
        if args["reminder_minutes_before"] != nil { throw ToolError(message: "Use reminder_at or reminder_minutes_before, not both.") }
    }
    if let r = args["repeat"], !(r is String && ["none", "daily", "weekdays", "weekly", "monthly", "yearly"].contains(r as! String)) {
        throw ToolError(message: "repeat must be none, daily, weekdays, weekly, monthly or yearly.")
    }
    if args["projects"] != nil && !(args["projects"] is [String]) { throw ToolError(message: "projects must be a list of names.") }
    if let m = args["reminder_minutes_before"], (m as? Int).map({ $0 >= 0 }) != true {
        throw ToolError(message: "reminder_minutes_before must be a whole number of minutes, 0 or more.")
    }
    let names = ["title": "title", "notes": "notes", "day": "day", "time": "time", "priority": "priority",
                 "projects": "projects", "append_notes": "appendNotes", "links": "links", "remove_links": "removeLinks",
                 "reminder_minutes_before": "reminderMinutesBefore", "remove_reminder": "removeReminder", "repeat": "repeats",
                 "reminder_at": "reminderAt", "remove_files": "removeFiles"]
    var request: [String: Any] = [:]
    for (key, field) in names { request[field] = args[key] }
    return request
}

func taskID(_ args: [String: Any]) throws -> String {
    guard let id = args["id"] as? String, UUID(uuidString: id) != nil else { throw ToolError(message: "id must be a task id from list_tasks.") }
    return id
}

/// Tools that change something: each turns into one inbox request, so several can go in one batch.
func prepare(_ name: String, _ args: [String: Any]) throws -> (request: [String: Any], done: String) {
    switch name {
    case "add_task":
        guard let title = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            throw ToolError(message: "title is required.")
        }
        let id = UUID().uuidString
        return (try fields(args).merging(["action": "add", "id": id, "title": title]) { $1 }, "Added \"\(title)\" (id \(id)).")
    case "schedule_task":
        let id = try taskID(args)
        let request = try fields(args).filter { ["day", "time"].contains($0.key) }
        return (request.merging(["action": "schedule", "id": id]) { $1 }, "Scheduled \(id).")
    case "update_task":
        let id = try taskID(args)
        let request = try fields(args).filter { $0.key != "day" && $0.key != "time" }
        guard !request.isEmpty else { throw ToolError(message: "Nothing to change.") }
        if let gone = args["remove_files"] as? [String], !gone.isEmpty {
            let names = (try loadData()?.tasks.first { $0["id"] as? String == id }?["files"] as? [[String: Any]] ?? [])
                .compactMap { $0["name"] as? String }
            if let missing = gone.first(where: { g in !names.contains { $0.localizedCaseInsensitiveCompare(g) == .orderedSame } }) {
                throw ToolError(message: "The task has no file called \(missing). Its files: \(names.isEmpty ? "none" : names.joined(separator: ", ")).")
            }
        }
        return (request.merging(["action": "update", "id": id]) { $1 }, "Updated \(id).")
    case "duplicate_task":
        let id = try taskID(args)
        guard let (tasks, names, _) = try loadData(), let t = tasks.first(where: { $0["id"] as? String == id }) else {
            throw ToolError(message: "There is no task with that id.")
        }
        var copy: [String: Any] = ["title": t["title"] as? String ?? "", "notes": t["notes"] as? String ?? ""]
        copy["projects"] = (t["projectIDs"] as? [String] ?? []).compactMap { names[$0] }
        if let p = t["priority"] as? Int, (0...3).contains(p) { copy["priority"] = ["none", "low", "medium", "high"][p] }
        copy["links"] = (t["links"] as? [Any] ?? []).compactMap { link -> [String: Any]? in
            if let url = link as? String { return ["url": url] }
            return link as? [String: Any]
        }
        copy["day"] = args["day"] ?? date(t, "day").map(dayFormat.string)
        copy["time"] = args["time"] ?? (t["timeMinutes"] as? Int).map { String(format: "%02d:%02d", $0 / 60, $0 % 60) }
        if copy["day"] != nil, copy["time"] != nil,
           let m = ((t["reminder"] as? [String: Any])?["before"] as? [String: Any])?["minutes"] as? Int {
            copy["reminder_minutes_before"] = m
        }
        let (request, _) = try prepare("add_task", copy)
        let when = (copy["day"] as? String).map { " on \($0)" } ?? ""
        return (request, "Copied \"\(copy["title"]!)\"\(when) (new id \(request["id"]!)).")
    case "complete_task", "reopen_task", "delete_task":
        let action = ["complete_task": "complete", "reopen_task": "reopen", "delete_task": "delete"][name]!
        let id = try taskID(args)
        let verb = ["complete": "Completed", "reopen": "Reopened", "delete": "Deleted"][action]!
        return (["action": action, "id": id], "\(verb) \(id).")
    case "order_tasks":
        guard let ids = args["ids"] as? [String], ids.count > 1, ids.allSatisfy({ UUID(uuidString: $0) != nil }) else {
            throw ToolError(message: "ids must list two or more task ids, in the new order.")
        }
        return (["action": "reorder", "ids": ids], "Reordered \(ids.count) tasks.")
    case "attach_file":
        let id = try taskID(args)
        guard let raw = args["path"] as? String else { throw ToolError(message: "path is required.") }
        // The real file, not a link: Kubo copies what it points to.
        let path = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).resolvingSymlinksInPath().path
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue,
              FileManager.default.isReadableFile(atPath: path) else {
            throw ToolError(message: "There is no file Kubo can read at \(raw).")
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        guard size <= 200_000_000 else { throw ToolError(message: "The file is over 200 MB.") }
        return (["action": "attach", "id": id, "path": path], "Attached \((path as NSString).lastPathComponent) to \(id).")
    case "add_project":
        guard let name = (args["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            throw ToolError(message: "name is required.")
        }
        return (["action": "addProject", "project": name], "Added project \"\(name)\".")
    case "update_project", "delete_project":
        guard let wanted = args["name"] as? String, let (_, names, pinned) = try loadData(),
              let current = names.values.first(where: { $0.localizedCaseInsensitiveCompare(wanted.trimmingCharacters(in: .whitespaces)) == .orderedSame }) else {
            throw ToolError(message: "There is no project with that name. list_tasks shows them.")
        }
        if name == "delete_project" {
            return (["action": "deleteProject", "project": current], "Deleted project \"\(current)\"; its tasks stay.")
        }
        let newName = (args["new_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let newName, newName.isEmpty { throw ToolError(message: "new_name can't be empty.") }
        if let newName, newName.localizedCaseInsensitiveCompare(current) != .orderedSame,
           names.values.contains(where: { $0.localizedCaseInsensitiveCompare(newName) == .orderedSame }) {
            throw ToolError(message: "There is already a project called \(newName).")
        }
        let pin = args["pinned"] as? Bool
        if pin == true, !pinned.contains(current), pinned.count >= 8 {
            throw ToolError(message: "There are already 8 projects pinned; unpin one first.")
        }
        guard newName != nil || pin != nil else { throw ToolError(message: "Nothing to change.") }
        var request: [String: Any] = ["action": "updateProject", "project": current]
        request["newName"] = newName
        request["pinned"] = pin
        return (request, "Updated project \"\(current)\".")
    case "show_in_kubo":
        if args["id"] != nil {
            let id = try taskID(args)
            guard let t = try loadData()?.tasks.first(where: { $0["id"] as? String == id }) else {
                throw ToolError(message: "There is no task with that id.")
            }
            return (["action": "show", "id": id], "Showing \"\(t["title"] as? String ?? "")\" in Kubo.")
        }
        guard let day = args["day"] as? String else { throw ToolError(message: "Give a day or a task id.") }
        _ = try parseDay(day)
        return (["action": "show", "day": day], "Showing \(day) in Kubo.")
    case "start_focus":
        let minutes = args["minutes"] as? Int ?? 25
        guard focusMinutes.contains(minutes) else {
            throw ToolError(message: "minutes must be one of \(focusMinutes.map(String.init).joined(separator: ", ")).")
        }
        return (["action": "focus", "minutes": minutes], "Started a \(minutes)-minute focus.")
    default:
        break
    }
    throw ToolError(message: "Unknown tool \(name).")
}

let notOpen = "Kubo couldn't be opened: it will apply this the next time it opens."
let lateUndo = "Kubo didn't answer in time, so nothing was undone. Try again."

func call(_ name: String, _ args: [String: Any]) throws -> String {
    switch name {
    case "list_tasks":
        return try listTasks(args)
    case "search_tasks":
        return try searchTasks(args["query"] as? String ?? "", includeDone: args["include_done"] as? Bool ?? true)
    case "list_done":
        return try listDone(from: args["from"] as? String, to: args["to"] as? String)
    case "stats":
        return try stats(args)
    case "export":
        return try export(args)
    case "reschedule_overdue":
        let day = try (args["day"] as? String).map(parseDay) ?? startOfToday()
        guard day >= startOfToday() else { throw ToolError(message: "day can't be before today.") }
        guard let (tasks, _, _) = try loadData() else { return "Kubo has no tasks yet." }
        let late = tasks.filter(isOverdue).compactMap { $0["id"] as? String }
        guard !late.isEmpty else { return "Nothing is overdue." }
        let done = "Moved \(late.count) overdue \(late.count == 1 ? "task" : "tasks") to \(dayFormat.string(from: day)), keeping \(late.count == 1 ? "its time" : "their times")."
        return try queue(late.map { ["action": "schedule", "id": $0, "day": dayFormat.string(from: day)] }) ? done : notOpen + " " + done
    case "clear_done":
        let days = args["older_than_days"] as? Int ?? 30
        guard (1...36500).contains(days) else { throw ToolError(message: "older_than_days must be from 1 to 36500.") }
        let limit = weekCal.date(byAdding: .day, value: -days, to: startOfToday())!
        guard let (tasks, _, _) = try loadData() else { return "Kubo has no tasks yet." }
        let old = tasks.filter { date($0, "completedAt").map { $0 < limit } ?? false }.compactMap { $0["id"] as? String }
        guard !old.isEmpty else { return "No tasks were completed before \(dayFormat.string(from: limit))." }
        let done = "Deleted \(old.count) \(old.count == 1 ? "task" : "tasks") completed before \(dayFormat.string(from: limit)). undo_change brings \(old.count == 1 ? "it" : "them") back while Kubo stays open."
        return try queue(old.map { ["action": "delete", "id": $0] }) ? done : notOpen + " " + done
    case "undo_change":
        let before = try loadData()?.tasks ?? []
        guard try queue([["action": "undoChange"]], cancelIfLate: true) else { return lateUndo }
        let after = try loadData()?.tasks ?? []
        func byID(_ list: [[String: Any]]) -> [String: NSDictionary] {
            Dictionary(list.compactMap { t in (t["id"] as? String).map { ($0, t as NSDictionary) } }) { a, _ in a }
        }
        let (old, new) = (byID(before), byID(after))
        func titles(_ ids: [String], _ from: [String: NSDictionary]) -> String {
            ids.compactMap { from[$0]?["title"] as? String }.map { "\"\($0)\"" }.joined(separator: ", ")
        }
        let back = new.keys.filter { old[$0] == nil }, gone = old.keys.filter { new[$0] == nil }
        let changed = new.keys.filter { old[$0] != nil && old[$0] != new[$0] }
        var lines: [String] = []
        if !back.isEmpty { lines.append("Brought back: \(titles(back, new))") }
        if !gone.isEmpty { lines.append("Removed again: \(titles(gone, old))") }
        if !changed.isEmpty { lines.append("Put back as before: \(titles(changed, new))") }
        return lines.isEmpty
            ? "Undid the last change, which only touched projects or the order of tasks, or there was nothing to undo: Kubo forgets Claude's changes when it quits."
            : "Undid the last change.\n" + lines.joined(separator: "\n")
    case "undo_delete":
        let before = Set(try loadData()?.tasks.compactMap { $0["id"] as? String } ?? [])
        guard try queue([["action": "undoDelete"]], cancelIfLate: true) else { return lateUndo }
        let back = try loadData()?.tasks.filter { !before.contains($0["id"] as? String ?? "") } ?? []
        return back.isEmpty
            ? "Nothing to restore: Kubo only keeps the last deleted task, and not after you delete another or a few seconds after its notice in the panel."
            : "Restored \"\(back[0]["title"] as? String ?? "")\"."
    case "batch":
        guard let changes = args["changes"] as? [[String: Any]], !changes.isEmpty else {
            throw ToolError(message: "changes must be a list of {tool, arguments}.")
        }
        var prepared: [(request: [String: Any], done: String)] = []
        for (i, change) in changes.enumerated() {
            let tool = change["tool"] as? String ?? ""
            guard !["batch", "undo_delete", "undo_change", "reschedule_overdue", "clear_done"].contains(tool) else { throw ToolError(message: "Change \(i + 1): \(tool) can't go in a batch.") }
            do {
                prepared.append(try prepare(tool, change["arguments"] as? [String: Any] ?? [:]))
            } catch let error as ToolError {
                throw ToolError(message: "Change \(i + 1) (\(tool)): \(error.message) Nothing was changed.")
            }
        }
        let applied = try queue(prepared.map(\.request))
        return (applied ? "" : notOpen + "\n") + prepared.map(\.done).joined(separator: "\n")
    default:
        let (request, done) = try prepare(name, args)
        return try queue([request]) ? done : notOpen + " " + done
    }
}

// MARK: Prompts

let prompts: [[String: Any]] = [
    [
        "name": "plan_week",
        "title": "Plan the week",
        "description": "Proposes a day for each task without a date, around your calendar, and schedules them once you agree.",
    ],
    [
        "name": "daily_summary",
        "title": "Daily summary",
        "description": "What you did yesterday, what you have today and what is overdue, ready for a daily stand-up.",
    ],
    [
        "name": "weekly_review",
        "title": "Weekly review",
        "description": "What you did this week and what slipped, with a proposal for each overdue task that it applies once you agree.",
    ],
    [
        "name": "triage",
        "title": "Clean up the list",
        "description": "Goes through tasks without a date, overdue or waiting for weeks, and proposes to schedule, merge, split or delete each.",
    ],
    [
        "name": "plan_day",
        "title": "Plan the day",
        "description": "Gives today's tasks a time around your meetings, and schedules them once you agree.",
    ],
]

let planWeek = """
    Help me plan the rest of my week in Kubo.

    1. Call list_tasks to see what I have, with and without a date.
    2. If you have a calendar tool, read my events from today to Sunday. If not, plan without it and say so.
    3. Propose a day, and a time when it helps, for each task without a date. Keep heavy days light, avoid busy hours, put high priority first and leave room for what is already planned. If a task doesn't fit this week, say so instead of forcing it.
    4. Show the proposal as a short table (task, day, time, why) and wait for my OK. I may change some.
    5. Once I agree, schedule them all in one batch call, then sum up what changed.

    Reply in the language I write in.
    """

let dailySummary = """
    Write my daily stand-up from Kubo.

    1. Call list_done for the last working day (Friday if today is Monday), and list_tasks from today to today with include_undated false.
    2. If you have a calendar tool, read today's events.
    3. Write three short parts: Yesterday (what I completed), Today (what I plan, with times and meetings), Blockers or overdue (tasks rolled over from earlier days or high priority left without time). Plain bullets, no more than a few lines each, ready to paste.

    Change nothing in Kubo. Reply in the language I write in.
    """

let weeklyReview = """
    Help me review my week in Kubo.

    1. Call stats from this Monday to today, list_done for the same days, and list_tasks.
    2. Write a short review: what I completed (by project), what slipped past its day, and what is overdue now.
    3. For each overdue task, and each one that keeps slipping, propose one of: keep it (with a day next week), move it to no date, or delete it. Say why in a few words.
    4. Show it as a table (task, proposal, why) and wait for my OK. I may change some.
    5. Once I agree, apply it all in one batch call (schedule_task, delete_task), then sum up what changed. Remind me that undo_change can undo it.

    Reply in the language I write in.
    """

let triage = """
    Help me clean up my Kubo list.

    1. Call list_tasks. Look at tasks without a date, overdue ones, and those marked [added …], which have waited over two weeks.
    2. For each, propose one of: schedule it (a day, and a time if it helps), merge it into another task that says the same, split it if it is really several things, or delete it if it no longer matters. Point out near duplicates.
    3. Show it as a table (task, proposal, why) and wait for my OK. Don't delete anything I haven't agreed to.
    4. Once I agree, apply it all in one batch call (schedule_task, update_task, add_task, delete_task), then sum up what changed. Remind me that undo_change can undo it.

    Reply in the language I write in.
    """

let planDay = """
    Help me plan today in Kubo, hour by hour.

    1. Call list_tasks from today to today, and list_tasks again with include_undated true to see tasks without a date.
    2. If you have a calendar tool, read today's events. If not, plan without it and say so.
    3. Propose a time for each of today's tasks without one, around my meetings: high priority and hard work early, short tasks between meetings, some slack. If there is room, suggest one or two tasks without a date for today. If today is too full, say what to move to another day.
    4. Show it as a timeline (time, task or meeting) and wait for my OK.
    5. Once I agree, apply it in one batch call (schedule_task with day and time), then sum up. Remind me that undo_change can undo it.

    Reply in the language I write in.
    """

let promptTexts = ["plan_week": planWeek, "daily_summary": dailySummary, "weekly_review": weeklyReview, "triage": triage, "plan_day": planDay]

// MARK: Resources: the day or the week, for a client to add as context without a tool call

let resources: [[String: Any]] = [
    ["uri": "kubo://today", "name": "today", "title": "Today in Kubo", "mimeType": "text/plain",
     "description": "Today's pending tasks and what is overdue."],
    ["uri": "kubo://week", "name": "week", "title": "This week in Kubo", "mimeType": "text/plain",
     "description": "Pending tasks up to Sunday, what is overdue and tasks without a date."],
]

let resourceTemplates: [[String: Any]] = [
    ["uriTemplate": "kubo://day/{day}", "name": "day", "title": "A day in Kubo", "mimeType": "text/plain",
     "description": "The tasks of one day (yyyy-MM-dd): pending and completed."],
    ["uriTemplate": "kubo://project/{name}", "name": "project", "title": "A project in Kubo", "mimeType": "text/plain",
     "description": "A project's pending tasks, with and without a date."],
]

func readResource(_ uri: String) throws -> String? {
    if uri.hasPrefix("kubo://day/") {
        let day = String(uri.dropFirst("kubo://day/".count))
        guard dayFormat.date(from: day) != nil else { return nil }
        return try listTasks(["from": day, "to": day, "include_undated": false]) + "\n\n" + listDone(from: day, to: day)
    }
    if uri.hasPrefix("kubo://project/") {
        guard let name = String(uri.dropFirst("kubo://project/".count)).removingPercentEncoding, !name.isEmpty else { return nil }
        return try listTasks(["project": name])
    }
    switch uri {
    case "kubo://today": return try listTasks(["to": dayFormat.string(from: Date()), "include_undated": false])
    case "kubo://week": return try listTasks(["to": dayFormat.string(from: thisWeek().sunday), "include_undated": true])
    default: return nil
    }
}

// MARK: JSON-RPC over stdio, one message per line

func send(_ message: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: message) else { return }
    FileHandle.standardOutput.write(data + Data("\n".utf8))
}

while let line = readLine() {
    guard let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
          let method = message["method"] as? String else { continue }
    guard let id = message["id"] else { continue }  // notifications need no answer
    let params = message["params"] as? [String: Any] ?? [:]
    var result: Any?
    switch method {
    case "initialize":
        result = [
            "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
            "capabilities": ["tools": [String: Any](), "prompts": [String: Any](), "resources": [String: Any]()],
            "serverInfo": ["name": "kubo", "version": "1.0"],
        ]
    case "ping":
        result = [String: Any]()
    case "tools/list":
        result = ["tools": tools]
    case "prompts/list":
        result = ["prompts": prompts]
    case "resources/list":
        result = ["resources": resources]
    case "resources/templates/list":
        result = ["resourceTemplates": resourceTemplates]
    case "resources/read":
        guard let uri = params["uri"] as? String, let text = try? readResource(uri) else {
            send(["jsonrpc": "2.0", "id": id, "error": ["code": -32002, "message": "Resource not found"]])
            continue
        }
        result = ["contents": [["uri": uri, "mimeType": "text/plain", "text": text]]]
    case "prompts/get":
        guard let name = params["name"] as? String, let text = promptTexts[name],
              let prompt = prompts.first(where: { $0["name"] as? String == name }) else {
            send(["jsonrpc": "2.0", "id": id, "error": ["code": -32602, "message": "Unknown prompt"]])
            continue
        }
        result = ["description": prompt["description"]!, "messages": [["role": "user", "content": ["type": "text", "text": text]]]]
    case "tools/call":
        do {
            let name = params["name"] as? String ?? "", args = params["arguments"] as? [String: Any] ?? [:]
            result = ["content": name == "read_attachment" ? try readAttachment(args) : [["type": "text", "text": try call(name, args)]]]
        } catch {
            let text = (error as? ToolError)?.message ?? error.localizedDescription
            result = ["content": [["type": "text", "text": text]], "isError": true]
        }
    default:
        send(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found: \(method)"]])
        continue
    }
    send(["jsonrpc": "2.0", "id": id, "result": result!])
}
