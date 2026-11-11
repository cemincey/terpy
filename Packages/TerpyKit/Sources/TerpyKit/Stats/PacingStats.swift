import Foundation

/// A tolerance break the owner logs (§7.9; optional, off by default).
public struct ToleranceBreak: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var startedAt: Date
    /// Optional goal the owner set. Terpy never suggests one.
    public var plannedDays: Int?
    public var endedAt: Date?

    public init(id: String = UUID().uuidString, startedAt: Date, plannedDays: Int? = nil, endedAt: Date? = nil) {
        self.id = id
        self.startedAt = startedAt
        self.plannedDays = plannedDays.map { Swift.max(1, $0) }
        self.endedAt = endedAt
    }

    public var isOngoing: Bool { endedAt == nil }

    /// Whole local days so far (or in total if ended).
    public func days(now: Date, calendar: Calendar) -> Int {
        Swift.max(0, CareCalendar.daysBetween(startedAt, endedAt ?? now, calendar: calendar))
    }
}

/// Daily pacing totals (§7.9). Facts only, no targets, no judgement (§12.2).
public struct PacingSummary: Sendable, Equatable {
    public var today: Int
    public var yesterday: Int
    public var sevenDayAverage: Double
    public var thirtyDayAverage: Double
    public var daysSinceLastSession: Int?
    /// Neutral one-liners for the card.
    public var lines: [String]
}

public struct ToleranceBreakSummary: Sendable, Equatable {
    public var current: ToleranceBreak?
    public var currentDays: Int?
    public var completedBreaks: Int
    public var longestDays: Int
    public var totalBreakDays: Int
    public var lines: [String]
}

/// Optional pacing / break totals. Both return nil unless the owner switched the feature on.
public enum PacingStats {
    public static func pacing(_ stats: StatsAggregator, now: Date, enabled: Bool) -> PacingSummary? {
        guard enabled else { return nil }
        let cal = stats.calendar
        let todayKey = CareCalendar.dayKey(now, calendar: cal)
        let yKey = CareCalendar.dayKey(CareCalendar.addingDays(-1, to: now, calendar: cal), calendar: cal)
        // Only sessions up to `now` count, so a future-dated record can't skew "today".
        let past = stats.counted.filter { $0.startedAt <= now }
        var perDay: [String: Int] = [:]
        for s in past { perDay[CareCalendar.dayKey(s.startedAt, calendar: cal), default: 0] += 1 }
        let today = perDay[todayKey] ?? 0
        let yesterday = perDay[yKey] ?? 0
        let avg7 = stats.recentDabsPerDay(now: now, days: 7)
        let avg30 = stats.recentDabsPerDay(now: now, days: 30)
        let since = past.last.map { CareCalendar.daysBetween($0.startedAt, now, calendar: cal) }
        var lines = ["Today: \(today) \(today == 1 ? "session" : "sessions")",
                     "Yesterday: \(yesterday)",
                     "7-day average: \(format(avg7)) per day"]
        if let d = since, d > 0 { lines.append("Last session: \(d) \(d == 1 ? "day" : "days") ago") }
        return PacingSummary(today: today, yesterday: yesterday, sevenDayAverage: avg7, thirtyDayAverage: avg30,
                             daysSinceLastSession: since, lines: lines)
    }

    public static func breaks(_ breaks: [ToleranceBreak], now: Date, calendar: Calendar, enabled: Bool) -> ToleranceBreakSummary? {
        guard enabled else { return nil }
        let current = breaks.filter(\.isOngoing).max { $0.startedAt < $1.startedAt }
        let done = breaks.filter { !$0.isOngoing }
        let lengths = done.map { $0.days(now: now, calendar: calendar) }
        let curDays = current?.days(now: now, calendar: calendar)
        var lines: [String] = []
        if let c = current, let d = curDays {
            var l = "Break: day \(d)"
            if let p = c.plannedDays { l += " of \(p)" }
            lines.append(l)
        }
        if !done.isEmpty {
            lines.append("Breaks logged: \(done.count)")
            lines.append("Longest: \(lengths.max() ?? 0) \((lengths.max() ?? 0) == 1 ? "day" : "days")")
        }
        if lines.isEmpty { lines.append("No breaks logged.") }
        return ToleranceBreakSummary(current: current, currentDays: curDays, completedBreaks: done.count,
                                     longestDays: Swift.max(lengths.max() ?? 0, curDays ?? 0),
                                     totalBreakDays: lengths.reduce(0, +) + (curDays ?? 0), lines: lines)
    }

    static func format(_ x: Double) -> String { String(format: "%.1f", x) }

    /// Words the pacing/break copy must never use (§12.2: neutral, no lectures). Tests scan `lines`.
    public static let bannedWords = ["should", "too many", "too much", "addict", "problem", "healthy", "unhealthy", "cut back", "warning"]
}
