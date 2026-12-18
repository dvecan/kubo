import Foundation

/// Requests left in `Inbox/` by kubo-mcp, the MCP server that lets Claude change tasks.
/// Only Kubo writes `kubo.json`, so nothing is lost when both change tasks at once.
struct InboxRequest: Decodable {
    enum Action: String, Decodable { case add, schedule, complete, reopen, delete, update
        case addProject, updateProject, deleteProject, focus, undoDelete, reorder, attach, undoChange, show
    }
    var action: Action
    var id: UUID?
    var title: String?
    var notes: String?
    /// "yyyy-MM-dd". With `schedule`, missing means "sin fecha".
    var day: String?
    /// "HH:mm".
    var time: String?
    /// Project names; a missing one is created.
    var projects: [String]?
    /// "none", "low", "medium" or "high".
    var priority: String?
    /// With `update`: text added at the end of the notes.
    var appendNotes: String?
    /// Web links added to the task's links, each with an optional name. One already there gets the new name.
    var links: [InboxLink]?
    /// With `update`: addresses of links to take off.
    var removeLinks: [String]?
    /// A reminder this many minutes before the task's day and time.
    var reminderMinutesBefore: Int?
    /// A reminder at a fixed moment, "yyyy-MM-dd HH:mm" on this Mac's clock.
    var reminderAt: String?
    /// With `update`: takes the reminder off.
    var removeReminder: Bool?
    /// With `update`: names of attached files to take off.
    var removeFiles: [String]?
    /// A `Repeat` raw value, or "none" to stop repeating.
    var repeats: String?
    /// With `addProject` and `updateProject`: the project's name.
    var project: String?
    /// With `updateProject`.
    var newName: String?
    /// With `updateProject`: shown as its own tab on the screen edge.
    var pinned: Bool?
    /// With `focus`: one of the pomodoro's lengths.
    var minutes: Int?
    /// With `reorder`: tasks in their new order.
    var ids: [UUID]?
    /// With `attach`: a file on this Mac, copied into Kubo.
    var path: String?
}

struct InboxLink: Decodable {
    var url: String
    var name: String?
}

extension Store {
    var inboxDirectory: URL { directory.appendingPathComponent("Inbox", isDirectory: true) }

    /// Applies every request in `Inbox/`, oldest first, and deletes it. A file holds one request,
    /// or a list of them (a batch), applied in order and undone together.
    func importInbox() {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: inboxDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            do {
                let data = try Data(contentsOf: file)
                let batch = (try? JSONDecoder().decode([InboxRequest].self, from: data))
                let requests = try batch ?? [JSONDecoder().decode(InboxRequest.self, from: data)]
                // Undoing isn't a change to undo later: undoing it would delete a task brought back.
                if requests.allSatisfy({ $0.action == .undoChange || $0.action == .undoDelete }) {
                    requests.forEach(apply)
                } else {
                    recordingChange { requests.forEach(apply) }
                }
            } catch {
                NSLog("Kubo: ignored inbox request \(file.lastPathComponent): \(error)")
            }
            try? fm.removeItem(at: file)
        }
    }

    private func apply(_ r: InboxRequest) {
        let day = r.day.flatMap(Self.inboxDay)
        switch r.action {
        case .add:
            let title = (r.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return }
            var task = TodoTask(title: title, day: day, notes: r.notes ?? "")
            if let id = r.id { task.id = id }
            if day != nil { task.timeMinutes = r.time.flatMap(Self.inboxMinutes) }
            change(&task, with: r)
            upsert(task)
        case .schedule:
            guard let id = r.id, task(id) != nil else { return }
            move(id, to: day)
            if day != nil, let minutes = r.time.flatMap(Self.inboxMinutes), var task = task(id) {
                task.timeMinutes = minutes
                upsert(task)
            }
        case .complete, .reopen:
            if let id = r.id { setDone(id, r.action == .complete) }
        case .delete:
            if let id = r.id { delete(id, keepFiles: true) }
        case .update:
            guard let id = r.id, var task = task(id) else { return }
            if let title = r.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty { task.title = title }
            if let notes = r.notes { task.notes = notes }
            if let more = r.appendNotes, !more.isEmpty { task.notes = task.notes.isEmpty ? more : task.notes + "\n" + more }
            if r.removeReminder == true { task.reminder = nil }
            change(&task, with: r)
            upsert(task)
        case .addProject:
            if let name = r.project?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { addProject(name: name) }
        case .updateProject:
            guard var project = r.project.flatMap(projectNamed) else { return }
            if let name = r.newName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty, projectNamed(name) == nil {
                project.name = name
                updateProject(project)
            }
            if let pinned = r.pinned, pinned != project.docked { toggleDocked(project.id) }
        case .deleteProject:
            if let project = r.project.flatMap(projectNamed) { deleteProject(project.id) }
        case .show:
            onShow?(day, r.id)
        case .undoChange:
            undoClaudeChange()
        case .focus:
            if let minutes = r.minutes { onFocus?(minutes) }
        case .undoDelete:
            undoDelete()
        case .reorder:
            reorderTasks((r.ids ?? []).filter { task($0) != nil })
        case .attach:
            guard let id = r.id, var task = task(id), let path = r.path,
                  let file = addFile(from: URL(fileURLWithPath: path).resolvingSymlinksInPath()) else { return }
            task.files.append(file)
            upsert(task)
        }
    }

    private func projectNamed(_ name: String) -> Project? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return projects.first { $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame }
    }

    /// Priority, projects, reminder, repeat, links and files to take off, shared by `add` and `update`.
    private func change(_ task: inout TodoTask, with r: InboxRequest) {
        if let names = r.projects {
            task.projectIDs = names
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { addProject(name: $0).id }
        }
        if let rule = r.repeats { task.repeats = Repeat(rawValue: rule) }
        let gone = Set((r.removeLinks ?? []).compactMap(TodoTask.link))
        task.links.removeAll { gone.contains($0.url) }
        for new in r.links ?? [] {
            guard let url = TodoTask.link(from: new.url) else { continue }
            let name = new.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let i = task.links.firstIndex(where: { $0.url == url }) {
                if let name { task.links[i].name = name.isEmpty ? nil : name }
            } else {
                task.links.append(WebLink(url, name: name?.isEmpty == true ? nil : name))
            }
        }
        if let p = r.priority, let priority = ["none": Priority.none, "low": .low, "medium": .medium, "high": .high][p] {
            task.priority = priority
        }
        if let minutes = r.reminderMinutesBefore, minutes >= 0 { task.reminder = .before(minutes: minutes) }
        if let moment = r.reminderAt.flatMap(Self.inboxMoment) { task.reminder = .at(moment) }
        // The file stays on disk until a later launch finds nothing pointing to it, so undoing the change brings it back.
        if let gone = r.removeFiles {
            task.files.removeAll { file in gone.contains { $0.localizedCaseInsensitiveCompare(file.name) == .orderedSame } }
        }
    }

    static func inboxDay(_ text: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Cal.cal
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: text).map(Cal.cal.startOfDay)
    }

    /// "yyyy-MM-dd HH:mm" as a moment on this Mac's clock.
    static func inboxMoment(_ text: String) -> Date? {
        let parts = text.split(separator: " ")
        guard parts.count == 2, let day = inboxDay(String(parts[0])), let minutes = inboxMinutes(String(parts[1])) else { return nil }
        return Cal.cal.date(byAdding: .minute, value: minutes, to: day)
    }

    static func inboxMinutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0..<24).contains(parts[0]), (0..<60).contains(parts[1]) else { return nil }
        return parts[0] * 60 + parts[1]
    }

    /// Imports what is waiting, then whatever arrives while Kubo is open.
    func watchInbox() -> DispatchSourceFileSystemObject? {
        try? FileManager.default.createDirectory(at: inboxDirectory, withIntermediateDirectories: true)
        importInbox()
        let fd = open(inboxDirectory.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.importInbox() } }
        source.setCancelHandler { close(fd) }
        source.resume()
        return source
    }
}
