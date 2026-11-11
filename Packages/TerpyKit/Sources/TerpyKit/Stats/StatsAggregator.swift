import Foundation

/// A calendar bucket (day, week or month) and what happened in it.
public struct StatsBucket: Sendable, Equatable {
    /// `yyyy-MM-dd` of the bucket's first local day.
    public var key: String
    public var start: Date
    public var dabs: Int
    public var heatSeconds: Double
    public var averagePeakTempF: Double?

    public init(key: String, start: Date, dabs: Int, heatSeconds: Double, averagePeakTempF: Double?) {
        self.key = key
        self.start = start
        self.dabs = dabs
        self.heatSeconds = heatSeconds
        self.averagePeakTempF = averagePeakTempF
    }
}

public enum StatsGranularity: String, Sendable, CaseIterable { case day, week, month }

/// Profile usage row.
public struct ProfileUsage: Sendable, Equatable {
    /// `profileID` if known, else the name (so renamed-then-deleted profiles still group).
    public var key: String
    public var name: String
    public var dabs: Int
    /// 0…1 of counted dabs.
    public var share: Double
}

/// One calendar heat-map cell.
public struct HeatMapCell: Sendable, Equatable {
    public var dayKey: String
    public var date: Date
    public var dabs: Int
    /// 0 = none, 1…4 = intensity relative to the busiest day in range.
    public var level: Int
}

/// Summary over a date range. Only counted sessions (§7.3 gate, not care) contribute.
public struct StatsSummary: Sendable, Equatable {
    public var countedSessions: Int
    public var notCountedSessions: Int
    public var careSessions: Int
    public var totalHeatSeconds: Double
    public var averageTargetTempF: Double?
    public var averagePeakTempF: Double?
    public var averageRipScore: Double?
    public var activeDays: Int
}

/// Pure stats over session history (§7.9). Pass the calendar the UI uses (local time zone).
public struct StatsAggregator: Sendable {
    public var calendar: Calendar
    public let all: [SessionHistoryRecord]
    /// Counted sessions only, oldest first.
    public let counted: [SessionHistoryRecord]

    public init(sessions: [SessionHistoryRecord], calendar: Calendar) {
        self.calendar = calendar
        self.all = sessions.sorted { ($0.startedAt, $0.id) < ($1.startedAt, $1.id) }
        self.counted = all.filter { $0.counted && !$0.isCare }
    }

    func inRange(_ xs: [SessionHistoryRecord], _ range: Range<Date>?) -> [SessionHistoryRecord] {
        guard let r = range else { return xs }
        return xs.filter { r.contains($0.startedAt) }
    }

    public func summary(in range: Range<Date>? = nil) -> StatsSummary {
        let everything = inRange(all, range)
        let c = inRange(counted, range)
        let scores = c.compactMap(\.ripScore)
        let days = Set(c.map { CareCalendar.dayKey($0.startedAt, calendar: calendar) })
        return StatsSummary(countedSessions: c.count,
                            notCountedSessions: everything.filter { !$0.counted && !$0.isCare }.count,
                            careSessions: everything.filter(\.isCare).count,
                            totalHeatSeconds: c.reduce(0) { $0 + $1.effectiveHeatTimeS },
                            averageTargetTempF: Self.mean(c.map(\.targetTempF)),
                            averagePeakTempF: Self.mean(c.map(\.peakTempF)),
                            averageRipScore: Self.mean(scores),
                            activeDays: days.count)
    }

    /// Start of the bucket containing `date`.
    public func bucketStart(_ date: Date, _ g: StatsGranularity) -> Date {
        switch g {
        case .day:
            return calendar.startOfDay(for: date)
        case .week:
            return calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        case .month:
            return calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        }
    }

    func nextBucket(_ start: Date, _ g: StatsGranularity) -> Date {
        let comp: Calendar.Component = g == .day ? .day : (g == .week ? .weekOfYear : .month)
        return calendar.date(byAdding: comp, value: 1, to: start) ?? start.addingTimeInterval(86_400)
    }

    /// Buckets from the one containing `from` through the one containing `to`, including empty ones.
    public func buckets(_ g: StatsGranularity, from: Date, to: Date) -> [StatsBucket] {
        guard from <= to else { return [] }
        var grouped: [Date: [SessionHistoryRecord]] = [:]
        for s in counted where s.startedAt >= bucketStart(from, g) && s.startedAt <= to {
            grouped[bucketStart(s.startedAt, g), default: []].append(s)
        }
        var out: [StatsBucket] = []
        var cur = bucketStart(from, g)
        let last = bucketStart(to, g)
        var guardCount = 0
        while cur <= last && guardCount < 5_000 {
            let xs = grouped[cur] ?? []
            out.append(StatsBucket(key: CareCalendar.dayKey(cur, calendar: calendar), start: cur, dabs: xs.count,
                                   heatSeconds: xs.reduce(0) { $0 + $1.effectiveHeatTimeS },
                                   averagePeakTempF: Self.mean(xs.map(\.peakTempF))))
            cur = nextBucket(cur, g)
            guardCount += 1
        }
        return out
    }

    public func profileUsage(in range: Range<Date>? = nil) -> [ProfileUsage] {
        let c = inRange(counted, range)
        guard !c.isEmpty else { return [] }
        var counts: [String: (name: String, n: Int, last: Date)] = [:]
        for s in c {
            let key = s.profileID ?? ("name:" + s.profileName)
            let name = s.profileName.isEmpty ? "Unnamed" : s.profileName
            let prev = counts[key]
            // Show the most recent name used for that profile.
            counts[key] = (prev.map { $0.last > s.startedAt ? $0.name : name } ?? name, (prev?.n ?? 0) + 1,
                           Swift.max(prev?.last ?? s.startedAt, s.startedAt))
        }
        let total = Double(c.count)
        return counts.map { ProfileUsage(key: $0.key, name: $0.value.name, dabs: $0.value.n, share: Double($0.value.n) / total) }
            .sorted { $0.dabs != $1.dabs ? $0.dabs > $1.dabs : $0.name < $1.name }
    }

    /// Highest Rip Scores, best first (ties: earlier first).
    public func bestRipScores(limit: Int = 10, in range: Range<Date>? = nil) -> [SessionHistoryRecord] {
        Array(inRange(counted, range).filter { $0.ripScore != nil }
            .sorted { ($0.ripScore ?? 0) != ($1.ripScore ?? 0) ? ($0.ripScore ?? 0) > ($1.ripScore ?? 0) : $0.startedAt < $1.startedAt }
            .prefix(Swift.max(0, limit)))
    }

    /// Calendar heat map: one cell per local day from `from` to `to` (inclusive).
    /// Level = ceil(4 × dabs / busiest day), so the busiest day is 4 and any activity is ≥ 1.
    public func heatMap(from: Date, to: Date) -> [HeatMapCell] {
        let days = buckets(.day, from: from, to: to)
        let maxDabs = days.map(\.dabs).max() ?? 0
        return days.map { b in
            let level: Int
            if b.dabs == 0 || maxDabs == 0 { level = 0 } else {
                level = Swift.min(4, Swift.max(1, Int((4.0 * Double(b.dabs) / Double(maxDabs)).rounded(.up))))
            }
            return HeatMapCell(dayKey: b.key, date: b.start, dabs: b.dabs, level: level)
        }
    }

    /// Counted dabs per day averaged over the last `days` local days ending today (for reminder projection).
    public func recentDabsPerDay(now: Date, days: Int = 14) -> Double {
        let n = Swift.max(1, days)
        let start = CareCalendar.addingDays(-(n - 1), to: calendar.startOfDay(for: now), calendar: calendar)
        let c = counted.filter { $0.startedAt >= start && $0.startedAt <= now }.count
        return Double(c) / Double(n)
    }

    /// Faceoff record per bot, from `FaceoffProgress.records`, most-played first.
    public static func faceoffRecords(_ progress: FaceoffProgress) -> [(botID: String, record: HeadToHead)] {
        progress.records.map { (botID: $0.key, record: $0.value) }
            .sorted {
                let a = $0.record.wins + $0.record.losses + $0.record.draws
                let b = $1.record.wins + $1.record.losses + $1.record.draws
                return a != b ? a > b : $0.botID < $1.botID
            }
    }

    static func mean(_ xs: [Double]) -> Double? {
        let f = xs.filter(\.isFinite)
        return f.isEmpty ? nil : f.reduce(0, +) / Double(f.count)
    }
}
