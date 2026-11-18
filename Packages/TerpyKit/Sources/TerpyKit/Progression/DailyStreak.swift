import Foundation

/// One finished Daily Challenge (the "completed" state shown for the local day; the result is kept).
public struct DailyCompletion: Codable, Sendable, Equatable {
    public var dayKey: String
    public var result: MatchOutcome
    /// Average Rip Score of the counted rounds.
    public var score: Double
    public var botID: String?
}

/// Daily Challenge completion by local day. Only the most recent days are kept.
public struct DailyState: Codable, Sendable, Equatable {
    public static let keepDays = 14
    public var completions: [String: DailyCompletion] = [:]
    public init() {}

    private enum CodingKeys: String, CodingKey { case completions }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        completions = try c.decodeIfPresent([String: DailyCompletion].self, forKey: .completions) ?? [:]
    }

    public func isCompleted(_ dayKey: String) -> Bool { completions[dayKey] != nil }

    mutating func record(_ completion: DailyCompletion) {
        completions[completion.dayKey] = completion
        if completions.count > Self.keepDays {
            for key in completions.keys.sorted().dropLast(Self.keepDays) { completions.removeValue(forKey: key) }
        }
    }
}

/// The Daily streak: consecutive local days with a completed Daily. The only streak in the app (§7).
/// Two freezes refill every Monday and are spent automatically on a missed day. A running tolerance
/// break pauses the streak (never loses it).
public struct StreakState: Codable, Sendable, Equatable {
    public var current: Int = 0
    public var best: Int = 0
    public var freezes: Int = DailyStreak.freezesPerWeek
    /// ISO week the freezes were last refilled for.
    public var freezeWeekKey: String?
    public var lastCompletedDay: String?
    /// Every day up to and including this one has been resolved (completed, frozen or paused).
    public var processedThrough: String?
    /// Days a freeze was spent on (most recent 14).
    public var frozenDays: [String] = []
    /// Total freezes ever spent.
    public var freezesUsed: Int = 0

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case current, best, freezes, freezeWeekKey, lastCompletedDay, processedThrough, frozenDays, freezesUsed
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        current = try c.decodeIfPresent(Int.self, forKey: .current) ?? 0
        best = try c.decodeIfPresent(Int.self, forKey: .best) ?? 0
        freezes = try c.decodeIfPresent(Int.self, forKey: .freezes) ?? DailyStreak.freezesPerWeek
        freezeWeekKey = try c.decodeIfPresent(String.self, forKey: .freezeWeekKey)
        lastCompletedDay = try c.decodeIfPresent(String.self, forKey: .lastCompletedDay)
        processedThrough = try c.decodeIfPresent(String.self, forKey: .processedThrough)
        frozenDays = try c.decodeIfPresent([String].self, forKey: .frozenDays) ?? []
        freezesUsed = try c.decodeIfPresent(Int.self, forKey: .freezesUsed) ?? 0
    }
}

public struct StreakStatus: Sendable, Equatable {
    public var current: Int
    public var freezes: Int
    /// A tolerance break is running today: the streak is paused, not lost.
    public var isPaused: Bool
    public var completedToday: Bool
}

public enum DailyStreak {
    public static let freezesPerWeek = 2
    private static let maxSettleDays = 800

    /// Whether `dayKey` falls inside any tolerance break (start day through end day, or open-ended).
    public static func isInBreak(_ dayKey: String, breaks: [ToleranceBreak], calendar: Calendar) -> Bool {
        breaks.contains { b in
            let start = DayKey.key(b.startedAt, calendar: calendar)
            guard dayKey >= start else { return false }
            guard let end = b.endedAt else { return true }
            return dayKey <= DayKey.key(end, calendar: calendar)
        }
    }

    /// Refill freezes to 2 when `dayKey` is in a new ISO week (i.e. on Monday).
    static func syncWeek(_ s: inout StreakState, dayKey: String, calendar: Calendar) {
        guard let wk = DayKey.weekKey(forDayKey: dayKey, calendar: calendar) else { return }
        if s.freezeWeekKey != wk {
            s.freezeWeekKey = wk
            s.freezes = freezesPerWeek
        }
    }

    /// Resolve every day before `today`: a missed day is paused by a running break, else spends a freeze,
    /// else resets the streak. Returns the number of freezes spent.
    @discardableResult
    public static func settle(_ s: inout StreakState, today: String, breaks: [ToleranceBreak], calendar: Calendar) -> Int {
        var spent = 0
        if let last = s.processedThrough, s.current > 0 {
            var guardCount = 0
            var day = DayKey.adding(1, to: last, calendar: calendar)
            while let d = day, d < today, s.current > 0, guardCount < maxSettleDays {
                syncWeek(&s, dayKey: d, calendar: calendar)
                if isInBreak(d, breaks: breaks, calendar: calendar) {
                    // Paused: the missed day costs nothing.
                } else if s.freezes > 0 {
                    s.freezes -= 1
                    s.freezesUsed += 1
                    s.frozenDays.append(d)
                    if s.frozenDays.count > 14 { s.frozenDays.removeFirst(s.frozenDays.count - 14) }
                    spent += 1
                } else {
                    s.current = 0
                }
                s.processedThrough = d
                day = DayKey.adding(1, to: d, calendar: calendar)
                guardCount += 1
            }
        }
        syncWeek(&s, dayKey: today, calendar: calendar)
        return spent
    }

    /// Record a completed Daily for `day` (today). Returns false if that day was already counted.
    @discardableResult
    public static func complete(_ s: inout StreakState, day: String, breaks: [ToleranceBreak], calendar: Calendar) -> Bool {
        settle(&s, today: day, breaks: breaks, calendar: calendar)
        if s.lastCompletedDay == day { return false }
        s.current = s.current > 0 ? s.current + 1 : 1
        s.best = Swift.max(s.best, s.current)
        s.lastCompletedDay = day
        s.processedThrough = day
        return true
    }

    public static func status(_ s: StreakState, today: String, breaks: [ToleranceBreak], calendar: Calendar) -> StreakStatus {
        // Work on a copy so reading the status never mutates the stored state.
        var copy = s
        settle(&copy, today: today, breaks: breaks, calendar: calendar)
        return StreakStatus(current: copy.current, freezes: copy.freezes,
                            isPaused: copy.current > 0 && isInBreak(today, breaks: breaks, calendar: calendar),
                            completedToday: copy.lastCompletedDay == today)
    }
}
