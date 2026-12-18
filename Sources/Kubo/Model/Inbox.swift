import Foundation

/// Requests left in `Inbox/` by kubo-mcp, the MCP server that lets Claude change tasks.
/// Only Kubo writes `kubo.json`, so nothing is lost when both change tasks at once.
struct InboxRequest: Decodable {
    enum Action: String, Decodable { case add, schedule, complete, delete }
    var action: Action
    var id: UUID?
    var title: String?
    var notes: String?
    /// "yyyy-MM-dd". With `schedule`, missing means "sin fecha".
    var day: String?
    /// "HH:mm".
    var time: String?
    var project: String?
}

extension Store {
    var inboxDirectory: URL { directory.appendingPathComponent("Inbox", isDirectory: true) }

    /// Applies every request in `Inbox/`, oldest first, and deletes it.
    func importInbox() {
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(at: inboxDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            do {
                apply(try JSONDecoder().decode(InboxRequest.self, from: Data(contentsOf: file)))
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
            if let name = r.project?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                task.projectIDs = [addProject(name: name).id]
            }
            upsert(task)
        case .schedule:
            guard let id = r.id, task(id) != nil else { return }
            move(id, to: day)
            if day != nil, let minutes = r.time.flatMap(Self.inboxMinutes), var task = task(id) {
                task.timeMinutes = minutes
                upsert(task)
            }
        case .complete:
            if let id = r.id { setDone(id, true) }
        case .delete:
            if let id = r.id { delete(id) }
        }
    }

    static func inboxDay(_ text: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Cal.cal
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: text).map(Cal.cal.startOfDay)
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
