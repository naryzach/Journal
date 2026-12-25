import Foundation
import UserNotifications
#if canImport(JournalKit)
import JournalKit
#endif

/// Schedules daily writing reminders, per-habit daily reminders, and background backup completion notifications.
/// Never displays journal content in notification text for privacy.
public enum ReminderManager {
    private static let writingPrefix = "journal.writing.reminder."
    private static let habitPrefix = "journal.habit.reminder."

    public static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    public static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    public static func syncWritingReminder(settings: AppSettings) {
        let center = UNUserNotificationCenter.current()
        let ids = (1...7).map { "\(writingPrefix)\($0)" }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        guard settings.reminderEnabled else { return }

        Task {
            let granted = await requestPermission()
            guard granted else { return }
            for isoDay in 1...7 {
                let bit = 1 << (isoDay - 1)
                guard (settings.reminderDays & bit) != 0 else { continue }
                let appleWeekday = isoDay == 7 ? 1 : isoDay + 1 // Sun=1, Mon=2..Sat=7
                var comps = DateComponents()
                comps.weekday = appleWeekday
                comps.hour = settings.reminderHour
                comps.minute = settings.reminderMinute

                let content = UNMutableNotificationContent()
                content.title = "Time to write"
                content.body = "Take a quiet minute to jot down how today felt."
                content.sound = .default

                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                let req = UNNotificationRequest(identifier: "\(writingPrefix)\(isoDay)", content: content, trigger: trigger)
                try? await center.add(req)
            }
        }
    }

    public static func syncHabitReminders(habits: [Habit]) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let oldIds = requests.map(\.identifier).filter { $0.hasPrefix(habitPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: oldIds)

            let activeWithReminder = habits.filter { !$0.archived && $0.reminderTime != nil }
            guard !activeWithReminder.isEmpty else { return }

            Task {
                let granted = await requestPermission()
                guard granted else { return }
                for habit in activeWithReminder {
                    guard let timeStr = habit.reminderTime else { continue }
                    let parts = timeStr.split(separator: ":").compactMap { Int($0) }
                    let hour = parts.first ?? 9
                    let minute = parts.count > 1 ? parts[1] : 0

                    let content = UNMutableNotificationContent()
                    content.title = "\(habit.icon) \(habit.name)"
                    content.body = habit.description.isEmpty ? "Time for your daily habit." : habit.description
                    content.sound = .default

                    if habit.frequencyType == .specificDays {
                        for isoDay in 1...7 {
                            let bit = 1 << (isoDay - 1)
                            guard (habit.daysOfWeek & bit) != 0 else { continue }
                            var comps = DateComponents()
                            comps.weekday = isoDay == 7 ? 1 : isoDay + 1
                            comps.hour = hour
                            comps.minute = minute
                            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                            let req = UNNotificationRequest(identifier: "\(habitPrefix)\(habit.id).\(isoDay)", content: content, trigger: trigger)
                            try? await center.add(req)
                        }
                    } else {
                        var comps = DateComponents()
                        comps.hour = hour
                        comps.minute = minute
                        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                        let req = UNNotificationRequest(identifier: "\(habitPrefix)\(habit.id)", content: content, trigger: trigger)
                        try? await center.add(req)
                    }
                }
            }
        }
    }

    public static func postBackupNotification(title: String, body: String) {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: "journal.backup.\(UUID().uuidString)", content: content, trigger: nil)
        center.add(req)
    }
}
