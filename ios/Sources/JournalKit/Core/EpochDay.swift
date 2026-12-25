import Foundation

/// Local-calendar epoch day utilities (days since 1970-01-01 in the user's local calendar/timezone).
/// Eliminates the UTC `timeIntervalSince1970 / 86400` off-by-one-day bug.
public enum EpochDay {
    private static let gregorianUTC: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }()

    public static func calendar(for zoneId: String? = nil) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        if let id = zoneId, let tz = TimeZone(identifier: id) {
            cal.timeZone = tz
        } else {
            cal.timeZone = TimeZone.current
        }
        return cal
    }

    public static func timeZone(for zoneId: String?) -> TimeZone {
        if let id = zoneId, let tz = TimeZone(identifier: id) {
            return tz
        }
        return TimeZone.current
    }

    /// Computes local epoch day (days since 1970-01-01) for `date` in `timeZone`.
    public static func from(date: Date, timeZone: TimeZone = .current) -> Int64 {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        return from(year: comps.year ?? 1970, month: comps.month ?? 1, day: comps.day ?? 1)
    }

    /// Computes local epoch day for epoch milliseconds in the given zone ID.
    public static func from(millis: Int64, zoneId: String? = nil) -> Int64 {
        from(date: Date(timeIntervalSince1970: Double(millis) / 1000.0), timeZone: timeZone(for: zoneId))
    }

    /// Computes epoch day from civil Y-M-D using Howard Hinnant's civil-from-days algorithm.
    public static func from(year: Int, month: Int, day: Int) -> Int64 {
        let y = Int64(year) - (month <= 2 ? 1 : 0)
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let m = Int64(month)
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + Int64(day) - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    /// Converts an epoch day back into civil (year, month, day).
    public static func components(for epochDay: Int64) -> (year: Int, month: Int, day: Int) {
        let z = epochDay + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        let year = y + (m <= 2 ? 1 : 0)
        return (Int(year), Int(m), Int(d))
    }

    /// Midnight local Date for the given epoch day in `timeZone`.
    public static func date(for epochDay: Int64, timeZone: TimeZone = .current, hour: Int = 12, minute: Int = 0) -> Date {
        let (y, m, d) = components(for: epochDay)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        var dc = DateComponents()
        dc.year = y
        dc.month = m
        dc.day = d
        dc.hour = hour
        dc.minute = minute
        dc.second = 0
        return cal.date(from: dc) ?? Date(timeIntervalSince1970: Double(epochDay) * 86400.0)
    }

    /// Today's epoch day in the user's local timezone.
    public static func today(timeZone: TimeZone = .current) -> Int64 {
        from(date: Date(), timeZone: timeZone)
    }

    /// Hour of day (0..23) for epoch millis in `zoneId`.
    public static func hour(forMillis millis: Int64, zoneId: String? = nil) -> Int {
        let cal = calendar(for: zoneId)
        return cal.component(.hour, from: Date(timeIntervalSince1970: Double(millis) / 1000.0))
    }

    /// ISO weekday: 1 = Monday ... 7 = Sunday (matches java.time.DayOfWeek.value).
    public static func isoWeekday(for epochDay: Int64) -> Int {
        // 1970-01-01 (epochDay 0) was Thursday (ISO 4).
        let mod = ((epochDay + 3) % 7 + 7) % 7
        return Int(mod) + 1
    }

    /// Number of days in a civil month.
    public static func daysInMonth(year: Int, month: Int) -> Int {
        let nextYear = month == 12 ? year + 1 : year
        let nextMonth = month == 12 ? 1 : month + 1
        return Int(from(year: nextYear, month: nextMonth, day: 1) - from(year: year, month: month, day: 1))
    }

    /// Returns a new timestamp (millis) keeping the same local time of day as `existingMillis`, moved to `newDayEpoch`.
    public static func withDay(existingMillis: Int64, newDayEpoch: Int64, zoneId: String? = nil) -> Int64 {
        let tz = timeZone(for: zoneId)
        let cal = calendar(for: zoneId)
        let oldDate = Date(timeIntervalSince1970: Double(existingMillis) / 1000.0)
        let hm = cal.dateComponents([.hour, .minute, .second], from: oldDate)
        let (y, m, d) = components(for: newDayEpoch)
        var dc = DateComponents()
        dc.year = y
        dc.month = m
        dc.day = d
        dc.hour = hm.hour ?? 12
        dc.minute = hm.minute ?? 0
        dc.second = hm.second ?? 0
        let newDate = cal.date(from: dc) ?? date(for: newDayEpoch, timeZone: tz)
        return Int64(newDate.timeIntervalSince1970 * 1000.0)
    }

    /// Returns a new timestamp (millis) keeping the same local day as `existingMillis`, moved to `hour:minute`.
    public static func withTime(existingMillis: Int64, hour: Int, minute: Int, zoneId: String? = nil) -> Int64 {
        let cal = calendar(for: zoneId)
        let oldDate = Date(timeIntervalSince1970: Double(existingMillis) / 1000.0)
        let ymd = cal.dateComponents([.year, .month, .day], from: oldDate)
        var dc = DateComponents()
        dc.year = ymd.year
        dc.month = ymd.month
        dc.day = ymd.day
        dc.hour = hour
        dc.minute = minute
        dc.second = 0
        let newDate = cal.date(from: dc) ?? oldDate
        return Int64(newDate.timeIntervalSince1970 * 1000.0)
    }

    /// Month-day key `(month, day)` for "On this day" lookups.
    public static func monthDay(for epochDay: Int64) -> (month: Int, day: Int) {
        let (_, m, d) = components(for: epochDay)
        return (m, d)
    }

    /// Formats epoch day as ISO YYYY-MM-DD.
    public static func isoString(for epochDay: Int64) -> String {
        let (y, m, d) = components(for: epochDay)
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// Parses YYYY-MM-DD into an epoch day.
    public static func parseIso(_ string: String) -> Int64? {
        let parts = string.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]),
              (1...12).contains(m),
              (1...31).contains(d) else { return nil }
        return from(year: y, month: m, day: d)
    }
}

/// Shared display formatters matching Android `Fmt`.
public enum JournalFmt {
    public static func date(_ millis: Int64, zoneId: String? = nil) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        f.timeZone = EpochDay.timeZone(for: zoneId)
        return f.string(from: Date(timeIntervalSince1970: Double(millis) / 1000.0))
    }

    public static func time(_ millis: Int64, zoneId: String? = nil) -> String {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        f.timeZone = EpochDay.timeZone(for: zoneId)
        return f.string(from: Date(timeIntervalSince1970: Double(millis) / 1000.0))
    }

    public static func dateTime(_ millis: Int64, zoneId: String? = nil) -> String {
        "\(date(millis, zoneId: zoneId))  \(time(millis, zoneId: zoneId))"
    }

    public static func fullDate(epochDay: Int64) -> String {
        let f = DateFormatter()
        f.dateStyle = .full
        f.timeStyle = .none
        return f.string(from: EpochDay.date(for: epochDay))
    }

    public static func monthYear(year: Int, month: Int) -> String {
        let f = DateFormatter()
        f.dateFormat = "MMMM yyyy"
        return f.string(from: EpochDay.date(for: EpochDay.from(year: year, month: month, day: 1)))
    }

    public static func monthYear(epochDay: Int64) -> String {
        let (y, m, _) = EpochDay.components(for: epochDay)
        return monthYear(year: y, month: m)
    }

    public static func weekdayShortUpper(epochDay: Int64) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE"
        return f.string(from: EpochDay.date(for: epochDay)).uppercased()
    }

    public static func relativeDay(epochDay: Int64, today: Int64 = EpochDay.today()) -> String {
        if epochDay == today { return "Today" }
        if epochDay == today - 1 { return "Yesterday" }
        if epochDay == today + 1 { return "Tomorrow" }
        let f = DateFormatter()
        f.dateFormat = "EEE, MMM d, yyyy"
        return f.string(from: EpochDay.date(for: epochDay))
    }

    public static func count(_ n: Int, _ noun: String) -> String {
        if n == 1 { return "1 \(noun)" }
        if noun.hasSuffix("y"), noun.count > 1 {
            let before = noun[noun.index(noun.endIndex, offsetBy: -2)]
            if !"aeiou".contains(before) {
                return "\(n) \(noun.dropLast())ies"
            }
        }
        return "\(n) \(noun)s"
    }

    public static func words(_ n: Int) -> String {
        if n >= 10_000 {
            return String(format: "%.1fk", Double(n) / 1000.0)
        }
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        return nf.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    public static func duration(ms: Int64) -> String {
        let s = max(0, ms / 1000)
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    public static func fileSize(_ bytes: Int64) -> String {
        if bytes >= 1_073_741_824 { return String(format: "%.1f GB", Double(bytes) / 1_073_741_824.0) }
        if bytes >= 1_048_576 { return String(format: "%.1f MB", Double(bytes) / 1_048_576.0) }
        if bytes >= 1024 { return String(format: "%.0f KB", Double(bytes) / 1024.0) }
        return "\(bytes) B"
    }

    public static func number(_ value: Double) -> String {
        if value.truncatingRemainder(dividingBy: 1.0) == 0 {
            return "\(Int(value))"
        }
        return String(format: "%.1f", value)
    }

    public static func compactNumber(_ value: Double) -> String {
        if value >= 1000 {
            return String(format: "%.1fk", value / 1000.0)
        }
        return number(value)
    }
}
