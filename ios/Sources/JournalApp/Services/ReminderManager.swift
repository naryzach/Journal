import Foundation
import UserNotifications
#if canImport(JournalKit)
import JournalKit
#endif

/// Hands the reminders to iOS, which shows them at their time. They never contain anything from the journal.
@MainActor
public final class ReminderManager {
    private var planned: [PlannedReminder]?
    private var work: Task<Void, Never>?

    public init() {}

    public enum Permission { case unknown, granted, denied }

    public static func permission() async -> Permission {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: return .unknown
        case .denied: return .denied
        default: return .granted
        }
    }

    /// Asks the user, once. Afterwards iOS answers by itself.
    @discardableResult
    public static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Only does something when the plan is another one than last time.
    /// - Parameter asking: whether the user may be asked for permission now, because they just set a reminder.
    public func apply(_ plan: [PlannedReminder], asking: Bool = false) {
        guard plan != planned || asking else { return }
        planned = plan
        let before = work
        before?.cancel()
        work = Task {
            // One after the other, or an old plan could end up over the new one.
            await before?.value
            if !plan.isEmpty {
                if asking { await Self.requestPermission() }
                guard await Self.permission() == .granted else {
                    planned = nil
                    return
                }
            }
            guard !Task.isCancelled else { return }
            let center = UNUserNotificationCenter.current()
            let old = await center.pendingNotificationRequests().map(\.identifier).filter {
                $0.hasPrefix(ReminderPlan.writingPrefix) || $0.hasPrefix(ReminderPlan.habitPrefix)
            }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for reminder in plan {
                guard !Task.isCancelled else { return }
                try? await center.add(Self.request(reminder))
            }
        }
    }

    private static func request(_ reminder: PlannedReminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        var time = DateComponents()
        time.hour = reminder.hour
        time.minute = reminder.minute
        if let day = reminder.onlyOn {
            let date = EpochDay.components(for: day)
            time.year = date.year
            time.month = date.month
            time.day = date.day
        } else if let day = reminder.weekday {
            // 1 is Sunday for iOS.
            time.weekday = day % 7 + 1
        }
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: reminder.onlyOn == nil)
        return UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
    }

    public static func postBackupNotification(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "journal.backup", content: content, trigger: nil))
    }
}
