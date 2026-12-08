import Foundation

/// R15 M2 "Chamber check": a dated snapshot of what one cycle showed about the chamber, kept so
/// drift between checks is visible. Reads recorded telemetry only — no device traffic, no heat.
public struct ChamberCheckRecord: Codable, Sendable, Equatable, Identifiable {
    public enum Grade: String, Codable, Sendable, CaseIterable {
        case a = "A", b = "B", c = "C", d = "D"
    }

    public var id: String
    public var at: Date
    public var targetF: Double
    public var peakF: Double
    /// Seconds from the first sample until the chamber was within the ready band of target.
    public var heatUpS: Double?
    /// Resting draw level (20th percentile of sampled draws), 0…1.
    public var drawRest: Double?
    /// Peak draw level (95th percentile), 0…1.
    public var drawPeak: Double?
    public var pullCount: Int
    public var sampleCount: Int

    public init(id: String = UUID().uuidString, at: Date, targetF: Double, peakF: Double,
                heatUpS: Double? = nil, drawRest: Double? = nil, drawPeak: Double? = nil,
                pullCount: Int = 0, sampleCount: Int = 0) {
        self.id = id
        self.at = at
        self.targetF = targetF
        self.peakF = peakF
        self.heatUpS = heatUpS
        self.drawRest = drawRest
        self.drawPeak = drawPeak
        self.pullCount = Swift.max(0, pullCount)
        self.sampleCount = Swift.max(0, sampleCount)
    }

    /// How far the draw reading moves between rest and a pull. Nil when the cycle recorded no draws.
    public var drawSpan: Double? {
        guard let rest = drawRest, let peak = drawPeak, rest.isFinite, peak.isFinite else { return nil }
        return Swift.max(0, peak - rest)
    }

    public var overshootF: Double {
        guard targetF.isFinite, peakF.isFinite else { return 0 }
        return Swift.max(0, peakF - targetF)
    }

    /// A plain grade of this one cycle. An estimate from timing and overshoot, not a diagnosis.
    public var grade: Grade? {
        guard let heat = heatUpS, heat.isFinite else { return nil }
        let over = overshootF
        if heat <= 45, over <= 10 { return .a }
        if heat <= 70, over <= 20 { return .b }
        if heat <= 100, over <= 30 { return .c }
        return .d
    }

    public var hasData: Bool { sampleCount > 0 && heatUpS != nil }

    // MARK: Build

    /// Grade one recorded cycle. `heatUp` is the first sample inside the ready band of target.
    public static func make(from record: SessionHistoryRecord,
                            id: String = UUID().uuidString,
                            at: Date = Date()) -> ChamberCheckRecord {
        let points = record.telemetry
        let band = CycleRecap.readyBandF
        let heatUp = points.first { $0.tempF.isFinite && $0.tempF > 0 && $0.tempF >= record.targetTempF - band }?.t
        let draws = points.compactMap(\.draw).filter(\.isFinite)
        let peak = points.map(\.tempF).filter(\.isFinite).max() ?? record.peakTempF
        return ChamberCheckRecord(
            id: id, at: at, targetF: record.targetTempF, peakF: peak,
            heatUpS: heatUp,
            drawRest: percentile(draws, 0.20),
            drawPeak: percentile(draws, 0.95),
            pullCount: record.drawCount,
            sampleCount: points.count)
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let raw = (Double(sorted.count - 1) * Swift.min(Swift.max(p, 0), 1)).rounded()
        let index = Swift.min(Swift.max(Int(raw), 0), sorted.count - 1)
        return sorted[index]
    }

    // MARK: Drift

    public struct Drift: Sendable, Equatable {
        /// Now ÷ previous, for heat-up time and for draw span. 1.0 = unchanged.
        public var heatUpRatio: Double?
        public var drawSpanRatio: Double?
        public var notes: [String]
        public var isWorse: Bool

        public var hasAnythingToSay: Bool { !notes.isEmpty }
    }

    /// Compare this check with the one before it. Plain words, no alarm: the owner decides.
    public static func drift(now: ChamberCheckRecord, previous: ChamberCheckRecord) -> Drift {
        var notes: [String] = []
        var worse = false
        var heatRatio: Double?
        var spanRatio: Double?

        if let a = now.heatUpS, let b = previous.heatUpS, a.isFinite, b > 0 {
            let r = a / b
            heatRatio = r
            let pct = Int(((r - 1) * 100).rounded())
            if r >= 1.20 {
                notes.append("Heat-up is \(pct) % slower than the last check.")
                worse = true
            } else if r <= 0.85 {
                notes.append("Heat-up is \(abs(pct)) % faster than the last check.")
            }
        }
        if let a = now.drawSpan, let b = previous.drawSpan, b > 0.01 {
            let r = a / b
            spanRatio = r
            let pct = Int(((r - 1) * 100).rounded())
            if r <= 0.60 {
                notes.append("Pulls read \(abs(pct)) % weaker; check the pearl and the air path.")
                worse = true
            } else if r >= 1.60 {
                notes.append("Pulls read \(pct) % stronger than the last check.")
            }
        }
        return Drift(heatUpRatio: heatRatio, drawSpanRatio: spanRatio, notes: notes, isWorse: worse)
    }
}

/// R15 M4 "Compare": one profile's real sessions, reduced to a handful of numbers.
public struct ProfileStats: Sendable, Equatable {
    public var name: String
    public var sessions: Int
    public var avgPeakF: Double
    public var avgOvershootF: Double
    public var avgDraws: Double
    public var avgDurationS: Double
    public var bestRipScore: Double?

    public init(name: String, sessions: Int, avgPeakF: Double, avgOvershootF: Double,
                avgDraws: Double, avgDurationS: Double, bestRipScore: Double?) {
        self.name = name
        self.sessions = sessions
        self.avgPeakF = avgPeakF
        self.avgOvershootF = avgOvershootF
        self.avgDraws = avgDraws
        self.avgDurationS = avgDurationS
        self.bestRipScore = bestRipScore
    }
}

public enum SessionCompare {
    /// Profile names with at least one counted, non-care session, most-used first.
    public static func names(in records: [SessionHistoryRecord], limit: Int = 12) -> [String] {
        var counts: [String: Int] = [:]
        for r in records where r.counted && !r.isCare && !r.profileName.isEmpty {
            counts[r.profileName, default: 0] += 1
        }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .prefix(Swift.max(0, limit))
            .map(\.key)
    }

    public static func stats(name: String, records: [SessionHistoryRecord]) -> ProfileStats? {
        let rows = records.filter { $0.counted && !$0.isCare && $0.profileName == name }
        guard !rows.isEmpty else { return nil }
        let n = Double(rows.count)
        let peak = rows.map(\.peakTempF).reduce(0, +) / n
        let over = rows.map { Swift.max(0, $0.peakTempF - $0.targetTempF) }.reduce(0, +) / n
        let draws = rows.map { Double($0.drawCount) }.reduce(0, +) / n
        let duration = rows.map(\.durationS).reduce(0, +) / n
        let best = rows.compactMap(\.ripScore).max()
        return ProfileStats(name: name, sessions: rows.count, avgPeakF: peak, avgOvershootF: over,
                            avgDraws: draws, avgDurationS: duration, bestRipScore: best)
    }
}
