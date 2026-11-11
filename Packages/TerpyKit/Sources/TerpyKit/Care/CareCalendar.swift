import Foundation

/// Calendar helpers shared by Care, Stats and the reminder scheduler (M8).
///
/// Every function takes an explicit `Calendar` (with its time zone set) so results are
/// deterministic in tests and match the phone's local day in the app. Nothing here reads the
/// system clock or the current time zone.
public enum CareCalendar {
    /// A Gregorian calendar in `timeZone`, weeks starting Monday (ISO-like).
    public static func gregorian(timeZone: TimeZone, firstWeekday: Int = 2) -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.firstWeekday = firstWeekday
        c.minimumDaysInFirstWeek = 4
        return c
    }

    /// Local start of the day containing `date`.
    public static func startOfDay(_ date: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: date)
    }

    /// `"yyyy-MM-dd"` for the local day containing `date`. Built from components, not a
    /// DateFormatter, so it is locale-independent.
    public static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        // Manual padding: `String(format: "%d", Int)` reads 32 bits on Windows (LLP64).
        return pad(c.year ?? 0, 4) + "-" + pad(c.month ?? 0, 2) + "-" + pad(c.day ?? 0, 2)
    }

    static func pad(_ n: Int, _ width: Int) -> String {
        let s = String(n)
        return s.count >= width ? s : String(repeating: "0", count: width - s.count) + s
    }

    /// Whole local days from `from` to `to` (midnight-to-midnight; negative if `to` is earlier).
    public static func daysBetween(_ from: Date, _ to: Date, calendar: Calendar) -> Int {
        let a = calendar.startOfDay(for: from)
        let b = calendar.startOfDay(for: to)
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    /// `date` moved by `days` local days (DST-safe).
    public static func addingDays(_ days: Int, to date: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date.addingTimeInterval(Double(days) * 86_400)
    }

    /// The local day containing `date`, at `hour:minute`.
    public static func at(hour: Int, minute: Int = 0, onDayOf date: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start)
            ?? start.addingTimeInterval(Double(hour * 3600 + minute * 60))
    }
}
