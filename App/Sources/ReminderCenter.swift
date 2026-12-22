import AppLogic
import Observation
import UserNotifications

/// The training-day reminders. Everything here is local: nothing leaves the phone.
@MainActor @Observable
final class ReminderCenter {
    /// True when the user wants reminders but the iPhone does not allow them.
    private(set) var isBlocked = false

    func askPermission() async {
        let allowed = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        isBlocked = allowed != true
    }

    /// Makes the waiting reminders match the plan exactly.
    func sync(_ plan: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        let waiting = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Reminder.idPrefix) }
        let ids = Set(plan.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: waiting.filter { !ids.contains($0) })
        for reminder in plan {
            let content = UNMutableNotificationContent()
            content.title = Reminder.title
            content.body = Reminder.body
            content.sound = .default
            var when = DateComponents()
            (when.weekday, when.hour, when.minute) = (reminder.calendarWeekday, reminder.time.hour, reminder.time.minute)
            // The same name replaces the old one, so a day never rings twice.
            try? await center.add(
                UNNotificationRequest(identifier: reminder.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)))
        }
        isBlocked = plan.isEmpty ? false : await center.notificationSettings().authorizationStatus != .authorized
    }
}
