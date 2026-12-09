import Foundation
import EventKit
import UserNotifications

enum TaskReminderService {
    static func refresh(_ tasks: [StudyTask], enabled: Bool) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let old = pending.filter {$0.identifier.hasPrefix("nailong.task.")}.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: old)
        guard enabled, !Task.isCancelled else { return }
        let settings = await center.notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return }
        let now = Date()
        let candidates = tasks.filter {!$0.status.closed}.flatMap { task in
            task.reminders.filter {$0 > now}.map {(task,$0)}
        }.sorted {$0.1 < $1.1}
        let available = max(0, 64 - (pending.count - old.count))
        for (task, date) in candidates.prefix(available) {
            guard !Task.isCancelled else { return }
            let content = UNMutableNotificationContent()
            // Avoid leaking task content through the lock screen.
            content.title = "nailong · 任务提醒"
            content.body = "打开 nailong 查看待处理任务。"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1,date.timeIntervalSinceNow), repeats: false)
            let id = "nailong.task.\(task.id.uuidString).\(Int(date.timeIntervalSince1970))"
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
@MainActor
final class AppleReminderBridge {
    static let shared = AppleReminderBridge()
    private let store = EKEventStore()
    /// Explicit one-way export/update. No permission is needed for local tasks.
    func export(_ task: StudyTask) async throws -> String {
        let granted: Bool
        if #available(iOS 17.0, *) { granted = try await store.requestFullAccessToReminders() }
        else { granted = try await store.requestAccess(to: .reminder) }
        guard granted else { throw NLFailure("提醒事项访问未授权；本地任务不受影响") }
        let old = task.reminderIdentifier.flatMap { store.calendarItem(withIdentifier: $0) as? EKReminder }
        let reminder = old ?? EKReminder(eventStore: store)
        if old == nil {
            guard let calendar = store.defaultCalendarForNewReminders() else { throw NLFailure("没有可写入的系统提醒事项列表") }
            reminder.calendar = calendar
        }
        reminder.title = task.title; reminder.notes = task.details
        reminder.priority = task.priority == .high ? 1 : task.priority == .medium ? 5 : task.priority == .low ? 9 : 0
        reminder.isCompleted = task.status == .completed
        reminder.dueDateComponents = task.due.map {
            var c = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute,.second], from: $0)
            c.timeZone = Calendar.current.timeZone; return c
        }
        reminder.alarms = task.reminders.filter {$0 > Date()}.map { EKAlarm(absoluteDate: $0) }
        try store.save(reminder, commit: true)
        return reminder.calendarItemIdentifier
    }
}
