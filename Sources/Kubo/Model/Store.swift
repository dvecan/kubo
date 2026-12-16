import Foundation

/// Keeps tasks and projects and saves them as JSON in Application Support.
@MainActor
final class Store: ObservableObject {
    @Published private(set) var tasks: [TodoTask] = []
    @Published private(set) var projects: [Project] = []
    /// The last task deleted and where it was, while it can still be brought back.
    /// Its voice note stays on disk until then.
    @Published private(set) var deleted: (task: TodoTask, index: Int)?

    let directory: URL
    var audioDirectory: URL { directory.appendingPathComponent("Audio", isDirectory: true) }
    var filesDirectory: URL { directory.appendingPathComponent("Files", isDirectory: true) }
    private var fileURL: URL { directory.appendingPathComponent("kubo.json") }

    /// Called after a task is saved, completed or deleted (with `nil` when deleted).
    var onTaskChange: ((UUID, TodoTask?) -> Void)?

    private struct Snapshot: Codable {
        var version = 1
        var tasks: [TodoTask]
        var projects: [Project]
    }

    /// `folder` is only for tests: it replaces the Application Support folder.
    init(demo: Bool, folder: URL? = nil) {
        let fm = FileManager.default
        if let folder {
            directory = folder
        } else if demo {
            directory = fm.temporaryDirectory.appendingPathComponent("kubo-demo", isDirectory: true)
            try? fm.removeItem(at: directory)
        } else {
            let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            directory = base.appendingPathComponent("Kubo", isDirectory: true)
        }
        try? fm.createDirectory(at: audioDirectory, withIntermediateDirectories: true)

        if demo {
            seedDemo()
        } else {
            let readable = load()
            backUpDaily()
            // Only when the tasks were read: otherwise every voice note would look unused.
            if readable { removeUnusedAudio() }
            if projects.isEmpty {
                projects = Self.defaultProjects
                save()
            }
        }
        rollOver()
    }

    private static var defaultProjects: [Project] {
        [Project(name: String(localized: "General"), space: .work), Project(name: String(localized: "Casa"), space: .personal)]
    }

    private var backupDirectory: URL { directory.appendingPathComponent("Backups", isDirectory: true) }

    /// One copy of the data file per day, keeping the last 7. Data lives outside the app
    /// bundle, so it survives reinstalls and updates; backups cover a damaged file.
    func backUpDaily() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return }
        try? fm.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let target = backupDirectory.appendingPathComponent("kubo-\(f.string(from: Date())).json")
        if !fm.fileExists(atPath: target.path) { try? fm.copyItem(at: fileURL, to: target) }
        let all = (try? fm.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)) ?? []
        for old in all.filter({ $0.pathExtension == "json" }).sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).dropFirst(7) {
            try? fm.removeItem(at: old)
        }
    }

    /// Deletes voice notes and attached files that nothing points to, such as a recording left
    /// behind when a form was closed without saving. A file named in any data file (current, backups or a
    /// damaged copy set aside) is kept, so a note can still be recovered from there.
    private func removeUnusedAudio() {
        let fm = FileManager.default
        let dataFiles = [directory, backupDirectory]
            .flatMap { (try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.pathExtension == "json" }
        let text = dataFiles.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
        let files = [audioDirectory, filesDirectory]
            .flatMap { (try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
        for file in files where !text.contains(file.lastPathComponent) {
            try? fm.removeItem(at: file)
        }
    }

    /// Deletes every task, project and voice note. Backups are deleted too.
    func deleteEverything() {
        deleted = nil  // nothing to bring back after "Borrar todo"
        let ids = tasks.map(\.id)
        let fm = FileManager.default
        try? fm.removeItem(at: audioDirectory)
        try? fm.removeItem(at: filesDirectory)
        try? fm.removeItem(at: backupDirectory)
        try? fm.createDirectory(at: audioDirectory, withIntermediateDirectories: true)
        tasks = []
        projects = Self.defaultProjects
        save()
        for id in ids { onTaskChange?(id, nil) }
    }

    // MARK: Persistence

    /// Returns false when the data file exists but neither it nor any backup could be read.
    @discardableResult
    private func load() -> Bool {
        guard let data = try? Data(contentsOf: fileURL) else { return true }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            let snapshot = try decoder.decode(Snapshot.self, from: data)
            tasks = Self.inCurrentTimeZone(snapshot.tasks)
            projects = snapshot.projects
            return true
        } catch {
            // Keep the unreadable file aside instead of overwriting it, then try the latest backup.
            let aside = directory.appendingPathComponent("kubo-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: fileURL, to: aside)
            NSLog("Kubo: could not read data file: \(error)")
            let backups = (try? FileManager.default.contentsOfDirectory(at: backupDirectory, includingPropertiesForKeys: nil)) ?? []
            for url in backups.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }) {
                if let data = try? Data(contentsOf: url), let snapshot = try? decoder.decode(Snapshot.self, from: data) {
                    tasks = Self.inCurrentTimeZone(snapshot.tasks)
                    projects = snapshot.projects
                    save()
                    return true
                }
            }
            return false
        }
    }

    /// Days are compared as exact midnights, so after a time zone change they must be
    /// moved to the new zone's midnight of the same date.
    static func inCurrentTimeZone(_ tasks: [TodoTask]) -> [TodoTask] {
        tasks.map { task in
            var task = task
            task.day = task.day.map(Cal.normalizedDay)
            return task
        }
    }

    /// After the Mac changes time zone, keep every task on its date.
    func timeZoneChanged() {
        tasks = Self.inCurrentTimeZone(tasks)
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            let data = try encoder.encode(Snapshot(tasks: tasks, projects: projects))
            try data.write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Kubo: could not save: \(error)")
        }
    }

    // MARK: Tasks

    func task(_ id: UUID) -> TodoTask? { tasks.first { $0.id == id } }

    func upsert(_ task: TodoTask) {
        var task = task
        task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if task.day == nil { task.timeMinutes = nil }
        if let i = tasks.firstIndex(where: { $0.id == task.id }) {
            tasks[i] = task
        } else {
            tasks.append(task)
        }
        save()
        onTaskChange?(task.id, task)
    }

    func setDone(_ id: UUID, _ done: Bool) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[i].completedAt = done ? Date() : nil
        save()
        onTaskChange?(id, tasks[i])
    }

    /// Moves the task to `day` (`nil`: no date). A reminder at a fixed moment moves the same number of days.
    func move(_ id: UUID, to day: Date?) {
        guard var task = task(id) else { return }
        if case .at(let date)? = task.reminder, let from = task.day, let day {
            let days = Cal.cal.dateComponents([.day], from: from, to: day).day ?? 0
            task.reminder = .at(Cal.add(days: days, to: date))
        } else if day == nil, case .before? = task.reminder {
            task.reminder = nil  // "before" needs a day and a time
        }
        task.day = day
        upsert(task)
    }

    /// Pending tasks of past days move to today; those without a date stay where they are.
    func rollOver() {
        let today = Cal.today
        for task in tasks where !task.isDone && task.day.map({ $0 < today }) == true { move(task.id, to: today) }
    }

    /// Tasks whose title, notes or project name contain `query`: pending ones first, by day (undated last).
    func search(_ query: String) -> [TodoTask] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return tasks
            .filter { task in
                task.title.localizedStandardContains(q) || task.notes.localizedStandardContains(q)
                    || task.projectIDs.contains { project($0)?.name.localizedStandardContains(q) == true }
            }
            .sorted { a, b in
                if a.isDone != b.isDone { return !a.isDone }
                return (a.day ?? .distantFuture) < (b.day ?? .distantFuture)
            }
    }

    func delete(_ id: UUID) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        forgetDeleted()
        deleted = (tasks.remove(at: i), i)
        save()
        onTaskChange?(id, nil)
    }

    /// Puts the last deleted task back where it was, reminder included.
    func undoDelete() {
        guard let (task, index) = deleted else { return }
        deleted = nil
        tasks.insert(task, at: min(index, tasks.count))
        save()
        onTaskChange?(task.id, task)
    }

    /// The deleted task can no longer come back: its voice note goes too.
    /// With `id`, only if that is still the last one deleted.
    func forgetDeleted(_ id: UUID? = nil) {
        guard let task = deleted?.task, id == nil || id == task.id else { return }
        if let audio = task.audio { deleteAudio(audio) }
        task.files.forEach(deleteFile)
        deleted = nil
    }

    func deleteAudio(_ audio: AudioNote) {
        try? FileManager.default.removeItem(at: audioURL(audio))
    }

    func audioURL(_ audio: AudioNote) -> URL { audioDirectory.appendingPathComponent(audio.fileName) }

    /// Copies `url` into Kubo's folder. `nil` if it cannot be read or copied.
    func addFile(from url: URL) -> FileAttachment? {
        let fm = FileManager.default
        let file = FileAttachment(folder: UUID().uuidString, name: url.lastPathComponent)
        let folder = filesDirectory.appendingPathComponent(file.folder, isDirectory: true)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try fm.copyItem(at: url, to: fileURL(file))
            return file
        } catch {
            try? fm.removeItem(at: folder)
            return nil
        }
    }

    func fileURL(_ file: FileAttachment) -> URL {
        filesDirectory.appendingPathComponent(file.folder, isDirectory: true).appendingPathComponent(file.name)
    }

    func deleteFile(_ file: FileAttachment) {
        try? FileManager.default.removeItem(at: filesDirectory.appendingPathComponent(file.folder, isDirectory: true))
    }

    // MARK: Projects

    func project(_ id: UUID) -> Project? { projects.first { $0.id == id } }

    @discardableResult
    func addProject(name: String, space: Space) -> Project {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = projects.first(where: { $0.space == space && $0.name.localizedCaseInsensitiveCompare(clean) == .orderedSame }) {
            return existing
        }
        let project = Project(name: clean, space: space)
        projects.append(project)
        save()
        return project
    }

    /// How many tasks, pending or done, are in the project.
    func taskCount(project id: UUID) -> Int { tasks.filter { $0.projectIDs.contains(id) }.count }

    /// Removes the project and takes it off its tasks; the tasks stay.
    func deleteProject(_ id: UUID) {
        projects.removeAll { $0.id == id }
        for i in tasks.indices where tasks[i].projectIDs.contains(id) { tasks[i].projectIDs.removeAll { $0 == id } }
        save()
    }

    /// Saves a project's name, space, colour and icon.
    func updateProject(_ project: Project) {
        guard let i = projects.firstIndex(where: { $0.id == project.id }) else { return }
        var p = project
        p.name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.name.isEmpty else { return }
        p.docked = projects[i].docked  // the tab is set apart, from the filter or the tab itself
        projects[i] = p
        save()
    }

    /// Adds a project made in the editor; one with the same name in the same space is reused.
    func createProject(_ draft: Project) -> Project {
        var p = draft
        p.name = p.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = projects.first(where: { $0.space == p.space && $0.name.localizedCaseInsensitiveCompare(p.name) == .orderedSame }) {
            return existing
        }
        projects.append(p)
        save()
        return p
    }

    /// Projects on the screen edge at most: with the Kubo tab, 9 tabs.
    static let maxDocked = 8
    var canDock: Bool { projects.filter(\.docked).count < Self.maxDocked }

    func toggleDocked(_ id: UUID) {
        guard let i = projects.firstIndex(where: { $0.id == id }), projects[i].docked || canDock else { return }
        projects[i].docked.toggle()
        save()
    }

    /// Puts the docked projects in `ids` order. Each takes a place a docked project already had
    /// in the list, so the other projects keep theirs.
    /// `ids`: some projects in their new order (the docked tabs, or the groups in the list).
    /// They swap among the places they already held; the other projects keep theirs.
    func reorderProjects(_ ids: [UUID]) {
        let wanted = Set(ids)
        let places = projects.indices.filter { wanted.contains(projects[$0].id) }
        let byID = Dictionary(uniqueKeysWithValues: projects.map { ($0.id, $0) })
        let moved = ids.compactMap { byID[$0] }
        guard moved.count == places.count else { return }
        for (place, project) in zip(places, moved) { projects[place] = project }
        save()
    }

    /// `ids`: some tasks in their new order. They swap among the places they already held,
    /// so tasks of other days or filters keep theirs.
    func reorderTasks(_ ids: [UUID]) {
        let wanted = Set(ids)
        let places = tasks.indices.filter { wanted.contains(tasks[$0].id) }
        let byID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) })
        let moved = ids.compactMap { byID[$0] }
        guard moved.count == places.count else { return }
        for (place, task) in zip(places, moved) { tasks[place] = task }
        save()
    }

    func pendingCount(project id: UUID) -> Int {
        tasks.filter { !$0.isDone && $0.projectIDs.contains(id) }.count
    }

    // MARK: Demo data

    /// Several scenarios at once: a busy today, overdue tasks, the rest of the week, next week,
    /// undated tasks, long names, tasks in several projects or none, and a history of completed ones.
    private func seedDemo() {
        let kubo = Project(name: "Kubo app", space: .work, docked: true)
        let ds = Project(name: "Design system", space: .work)
        let acme = Project(name: "Cliente Acme", space: .work, docked: true)
        let research = Project(name: "Investigación de usuarios Q1 con entrevistas", space: .work)
        let casa = Project(name: "Casa", space: .personal)
        let viajes = Project(name: "Vacaciones de verano", space: .personal)
        let salud = Project(name: "Salud", space: .personal)
        let ingles = Project(name: "Academia de inglés", space: .personal)
        projects = [kubo, ds, acme, research, casa, viajes, salud, ingles,
                    Project(name: "Onboarding", space: .work)]  // a project with no tasks
        for i in projects.indices { projects[i].colorIndex = i % Palette.projectColors.count }

        func day(_ offset: Int) -> Date { Cal.add(days: offset, to: Cal.today) }
        func done(_ offset: Int, hour: Int = 18) -> Date { day(offset).addingTimeInterval(TimeInterval(hour * 3600)) }
        let brief = directory.appendingPathComponent("Briefing de la propuesta de diseño para el comité, versión final revisada.pdf")
        try? Data().write(to: brief)
        let files = addFile(from: brief).map { [$0] } ?? []

        tasks = [
            // Today: busy, with every kind of detail
            TodoTask(title: "Revisar propuesta de diseño", priority: .high, day: day(0), timeMinutes: 10 * 60,
                     notes: "Validar el flujo de onboarding antes de la demo del viernes",
                     links: [URL(string: "https://github.com/dvecan")!], files: files,
                     projectIDs: [kubo.id, research.id, acme.id, ds.id], reminder: .before(minutes: 15)),
            TodoTask(title: "Feedback al design system", priority: .low, day: day(0), timeMinutes: 12 * 60 + 30,
                     projectIDs: [ds.id]),
            TodoTask(title: "Preparar la presentación trimestral para el comité de dirección con los resultados de las entrevistas",
                     priority: .medium, day: day(0), timeMinutes: 16 * 60, projectIDs: [research.id, acme.id]),
            TodoTask(title: "Llamar al fontanero", priority: .medium, day: day(0), timeMinutes: 17 * 60 + 30,
                     projectIDs: [casa.id]),
            TodoTask(title: "Comprar pilas", day: day(0)),
            TodoTask(title: "Repasar vocabulario", priority: .low, day: day(0), timeMinutes: 21 * 60,
                     projectIDs: [ingles.id], reminder: .before(minutes: 0)),
            // Overdue
            TodoTask(title: "Contestar al equipo de Acme", priority: .high, day: day(-1), timeMinutes: 9 * 60 + 30,
                     projectIDs: [acme.id]),
            TodoTask(title: "Pagar la comunidad", priority: .medium, day: day(-2), projectIDs: [casa.id]),
            // Rest of the week
            TodoTask(title: "Enviar factura a Cliente Acme", priority: .high, day: day(1), projectIDs: [acme.id]),
            TodoTask(title: "Reservar hotel en Kioto", priority: .low, day: day(1),
                     links: [URL(string: "https://example.com/hoteles")!], projectIDs: [viajes.id]),
            TodoTask(title: "Entrevista con usuaria 4", priority: .medium, day: day(2), timeMinutes: 11 * 60,
                     notes: "Llevar el prototipo en el portátil", projectIDs: [research.id]),
            TodoTask(title: "Cena con amigos", day: day(3), timeMinutes: 21 * 60, projectIDs: [casa.id]),
            TodoTask(title: "Sacar el pasaporte", priority: .high, day: day(4), projectIDs: [viajes.id]),
            // Next week
            TodoTask(title: "Revisión anual", priority: .medium, day: day(6), timeMinutes: 8 * 60 + 15,
                     projectIDs: [salud.id], reminder: .before(minutes: 60)),
            TodoTask(title: "Publicar versión 1.0", priority: .high, day: day(8), projectIDs: [kubo.id]),
            // Undated
            TodoTask(title: "Pedir cita con el dentista", priority: .medium, projectIDs: [salud.id]),
            TodoTask(title: "Ideas para el rediseño", priority: .low, projectIDs: [kubo.id]),
            TodoTask(title: "Documentar los tokens de color", projectIDs: [ds.id]),
            TodoTask(title: "Leer «El diseño de las cosas cotidianas»"),
            // Completed, on several days, for the history
            TodoTask(title: "Actualizar iconos de la app", priority: .medium, day: day(0), projectIDs: [kubo.id],
                     completedAt: Date()),
            TodoTask(title: "Responder correos", day: day(0), completedAt: Date().addingTimeInterval(-3600)),
            TodoTask(title: "Guion de la entrevista", priority: .medium, day: day(-1), projectIDs: [research.id],
                     completedAt: done(-1)),
            TodoTask(title: "Lavadora", day: day(-1), projectIDs: [casa.id], completedAt: done(-1, hour: 10)),
            TodoTask(title: "Componente de botón", priority: .high, day: day(-3), projectIDs: [ds.id],
                     completedAt: done(-3)),
            TodoTask(title: "Comprar billetes de avión", priority: .high, projectIDs: [viajes.id],
                     completedAt: done(-8)),
            TodoTask(title: "Analítica de sangre", day: day(-20), projectIDs: [salud.id], completedAt: done(-20, hour: 9)),
        ]
    }
}
