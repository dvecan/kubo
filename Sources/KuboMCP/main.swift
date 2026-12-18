import Foundation

// kubo-mcp: an MCP server over stdio that lets Claude read Kubo's tasks and add, schedule, complete or delete them.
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

let tools: [[String: Any]] = [
    [
        "name": "list_tasks",
        "description": "Lists Kubo's pending tasks (with their id, day, time and projects), the tasks without a date, and the projects. Also says today's date.",
        "inputSchema": ["type": "object", "properties": [String: Any]()],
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
                "project": ["type": "string", "description": "Project name; a new one is created if none matches"],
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
        "name": "complete_task",
        "description": "Marks a task (id from list_tasks) as done.",
        "inputSchema": ["type": "object", "properties": ["id": ["type": "string"]], "required": ["id"]],
    ],
    [
        "name": "delete_task",
        "description": "Deletes a task (id from list_tasks). Confirm with the user first.",
        "inputSchema": ["type": "object", "properties": ["id": ["type": "string"]], "required": ["id"]],
        "annotations": ["destructiveHint": true],
    ],
]

struct ToolError: Error { let message: String }

func listTasks() throws -> String {
    let url = folder.appendingPathComponent("kubo.json")
    guard let data = try? Data(contentsOf: url) else { return "Kubo has no tasks yet." }
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw ToolError(message: "Could not read Kubo's data.")
    }
    let projects = (root["projects"] as? [[String: Any]] ?? [])
    let names = Dictionary(projects.compactMap { p in (p["id"] as? String).map { ($0, p["name"] as? String ?? "") } },
                           uniquingKeysWith: { a, _ in a })
    let iso = ISO8601DateFormatter()
    var dated: [(Date, String)] = []
    var undated: [String] = []
    for t in root["tasks"] as? [[String: Any]] ?? [] where t["completedAt"] == nil {
        var line = "- [\(t["id"] as? String ?? "")] \(t["title"] as? String ?? "")"
        let day = (t["day"] as? String).flatMap(iso.date)
        if let day {
            line += " — \(dayFormat.string(from: day))"
            if let m = t["timeMinutes"] as? Int { line += String(format: " %02d:%02d", m / 60, m % 60) }
        }
        let tags = (t["projectIDs"] as? [String] ?? []).compactMap { names[$0] }
        if !tags.isEmpty { line += " (\(tags.joined(separator: ", ")))" }
        if let notes = t["notes"] as? String, !notes.isEmpty { line += "\n  Notes: \(notes)" }
        if let day { dated.append((day.addingTimeInterval(Double(t["timeMinutes"] as? Int ?? 0) * 60), line)) } else { undated.append(line) }
    }
    let weekday = DateFormatter()
    weekday.dateFormat = "EEEE"
    return """
        Today: \(dayFormat.string(from: Date())) (\(weekday.string(from: Date())))

        Pending with a date:
        \(dated.isEmpty ? "(none)" : dated.sorted { $0.0 < $1.0 }.map(\.1).joined(separator: "\n"))

        Without a date:
        \(undated.isEmpty ? "(none)" : undated.joined(separator: "\n"))

        Projects: \(projects.compactMap { $0["name"] as? String }.joined(separator: ", "))
        """
}

/// Leaves the request in Inbox/. Written under another name first, so Kubo never reads half a file.
func queue(_ request: [String: Any]) throws {
    try FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
    let name = "\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString)"
    let temp = inbox.appendingPathComponent(name + ".tmp")
    try JSONSerialization.data(withJSONObject: request).write(to: temp)
    try FileManager.default.moveItem(at: temp, to: inbox.appendingPathComponent(name + ".json"))
}

func checkDayAndTime(_ args: [String: Any]) throws {
    if let day = args["day"] as? String, dayFormat.date(from: day) == nil {
        throw ToolError(message: "day must be yyyy-MM-dd.")
    }
    if let time = args["time"] as? String {
        let p = time.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2, (0..<24).contains(p[0]), (0..<60).contains(p[1]) else {
            throw ToolError(message: "time must be HH:mm.")
        }
    }
}

let pending = "Kubo applies it right away if it is open, otherwise the next time it opens."

func call(_ name: String, _ args: [String: Any]) throws -> String {
    switch name {
    case "list_tasks":
        return try listTasks()
    case "add_task":
        guard let title = (args["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            throw ToolError(message: "title is required.")
        }
        try checkDayAndTime(args)
        let id = UUID().uuidString
        var request: [String: Any] = ["action": "add", "id": id, "title": title]
        for key in ["notes", "day", "time", "project"] { request[key] = args[key] as? String }
        try queue(request)
        return "Task \"\(title)\" sent to Kubo (id \(id)). \(pending)"
    case "schedule_task":
        guard let id = args["id"] as? String, UUID(uuidString: id) != nil else { throw ToolError(message: "id must be a task id from list_tasks.") }
        try checkDayAndTime(args)
        var request: [String: Any] = ["action": "schedule", "id": id]
        for key in ["day", "time"] { request[key] = args[key] as? String }
        try queue(request)
        return "Change sent to Kubo. \(pending)"
    case "complete_task", "delete_task":
        guard let id = args["id"] as? String, UUID(uuidString: id) != nil else { throw ToolError(message: "id must be a task id from list_tasks.") }
        try queue(["action": name == "complete_task" ? "complete" : "delete", "id": id])
        return "\(name == "complete_task" ? "Completion" : "Deletion") sent to Kubo. \(pending)"
    default:
        throw ToolError(message: "Unknown tool \(name).")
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
            "capabilities": ["tools": [String: Any]()],
            "serverInfo": ["name": "kubo", "version": "1.0"],
        ]
    case "ping":
        result = [String: Any]()
    case "tools/list":
        result = ["tools": tools]
    case "tools/call":
        do {
            let text = try call(params["name"] as? String ?? "", params["arguments"] as? [String: Any] ?? [:])
            result = ["content": [["type": "text", "text": text]]]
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
