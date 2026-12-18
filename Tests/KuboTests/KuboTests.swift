import XCTest
@testable import Kubo

final class KuboTests: XCTestCase {
    /// Data written by an older version, with fields missing, must still open.
    func testDecodesOldDataWithMissingFields() throws {
        let json = #"{"id":"6F9619FF-8B86-D011-B42D-00CF4FC964FF","title":"Comprar pan"}"#
        let task = try JSONDecoder().decode(TodoTask.self, from: Data(json.utf8))
        XCTAssertEqual(task.title, "Comprar pan")
        XCTAssertEqual(task.priority, .none)
        XCTAssertNil(task.day)
        XCTAssertTrue(task.projectIDs.isEmpty)
        XCTAssertFalse(task.isDone)
    }

    /// Links saved as bare addresses, before they had names, still open.
    func testDecodesOldLinks() throws {
        let json = #"{"title":"x","links":["https://a.com",{"url":"https://b.com","name":"B"}]}"#
        let task = try JSONDecoder().decode(TodoTask.self, from: Data(json.utf8))
        XCTAssertEqual(task.links, [WebLink(URL(string: "https://a.com")!), WebLink(URL(string: "https://b.com")!, name: "B")])
        XCTAssertEqual(task.links.map(\.title), ["https://a.com", "B"])
    }

    func testRoundTrip() throws {
        var task = TodoTask(title: "Llamar", priority: .high, day: Cal.today, timeMinutes: 600)
        task.reminder = .before(minutes: 15)
        task.audio = AudioNote(fileName: "a.m4a", duration: 3, waveform: [0.1, 0.5])
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let back = try decoder.decode(TodoTask.self, from: encoder.encode(task))
        XCTAssertEqual(back.title, task.title)
        XCTAssertEqual(back.reminder, task.reminder)
        XCTAssertEqual(back.audio, task.audio)
    }

    func testReminderBeforeTime() {
        let task = TodoTask(title: "x", day: Cal.today, timeMinutes: 10 * 60, reminder: .before(minutes: 15))
        XCTAssertEqual(task.reminderDate, Cal.date(Cal.today, minutes: 9 * 60 + 45))
    }

    func testRelativeReminderNeedsTime() {
        let task = TodoTask(title: "x", day: Cal.today, reminder: .before(minutes: 15))
        XCTAssertNil(task.reminderDate)
    }

    func testWeekStartsOnMonday() {
        let start = Cal.startOfWeek(Date())
        XCTAssertEqual(Cal.cal.component(.weekday, from: start), 2)
        XCTAssertEqual(Cal.days(ofWeek: start).count, 7)
    }

    /// A time of day stays the same on every day of the year, including the days the clocks change.
    func testTimeOfDayHoldsAcrossDaylightSaving() {
        var day = Cal.cal.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        for _ in 0..<365 {
            XCTAssertEqual(Cal.minutes(of: Cal.date(day, minutes: 10 * 60)), 10 * 60, "\(day)")
            day = Cal.add(days: 1, to: day)
        }
    }

    /// A day saved as midnight in a zone one hour east or west still lands on the same date here.
    func testSavedDaysFollowTimeZoneChanges() {
        let today = Cal.today
        XCTAssertEqual(Cal.normalizedDay(today.addingTimeInterval(-3600)), today)
        XCTAssertEqual(Cal.normalizedDay(today.addingTimeInterval(3600)), today)
        XCTAssertEqual(Cal.normalizedDay(today), today)
    }

    /// A damaged data file is set aside and the tasks come back from the latest backup,
    /// voice notes included.
    @MainActor
    func testRecoversFromBackupWhenDataFileIsDamaged() throws {
        let dir = try makeDataFolder(dataFile: "{ not json", backup: true)
        let store = Store(demo: false, folder: dir)
        XCTAssertEqual(store.tasks.map(\.title), ["Desde la copia"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Audio/nota.m4a").path))
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("kubo-unreadable-") })
    }

    /// With nothing readable, voice notes are kept rather than treated as unused.
    @MainActor
    func testKeepsVoiceNotesWhenNothingCanBeRead() throws {
        let dir = try makeDataFolder(dataFile: "{ not json", backup: false)
        _ = Store(demo: false, folder: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Audio/nota.m4a").path))
    }

    /// A recording nothing points to is removed at launch; the ones tasks use stay.
    @MainActor
    func testRemovesOnlyUnusedVoiceNotes() throws {
        let dir = try makeDataFolder(dataFile: "{ not json", backup: true)
        try Data().write(to: dir.appendingPathComponent("Audio/suelta.m4a"))
        _ = Store(demo: false, folder: dir)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Audio/nota.m4a").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Audio/suelta.m4a").path))
    }

    private func makeDataFolder(dataFile: String, backup: Bool) throws -> URL {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir.appendingPathComponent("Audio"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("Backups"), withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent("Audio/nota.m4a"))
        try Data(dataFile.utf8).write(to: dir.appendingPathComponent("kubo.json"))
        if backup {
            let json = #"{"version":1,"projects":[],"tasks":[{"title":"Desde la copia","audio":{"fileName":"nota.m4a","duration":2}}]}"#
            try Data(json.utf8).write(to: dir.appendingPathComponent("Backups/kubo-2026-12-01.json"))
        }
        addTeardownBlock { try? fm.removeItem(at: dir) }
        return dir
    }

    /// Jumping to a far day shows its week, with that day selected.
    @MainActor
    func testGoToFarDate() {
        let ui = UIState()
        let day = Cal.add(days: 400, to: Cal.today)
        ui.go(to: day)
        XCTAssertEqual(ui.weekStart, Cal.startOfWeek(day))
        XCTAssertEqual(ui.selection, .day(day))
        XCTAssertEqual(ui.weekDirection, 1)
    }

    /// Month view's arrows keep the day number, clamped to the shorter month.
    @MainActor
    func testShiftMonthClampsDay() {
        let ui = UIState()
        let jan31 = Cal.cal.date(from: DateComponents(year: 2027, month: 1, day: 31))!
        ui.go(to: jan31)
        ui.shiftMonth(1)
        XCTAssertEqual(ui.selection, .day(Cal.cal.date(from: DateComponents(year: 2027, month: 2, day: 28))!))
        XCTAssertEqual(ui.weekStart, Cal.startOfWeek(ui.focusDay))
    }

    /// Projects saved with a space keep the icon that space gave them; a chosen icon wins.
    func testOldSpaceBecomesIcon() throws {
        let json = #"[{"name":"A","space":"work"},{"name":"B","space":"personal"},{"name":"C","space":"work","icon":"star"},{"name":"D"}]"#
        let projects = try JSONDecoder().decode([Project].self, from: Data(json.utf8))
        XCTAssertEqual(projects.map(\.symbol), ["briefcase", "person", "star", "folder"])
    }

    /// A project's panel keeps its own filters and day; going back restores the Kubo panel's.
    @MainActor
    func testPanelStateIsRestoredWhole() {
        let ui = UIState()
        let project = UUID()
        ui.projectFilter = [project]
        ui.selection = .undated
        ui.collapsed = [nil]
        let kubo = ui.saved

        ui.saved = UIState.Saved()
        XCTAssertTrue(ui.projectFilter.isEmpty)
        XCTAssertEqual(ui.selection, .day(Cal.today))

        ui.saved = kubo
        XCTAssertEqual(ui.projectFilter, [project])
        XCTAssertEqual(ui.selection, .undated)
        XCTAssertEqual(ui.collapsed, [nil])
    }

    func testWeekTitle() {
        let dec14 = Cal.cal.date(from: DateComponents(year: 2026, month: 12, day: 14))!
        XCTAssertEqual(Cal.weekTitle(weekStart: dec14).range, "14 – 20 diciembre")
        XCTAssertEqual(Cal.weekTitle(weekStart: dec14).year, "2026")
        let dec28 = Cal.cal.date(from: DateComponents(year: 2026, month: 12, day: 28))!
        XCTAssertEqual(Cal.weekTitle(weekStart: dec28).range, "28 dic – 3 ene")
        XCTAssertEqual(Cal.weekTitle(weekStart: dec28).year, "2026")
    }

    /// Project tabs always go after the Kubo tab; what does not fit is left out.
    func testProjectTabsLineUpAfterTheKuboTab() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let tab = CGRect(x: 600, y: 0, width: 132, height: 42)
        let rects = ProjectTabs.rects(lengths: [178, 178, 178], after: tab, edge: .bottom, in: screen)
        XCTAssertEqual(rects.count, 1)  // room on the right for one only
        XCTAssertEqual(rects[0].minX, tab.maxX + ProjectTabs.gap)
        let side = CGRect(x: 958, y: 600, width: 42, height: 132)
        let down = ProjectTabs.rects(lengths: [178, 178], after: side, edge: .right, in: screen)
        XCTAssertEqual(down.count, 2)
        XCTAssertTrue(down.allSatisfy { $0.maxY < side.minY && screen.contains($0) })
    }

    /// Reopening the Kubo panel goes back to today's list and keeps the filters.
    @MainActor
    func testBackToStartShowsTodayAndKeepsFilters() {
        let ui = UIState()
        ui.selection = .undated
        ui.showHistory = true
        ui.search = "x"
        ui.backToStart()
        XCTAssertEqual(ui.selection, .day(Cal.today))
        XCTAssertFalse(ui.showHistory)
        XCTAssertNil(ui.search)
    }

    /// At most 8 projects on the edge; one can still be taken off.
    @MainActor
    func testNoMoreThanEightDockedProjects() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = Store(demo: false, folder: dir)
        let ids = (0..<9).map { store.addProject(name: "P\($0)").id }
        ids.forEach(store.toggleDocked)
        XCTAssertEqual(store.projects.filter(\.docked).count, 8)
        XCTAssertFalse(store.canDock)
        store.toggleDocked(ids[0])
        XCTAssertTrue(store.canDock)
    }

    /// Reordering the edge tabs moves only the docked projects.
    @MainActor
    func testReorderDockedKeepsOtherProjectsInPlace() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = Store(demo: false, folder: dir)
        let a = store.addProject(name: "A")
        _ = store.addProject(name: "B")
        let c = store.addProject(name: "C")
        store.toggleDocked(a.id)
        store.toggleDocked(c.id)
        let before = store.projects.map(\.name)
        store.reorderProjects([c.id, a.id])
        XCTAssertEqual(store.projects.map(\.name), before.map { ["A": "C", "C": "A"][$0] ?? $0 })
    }

    /// Dragging a task swaps it among its own places; tasks of other days stay put.
    @MainActor func testReorderTasksKeepsOtherTasksInPlace() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = Store(demo: false, folder: dir)
        for title in ["A", "other day", "B", "C"] {
            store.upsert(TodoTask(title: title))
        }
        let ids = Dictionary(uniqueKeysWithValues: store.tasks.map { ($0.title, $0.id) })
        store.reorderTasks([ids["C"]!, ids["A"]!, ids["B"]!])
        XCTAssertEqual(store.tasks.map(\.title), ["C", "other day", "A", "B"])
    }

    /// Typed links get https:// when they lack a scheme; anything that is not a web link is refused.
    func testLinkFromText() {
        XCTAssertEqual(TodoTask.link(from: " figma.com/design/x ")?.absoluteString, "https://figma.com/design/x")
        XCTAssertEqual(TodoTask.link(from: "http://a.io")?.absoluteString, "http://a.io")
        XCTAssertNil(TodoTask.link(from: "hola mundo"))
        XCTAssertNil(TodoTask.link(from: "localhost"))
        XCTAssertNil(TodoTask.link(from: "javascript://x.com"))
    }

    /// A deleted task comes back in its place.
    @MainActor func testUndoDeletePutsTheTaskBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = Store(demo: false, folder: dir)
        for title in ["A", "B", "C"] { store.upsert(TodoTask(title: title)) }
        store.delete(store.tasks[1].id)
        XCTAssertEqual(store.tasks.map(\.title), ["A", "C"])
        store.undoDelete()
        XCTAssertEqual(store.tasks.map(\.title), ["A", "B", "C"])
        XCTAssertNil(store.deleted)
    }

    @MainActor func testCompletedByDayNewestFirstAndSearch() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = Store(demo: false, folder: dir)
        let casa = store.addProject(name: "Casa")
        let now = Date()
        store.upsert(TodoTask(title: "Viejo", completedAt: now.addingTimeInterval(-3 * 86_400)))
        store.upsert(TodoTask(title: "Fontanero", projectIDs: [casa.id], completedAt: now))
        store.upsert(TodoTask(title: "Pendiente"))
        store.upsert(TodoTask(title: "Compra", completedAt: now.addingTimeInterval(-60)))

        let days = store.completedByDay()
        XCTAssertEqual(days.map { $0.tasks.map(\.title) }.first?.count, 2)
        XCTAssertEqual(days.flatMap { $0.tasks.map(\.title) }, ["Fontanero", "Compra", "Viejo"])
        XCTAssertEqual(store.completedByDay(matching: "casa").flatMap { $0.tasks.map(\.title) }, ["Fontanero"])
        XCTAssertTrue(store.completedByDay(matching: "pendiente").isEmpty)
    }

    @MainActor func testAttachedFileIsCopiedAndGoesWithItsTask() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("factura.pdf")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("hola".utf8).write(to: source)

        let store = Store(demo: false, folder: dir.appendingPathComponent("data"))
        let file = try XCTUnwrap(store.addFile(from: source))
        try FileManager.default.removeItem(at: source)  // the copy does not depend on the original
        XCTAssertEqual(try Data(contentsOf: store.fileURL(file)), Data("hola".utf8))
        XCTAssertEqual(file.name, "factura.pdf")

        store.upsert(TodoTask(title: "Pagar", files: [file]))
        store.delete(store.tasks[0].id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(file).path), "kept while it can be undone")
        store.forgetDeleted()
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL(file).path))
    }

    /// The chosen colour and icon are saved; older data without them keeps the defaults.
    @MainActor func testProjectStyleIsSavedAndOptional() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = Store(demo: false, folder: dir)
        let p = store.addProject(name: "Huerto")
        XCTAssertEqual(store.project(p.id)?.symbol, "folder")
        var edited = p
        edited.colorIndex = 3; edited.icon = "house"; edited.name = "  Hogar "
        store.updateProject(edited)
        let again = Store(demo: false, folder: dir).project(p.id)
        XCTAssertEqual(again?.paletteIndex, 3)
        XCTAssertEqual(again?.symbol, "house")
        XCTAssertEqual(again?.name, "Hogar")

        let old = try JSONDecoder().decode(Project.self, from: Data(#"{"name":"A","space":"work"}"#.utf8))
        XCTAssertNil(old.colorIndex)
        XCTAssertEqual(old.symbol, "briefcase")
        XCTAssertTrue(Palette.projectColors.indices.contains(Project(name: "X", colorIndex: 99).paletteIndex))
    }

    @MainActor func testDeletingAProjectKeepsItsTasks() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = Store(demo: false, folder: dir)
        let a = store.addProject(name: "A"), b = store.addProject(name: "B")
        store.upsert(TodoTask(title: "T", projectIDs: [a.id, b.id]))
        XCTAssertEqual(store.taskCount(project: a.id), 1)
        store.deleteProject(a.id)
        XCTAssertNil(store.project(a.id))
        XCTAssertEqual(store.tasks.map(\.projectIDs), [[b.id]])
    }

    @MainActor func testPostponeRollOverAndSearch() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let store = Store(demo: false, folder: dir)
        let today = Cal.today, yesterday = Cal.add(days: -1, to: today)
        let alarm = Cal.date(yesterday, minutes: 600)
        let late = TodoTask(title: "Late", day: yesterday, reminder: .at(alarm))
        let done = TodoTask(title: "Done late", day: yesterday, completedAt: Date())
        let undated = TodoTask(title: "Someday", reminder: nil)
        [late, done, undated].forEach(store.upsert)

        // Pending past tasks come to today, with their fixed reminder; done and undated ones stay.
        store.rollOver()
        XCTAssertEqual(store.task(late.id)?.day, today)
        XCTAssertEqual(store.task(late.id)?.reminder, .at(Cal.add(days: 1, to: alarm)))
        XCTAssertEqual(store.task(done.id)?.day, yesterday)
        XCTAssertNil(store.task(undated.id)?.day)

        // Postponing to no date drops a "before" reminder, which needs a day.
        var timed = TodoTask(title: "Timed", day: today, timeMinutes: 600, reminder: .before(minutes: 15))
        store.upsert(timed)
        store.move(timed.id, to: nil)
        timed = try XCTUnwrap(store.task(timed.id))
        XCTAssertNil(timed.day)
        XCTAssertNil(timed.reminder)

        // Pending first, then by day; empty query finds nothing.
        XCTAssertEqual(store.search("late").map(\.title), ["Late", "Done late"])
        XCTAssertTrue(store.search("  ").isEmpty)
    }

    /// Tabs fit their name, up to a limit.
    func testProjectTabWidthFollowsTheName() {
        XCTAssertLessThan(ProjectTabs.length(of: "Casa"), ProjectTabs.length(of: "Design system"))
        XCTAssertEqual(ProjectTabs.shortName("Joureny Flow iteration V2"), "Joureny Flow iterat…")
        XCTAssertLessThan(ProjectTabs.length(of: "Casa"), ProjectTabs.length(of: "Casa", count: 12))
        XCTAssertEqual(ProjectTabs.length(of: "Joureny Flow iteration V2"), ProjectTabs.length(of: "Joureny Flow iteration V3"))
    }

    func testAsManyTabsShowWholeAsFit() {
        let vf = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let tab = CGRect(x: 960, y: 500, width: 40, height: 100)
        let g = ProjectTabs.gap
        // Room below the Kubo tab: 500. One whole (150) and three compact (50) fit, with the gaps; two whole do not.
        XCTAssertEqual(ProjectTabs.fullCount(full: [150, 150, 150, 150], compact: [50, 50, 50, 50], after: tab, edge: .right, in: vf), 1)
        XCTAssertEqual(ProjectTabs.fullCount(full: [100, 100, 100], compact: [50, 50, 50], after: tab, edge: .right, in: vf), 3 * 100 + 3 * g <= 500 ? 3 : 2)
        XCTAssertEqual(ProjectTabs.fullCount(full: [50], compact: [30], after: tab, edge: .right, in: vf), 1)
    }
}

@MainActor
final class PomodoroTests: XCTestCase {
    func testFocusRunsPausesAndEnds() {
        let p = Pomodoro()
        p.seconds = 25 * 60
        let t0 = Date(timeIntervalSince1970: 0)
        var finished = false
        p.onFinish = { finished = true }
        XCTAssertEqual(Pomodoro.clock(p.remaining), "25:00")
        p.start(now: t0)
        p.tick(now: t0 + 60)
        XCTAssertEqual(Pomodoro.clock(p.remaining), "24:00")
        p.pause(now: t0 + 60)
        p.tick(now: t0 + 600)  // paused: time does not go by
        XCTAssertEqual(Pomodoro.clock(p.remaining), "24:00")
        p.resume(now: t0 + 600)
        p.tick(now: t0 + 600 + 24 * 60)
        XCTAssertTrue(finished)
        XCTAssertEqual(p.phase, .done(at: t0 + 600 + 24 * 60))
        p.tick(now: t0 + 600 + 24 * 60 + Pomodoro.doneFor)
        XCTAssertEqual(p.phase, .ready)
        XCTAssertEqual(PomodoroTab.body(before: CGRect(x: 500, y: 0, width: 132, height: 42), edge: .bottom).maxX, 500 - ProjectTabs.gap)
    }

    /// Requests left by kubo-mcp add, schedule, complete, reopen, delete and change tasks, and every file is removed, bad ones too.
    @MainActor
    func testImportsInbox() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(demo: false, folder: dir)
        let inbox = store.inboxDirectory
        try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        let id = UUID(), done = UUID(), gone = UUID(), reopened = UUID()
        let requests = [
            #"{"action":"add","id":"\#(id)","title":" Llamar ","day":"2030-01-02","time":"9:30","projects":["Casa","Nuevo"],"reminderMinutesBefore":15}"#,
            #"{"action":"schedule","id":"\#(id)","day":"2030-01-05"}"#,
            #"{"action":"add","title":"Sin fecha"}"#,
            #"{"action":"add","id":"\#(done)","title":"Hecha"}"#,
            #"{"action":"complete","id":"\#(done)"}"#,
            #"{"action":"add","id":"\#(gone)","title":"Borrada"}"#,
            #"{"action":"add","id":"\#(reopened)","title":"Reabierta","priority":"low"}"#,
            #"{"action":"complete","id":"\#(reopened)"}"#,
            #"{"action":"reopen","id":"\#(reopened)"}"#,
            #"{"action":"delete","id":"\#(gone)"}"#,
            #"{"action":"update","id":"\#(id)","appendNotes":"Sala 2","links":[{"url":"meet.google.com/abc"},{"url":"figma.com/f","name":"Diseño"}],"priority":"high"}"#,
            #"{"action":"update","id":"\#(id)","links":[{"url":"https://meet.google.com/abc","name":"Meet"}],"removeLinks":["figma.com/f"]}"#,
            "{ not json",
        ]
        for (i, json) in requests.enumerated() {
            try Data(json.utf8).write(to: inbox.appendingPathComponent("\(i).json"))
        }
        store.importInbox()
        let task = try XCTUnwrap(store.task(id))
        XCTAssertEqual(task.title, "Llamar")
        XCTAssertEqual(task.day, Store.inboxDay("2030-01-05"))
        XCTAssertEqual(task.timeMinutes, 9 * 60 + 30)
        XCTAssertEqual(task.projectIDs.compactMap { store.project($0)?.name }, ["Casa", "Nuevo"])
        XCTAssertEqual(task.reminder, .before(minutes: 15))
        XCTAssertEqual(store.task(reopened)?.isDone, false)
        XCTAssertEqual(store.task(reopened)?.priority, .low)
        XCTAssertNil(store.tasks.first { $0.title == "Sin fecha" }?.day)
        XCTAssertEqual(store.task(done)?.isDone, true)
        XCTAssertNil(store.task(gone))
        XCTAssertEqual(task.notes, "Sala 2")
        XCTAssertEqual(task.links, [WebLink(URL(string: "https://meet.google.com/abc")!, name: "Meet")])
        XCTAssertEqual(task.priority, .high)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: inbox.path), [])
    }

    /// Completing a repeating task adds the next one; its voice note and files stay with the completed one.
    @MainActor
    func testRepeatingTaskComesBack() throws {
        let store = Store(demo: false, folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let friday = try XCTUnwrap(Store.inboxDay("2030-01-04"))
        var task = TodoTask(title: "Informe", day: friday, timeMinutes: 600, repeats: .weekdays)
        task.audio = AudioNote(fileName: "a.m4a", duration: 1)
        store.upsert(task)
        store.setDone(task.id, true)
        let next = try XCTUnwrap(store.tasks.first { !$0.isDone })
        XCTAssertEqual(next.day, Store.inboxDay("2030-01-07"))  // Monday, past the weekend
        XCTAssertEqual(next.repeats, .weekdays)
        XCTAssertEqual(next.timeMinutes, 600)
        XCTAssertNil(next.audio)
        XCTAssertNotNil(store.task(task.id)?.audio)
        store.setDone(task.id, true)  // already done: no second copy
        XCTAssertEqual(store.tasks.count, 2)
        XCTAssertEqual(Repeat.monthly.next(after: friday), Store.inboxDay("2030-02-04"))
    }

    /// Projects and focus requests from kubo-mcp.
    @MainActor
    func testInboxProjectsAndFocus() throws {
        let store = Store(demo: false, folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var focus: Int?
        store.onFocus = { focus = $0 }
        try FileManager.default.createDirectory(at: store.inboxDirectory, withIntermediateDirectories: true)
        let id = UUID()
        let requests = [
            #"{"action":"addProject","project":"Viajes"}"#,
            #"{"action":"updateProject","project":"viajes","newName":"Vacaciones","pinned":true}"#,
            #"{"action":"add","id":"\#(id)","title":"Billetes","projects":["Casa"],"day":"2030-01-02","repeats":"weekly"}"#,
            #"{"action":"update","id":"\#(id)","projects":["Vacaciones"],"repeats":"none"}"#,
            #"{"action":"focus","minutes":25}"#,
        ]
        for (i, json) in requests.enumerated() {
            try Data(json.utf8).write(to: store.inboxDirectory.appendingPathComponent("\(i).json"))
        }
        store.importInbox()
        let project = try XCTUnwrap(store.projects.first { $0.name == "Vacaciones" })
        XCTAssertTrue(project.docked)
        XCTAssertFalse(store.projects.contains { $0.name == "Viajes" })
        XCTAssertEqual(store.task(id)?.projectIDs, [project.id])
        XCTAssertNil(store.task(id)?.repeats)
        XCTAssertEqual(focus, 25)
    }

    /// A batch file holds several requests, applied in order: delete a project, reorder, attach, undo a delete.
    @MainActor
    func testInboxBatch() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(demo: false, folder: dir)
        try FileManager.default.createDirectory(at: store.inboxDirectory, withIntermediateDirectories: true)
        let doc = dir.appendingPathComponent("doc.txt")
        try Data("hola".utf8).write(to: doc)
        let a = UUID(), b = UUID()
        let batch = #"""
            [{"action":"add","id":"\#(a)","title":"A","projects":["Casa"]},
             {"action":"add","id":"\#(b)","title":"B"},
             {"action":"reorder","ids":["\#(b)","\#(a)"]},
             {"action":"attach","id":"\#(a)","path":"\#(doc.path)"},
             {"action":"deleteProject","project":"casa"},
             {"action":"delete","id":"\#(b)"},
             {"action":"undoDelete"}]
            """#
        try Data(batch.utf8).write(to: store.inboxDirectory.appendingPathComponent("1.json"))
        store.importInbox()
        XCTAssertEqual(store.tasks.map(\.title), ["B", "A"])
        let task = try XCTUnwrap(store.task(a))
        XCTAssertEqual(task.files.map(\.name), ["doc.txt"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(task.files[0]).path))
        XCTAssertTrue(task.projectIDs.isEmpty)
        XCTAssertFalse(store.projects.contains { $0.name == "Casa" })
    }

    func testUndoClaudeChange() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(demo: false, folder: dir)
        try FileManager.default.createDirectory(at: store.inboxDirectory, withIntermediateDirectories: true)
        func send(_ json: String) throws {
            try Data(json.utf8).write(to: store.inboxDirectory.appendingPathComponent("\(UUID()).json"))
            store.importInbox()
        }
        let doc = dir.appendingPathComponent("doc.txt")
        try Data("hola".utf8).write(to: doc)
        let a = UUID(), b = UUID(), c = UUID()
        try send(#"[{"action":"add","id":"\#(a)","title":"A","projects":["Casa"]},{"action":"add","id":"\#(b)","title":"B"},{"action":"attach","id":"\#(b)","path":"\#(doc.path)"}]"#)
        let file = try XCTUnwrap(store.task(b)?.files.first)
        // One batch: change A, delete B (with its file), add C, delete the project.
        try send(#"""
            [{"action":"update","id":"\#(a)","title":"A2"},{"action":"delete","id":"\#(b)"},
             {"action":"add","id":"\#(c)","title":"C"},{"action":"deleteProject","project":"Casa"}]
            """#)
        XCTAssertEqual(store.tasks.map(\.title), ["A2", "C"])
        try send(#"[{"action":"undoChange"}]"#)
        XCTAssertEqual(store.tasks.map(\.title), ["A", "B"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(file).path))
        XCTAssertEqual(store.task(a)?.projectIDs.compactMap { store.project($0)?.name }, ["Casa"])
        // The change before that (adding A and B) can be undone too, and then there is nothing left.
        try send(#"[{"action":"undoChange"}]"#)
        XCTAssertTrue(store.tasks.isEmpty)
        try send(#"[{"action":"undoChange"}]"#)
        XCTAssertTrue(store.tasks.isEmpty)

        // A task the user changed after Claude did is left as the user left it.
        try send(#"[{"action":"add","id":"\#(a)","title":"A"}]"#)
        try send(#"[{"action":"update","id":"\#(a)","title":"A de Claude"}]"#)
        var mine = try XCTUnwrap(store.task(a))
        mine.title = "A mía"
        store.upsert(mine)
        try send(#"[{"action":"undoChange"}]"#)
        XCTAssertEqual(store.task(a)?.title, "A mía")

        // Bringing back a deleted task isn't a change to undo: undo goes to the change before it.
        store.delete(a)
        try send(#"[{"action":"undoDelete"}]"#)
        try send(#"[{"action":"undoChange"}]"#)  // undoes adding A, which the user has since changed: kept
        XCTAssertEqual(store.task(a)?.title, "A mía")
    }

    func testInboxFixedReminderAndRemoveFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = Store(demo: false, folder: dir)
        try FileManager.default.createDirectory(at: store.inboxDirectory, withIntermediateDirectories: true)
        func send(_ json: String) throws {
            try Data(json.utf8).write(to: store.inboxDirectory.appendingPathComponent("\(UUID()).json"))
            store.importInbox()
        }
        let a = UUID()
        let doc = dir.appendingPathComponent("Doc.txt")
        try Data("hola".utf8).write(to: doc)
        try send(#"[{"action":"add","id":"\#(a)","title":"A","reminderAt":"2027-01-04 09:30"},{"action":"attach","id":"\#(a)","path":"\#(doc.path)"}]"#)
        let expected = Cal.cal.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9, minute: 30))!
        XCTAssertEqual(store.task(a)?.reminder, .at(expected))
        let file = try XCTUnwrap(store.task(a)?.files.first)
        try send(#"[{"action":"update","id":"\#(a)","removeFiles":["doc.TXT"]}]"#)
        XCTAssertEqual(store.task(a)?.files, [])
        // Kept on disk, so undoing the change brings the file back whole.
        try send(#"[{"action":"undoChange"}]"#)
        XCTAssertEqual(store.task(a)?.files, [file])
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL(file).path))
    }
}
