import Foundation

/// Wall-clock time for The House, built on the injected `TerpyClock` (§5.2): `now` is
/// `epoch + clock.now`. The app passes `SystemClock()` with `epoch: Date()` at launch; tests
/// pass a `ManualClock` and a fixed epoch, so local-day and ISO-week boundaries are exact.
public struct EconomyTime: Sendable {
    public let clock: any TerpyClock
    public let epoch: Date
    public let calendar: Calendar

    public init(clock: any TerpyClock, epoch: Date, calendar: Calendar) {
        self.clock = clock
        self.epoch = epoch
        self.calendar = calendar
    }

    /// Real time in the phone's current time zone (app use).
    public static func system(timeZone: TimeZone = .current) -> EconomyTime {
        EconomyTime(clock: SystemClock(), epoch: Date(), calendar: CareCalendar.gregorian(timeZone: timeZone))
    }

    public var now: Date { epoch.addingTimeInterval(clock.now) }

    /// `"yyyy-MM-dd"` for the local day containing `date` (default: now).
    public func dayKey(_ date: Date? = nil) -> String {
        CareCalendar.dayKey(date ?? now, calendar: calendar)
    }

    /// `"YYYY-Www"` ISO week (Monday start, week 1 has ≥ 4 days) containing `date`.
    public func weekKey(_ date: Date? = nil) -> String {
        EconomyTime.weekKey(date ?? now, calendar: calendar)
    }

    public static func weekKey(_ date: Date, calendar: Calendar) -> String {
        var cal = calendar
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        let c = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return CareCalendar.pad(c.yearForWeekOfYear ?? 0, 4) + "-W" + CareCalendar.pad(c.weekOfYear ?? 0, 2)
    }
}

/// Persisted RNG state for The House (§6.2). Each draw gets its own `FaceoffRandom` derived
/// from the base seed and the draw counter, and the counter advances by one per draw, so a
/// restored archive continues exactly where it stopped and a killed app never rerolls.
public struct EconomyRNGState: Codable, Sendable, Equatable {
    public let seed: UInt64
    public private(set) var draws: UInt64

    public init(seed: UInt64, draws: UInt64 = 0) {
        self.seed = seed
        self.draws = draws
    }

    /// The generator for the next draw, plus its draw number (1-based). Advances the state.
    public mutating func nextDraw() -> (number: UInt64, rng: FaceoffRandom) {
        draws &+= 1
        return (draws, FaceoffRandom(seed: FaceoffRandom.derive(seed, draws)))
    }
}
