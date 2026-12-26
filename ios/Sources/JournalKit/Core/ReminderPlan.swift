import Foundation

/// A notification that the phone shows by itself, again and again or once.
public struct PlannedReminder: Equatable, Sendable {
    public var id: String
    public var title: String
    public var body: String
    public var hour: Int
    public var minute: Int
    /// 1 = Monday ... 7 = Sunday. Nil: every day.
    public var weekday: Int?
    /// Only on this one day.
    public var onlyOn: Int64?

    public init(id: String, title: String, body: String, hour: Int, minute: Int, weekday: Int? = nil, onlyOn: Int64? = nil) {
        self.id = id
        self.title = title
        self.body = body
        self.hour = hour
        self.minute = minute
        self.weekday = weekday
        self.onlyOn = onlyOn
    }
}

/// Which notifications the phone should show. iOS keeps the plan: the app isn't running when they are due.
public enum ReminderPlan {
    public static let writingPrefix = "journal.writing.reminder."
    public static let habitPrefix = "journal.habit.reminder."
    /// iOS forgets all but 64.
    static let limit = 60
    static let everyDay = 127

    /// - Parameter wroteToday: then there is nothing to remind of today, if the user wants it so.
    public static func make(settings: AppSettings, habits: [Habit], wroteToday: Bool, today: Int64 = EpochDay.today()) -> [PlannedReminder] {
        Array((writing(settings, wroteToday: wroteToday, today: today) + self.habits(habits)).prefix(limit))
    }

    private static func writing(_ settings: AppSettings, wroteToday: Bool, today: Int64) -> [PlannedReminder] {
        guard settings.reminderEnabled else { return [] }
        func reminder(_ name: String, weekday: Int? = nil, onlyOn: Int64? = nil) -> PlannedReminder {
            PlannedReminder(
                id: writingPrefix + name, title: "Time to write", body: "Take a quiet minute to jot down how today felt.",
                hour: settings.reminderHour, minute: settings.reminderMinute, weekday: weekday, onlyOn: onlyOn
            )
        }
        let leaveOutToday = wroteToday && settings.reminderSkipIfWritten
        if settings.reminderDays & everyDay == everyDay, !leaveOutToday { return [reminder("daily")] }
        return days(settings.reminderDays).map { day in
            // This weekday comes back next week. The app plans it anew when it is opened after today.
            leaveOutToday && day == EpochDay.isoWeekday(for: today) ? reminder("\(day)", onlyOn: today + 7) : reminder("\(day)", weekday: day)
        }
    }

    private static func habits(_ habits: [Habit]) -> [PlannedReminder] {
        habits.filter { !$0.archived }.flatMap { habit -> [PlannedReminder] in
            guard let (hour, minute) = time(habit.reminderTime) else { return [] }
            func reminder(_ name: String, weekday: Int? = nil) -> PlannedReminder {
                PlannedReminder(
                    id: habitPrefix + name, title: "\(habit.icon) \(habit.name)".trimmingCharacters(in: .whitespaces),
                    body: habit.description.isEmpty ? "Time for your habit." : habit.description,
                    hour: hour, minute: minute, weekday: weekday
                )
            }
            guard habit.frequencyType == .specificDays, habit.daysOfWeek & everyDay != everyDay else { return [reminder(habit.id)] }
            return days(habit.daysOfWeek).map { reminder("\(habit.id).\($0)", weekday: $0) }
        }
    }

    private static func days(_ mask: Int) -> [Int] { (1...7).filter { mask & (1 << ($0 - 1)) != 0 } }

    /// "07:30", as it is stored.
    public static func time(_ stored: String?) -> (hour: Int, minute: Int)? {
        let parts = (stored ?? "").split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return (parts[0], parts[1])
    }
}
