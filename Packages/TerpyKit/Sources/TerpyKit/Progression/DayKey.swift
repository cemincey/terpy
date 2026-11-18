import Foundation

/// Local-day and ISO-week keys for Progression (§5). Everything takes an explicit `Calendar`
/// (time zone set) so results are deterministic and match the phone's local day in the app.
public enum DayKey {
    /// `"yyyy-MM-dd"` for the local day containing `date`.
    public static func key(_ date: Date, calendar: Calendar) -> String {
        CareCalendar.dayKey(date, calendar: calendar)
    }

    /// Start of the local day named by `key`, or nil if the key is malformed.
    public static func date(_ key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var comps = DateComponents()
        comps.year = y
        comps.month = m
        comps.day = d
        guard let date = calendar.date(from: comps) else { return nil }
        return calendar.startOfDay(for: date)
    }

    /// The day key `days` local days after `key` (negative goes back).
    public static func adding(_ days: Int, to key: String, calendar: Calendar) -> String? {
        guard let d = date(key, calendar: calendar) else { return nil }
        return Self.key(CareCalendar.addingDays(days, to: d, calendar: calendar), calendar: calendar)
    }

    /// Whole local days from `a` to `b` (negative if `b` is earlier), or nil for a malformed key.
    public static func daysBetween(_ a: String, _ b: String, calendar: Calendar) -> Int? {
        guard let da = date(a, calendar: calendar), let db = date(b, calendar: calendar) else { return nil }
        return CareCalendar.daysBetween(da, db, calendar: calendar)
    }

    /// ISO-8601 week key (`"2026-W47"`): weeks start Monday, week 1 holds the year's first Thursday.
    /// Always computed on an ISO calendar in `calendar`'s time zone, whatever its own week settings.
    public static func weekKey(_ date: Date, calendar: Calendar) -> String {
        let iso = CareCalendar.gregorian(timeZone: calendar.timeZone)
        let year = iso.component(.yearForWeekOfYear, from: date)
        let week = iso.component(.weekOfYear, from: date)
        return CareCalendar.pad(year, 4) + "-W" + CareCalendar.pad(week, 2)
    }

    public static func weekKey(forDayKey key: String, calendar: Calendar) -> String? {
        date(key, calendar: calendar).map { weekKey($0, calendar: calendar) }
    }
}
