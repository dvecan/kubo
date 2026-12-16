import Foundation
import UserNotifications

/// Schedules a macOS notification for each task reminder.
/// The notification offers "Completar" and "Posponer 10 min"; clicking it opens the task.
@MainActor
final class Reminders: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Reminders()

    private static let category = "TASK_REMINDER"
    private static let completeAction = "COMPLETE"
    private static let snoozeAction = "SNOOZE"
    private static let snoozeMinutes = 10

    private weak var store: Store?

    /// Notifications need a real app bundle; `swift run` has none.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    func setUp(store: Store) {
        self.store = store
        guard let center else { return }
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [
                UNNotificationAction(identifier: Self.completeAction, title: String(localized: "Completar"), options: []),
                UNNotificationAction(identifier: Self.snoozeAction, title: String(localized: "Posponer \(Self.snoozeMinutes) min"), options: []),
            ], intentIdentifiers: [], options: []),
        ])
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        Task { @MainActor in self.resyncAll() }
    }

    /// Rebuilds every pending notification from the saved tasks (for example after an update).
    func resyncAll() {
        guard let center, store != nil else { return }
        // Snoozed reminders are kept: they are not built from the saved tasks.
        center.getPendingNotificationRequests { requests in
            let ids = requests.map(\.identifier).filter { !$0.hasSuffix("-snooze") }
            Task { @MainActor in
                self.center?.removePendingNotificationRequests(withIdentifiers: ids)
                for task in self.store?.tasks ?? [] { self.sync(id: task.id, task: task) }
            }
        }
    }

    func sync(id: UUID, task: TodoTask?) {
        guard let center else { return }
        center.removePendingNotificationRequests(withIdentifiers: [id.uuidString, id.uuidString + "-snooze"])
        guard let task, !task.isDone, let date = task.reminderDate, date > Date() else {
            if task == nil || task?.isDone == true {
                center.removeDeliveredNotifications(withIdentifiers: [id.uuidString, id.uuidString + "-snooze"])
            }
            return
        }
        let components = Cal.cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        center.add(UNNotificationRequest(identifier: id.uuidString, content: content(for: task), trigger: trigger))
    }

    private func content(for task: TodoTask) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = task.title
        var parts: [String] = []
        if let minutes = task.timeMinutes, let day = task.day {
            parts.append(String(localized: "Empieza \(Cal.relativeDay(day)) a las \(Cal.time(minutes))"))
        }
        let projects = task.projectIDs.compactMap { store?.project($0)?.name }
        if !projects.isEmpty { parts.append(projects.joined(separator: ", ")) }
        content.body = parts.isEmpty ? String(localized: "Recordatorio de Kubo") : parts.joined(separator: " · ")
        if let note = task.notes.split(separator: "\n").first { content.subtitle = String(note) }
        content.sound = .default
        content.categoryIdentifier = Self.category
        content.userInfo = ["taskID": task.id.uuidString]
        content.interruptionLevel = .active
        return content
    }

    private func snooze(_ task: TodoTask) {
        guard let center else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(Self.snoozeMinutes * 60), repeats: false)
        center.add(UNNotificationRequest(identifier: task.id.uuidString + "-snooze", content: content(for: task), trigger: trigger))
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let idString = response.notification.request.content.userInfo["taskID"] as? String
        Task { @MainActor in
            defer { completionHandler() }
            guard let idString, let id = UUID(uuidString: idString), let store = self.store, let task = store.task(id) else { return }
            switch action {
            case Self.completeAction:
                store.setDone(id, true)
            case Self.snoozeAction:
                self.snooze(task)
            case UNNotificationDefaultActionIdentifier:
                AppDelegate.shared.openPanel(editing: task)
            default:
                break
            }
        }
    }
}
