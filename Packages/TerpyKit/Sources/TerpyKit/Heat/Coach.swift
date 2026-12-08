import Foundation

/// R15 M3 "Adaptive coach": looks across the owner's own finished cycles and names the one lever
/// that cost the most. Reads recorded telemetry only — no device traffic, no heat, no profile edits.
public struct CoachReport: Sendable, Equatable {
    public struct Lever: Sendable, Equatable, Identifiable {
        public var kind: CycleAdvice.Kind
        public var count: Int
        public var id: String { kind.rawValue }
    }

    /// Cycles considered (counted, not care, long enough to judge).
    public var cycles: Int
    /// Most frequent first; only levers that actually appeared.
    public var levers: [Lever]
    /// One sentence naming the biggest lever. Nil when nothing stood out.
    public var headline: String?
    /// One plain next step for that lever. Nil with `headline`.
    public var nextStep: String?

    /// How many of the newest cycles the coach reads.
    public static let window = 30

    public static func make(from records: [SessionHistoryRecord], limit: Int = window) -> CoachReport {
        let rows = records
            .filter { $0.counted && !$0.isCare && $0.durationS >= 20 }
            .sorted { $0.startedAt > $1.startedAt }
            .prefix(Swift.max(0, limit))
        var counts: [CycleAdvice.Kind: Int] = [:]
        for r in rows {
            for kind in levers(in: r) { counts[kind, default: 0] += 1 }
        }
        let ordered = counts
            .map { Lever(kind: $0.key, count: $0.value) }
            .sorted {
                if $0.count != $1.count { return $0.count > $1.count }
                return $0.kind.rawValue < $1.kind.rawValue
            }
        let total = rows.count
        guard let top = ordered.first, top.count > 0, total > 0 else {
            return CoachReport(cycles: total, levers: [], headline: nil, nextStep: nil)
        }
        return CoachReport(cycles: total, levers: ordered,
                           headline: headline(top, cycles: total),
                           nextStep: nextStep(top.kind))
    }

    /// Which levers a single recorded cycle shows. Mirrors the per-cycle R8 advice without needing
    /// the cycle object (records keep the numbers, not the advice).
    static func levers(in r: SessionHistoryRecord) -> Set<CycleAdvice.Kind> {
        var out: Set<CycleAdvice.Kind> = []
        let points = r.telemetry
        if r.drawCount == 0 { out.insert(.noDraw) }
        if r.peakTempF - r.targetTempF >= CycleAdvice.hotToleranceF { out.insert(.hotPeak) }

        let readyAt = points.first { $0.tempF.isFinite && $0.tempF > 0 && $0.tempF >= r.targetTempF - CycleRecap.readyBandF }?.t
        let draws = points.compactMap { p -> (t: Double, draw: Double)? in
            guard let d = p.draw, d.isFinite, d > CycleRecap.drawFloor else { return nil }
            return (p.t, d)
        }
        if let readyAt, let first = draws.first, first.t < readyAt - CycleAdvice.earlyWindowS {
            out.insert(.earlyPull)
        }
        if draws.count >= CycleRecap.minDrawSamples, let steadiness = steadiness(draws.map(\.draw)),
           steadiness < CycleAdvice.spikySteadinessPct {
            out.insert(.spikyDraw)
        }
        return out
    }

    static func steadiness(_ draws: [Double]) -> Double? {
        guard draws.count >= CycleRecap.minDrawSamples else { return nil }
        let mean = draws.reduce(0, +) / Double(draws.count)
        guard mean > 0 else { return nil }
        let variance = draws.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(draws.count)
        let cv = variance.squareRoot() / mean
        return Swift.min(Swift.max(1 - cv, 0), 1) * 100
    }

    static func headline(_ lever: Lever, cycles: Int) -> String {
        let n = lever.count
        switch lever.kind {
        case .earlyPull:
            return "Early pulls cost you the most: \(n) of your last \(cycles) cycles started before Ready."
        case .hotPeak:
            return "Peaks overshoot: \(n) of your last \(cycles) cycles ran \(Int(CycleAdvice.hotToleranceF)) °F or more above target."
        case .noDraw:
            return "No pull registered on \(n) of your last \(cycles) cycles — that reading is the lever."
        case .spikyDraw:
            return "Unsteady pulls show up in \(n) of your last \(cycles) cycles."
        case .shortCycle:
            return "You stopped well short of the timer in \(n) of your last \(cycles) cycles."
        case .chamberCare:
            return "Chamber health reads low on \(n) of your last \(cycles) cycles."
        case .steady:
            return "Nothing stood out across your last \(cycles) cycles."
        }
    }

    static func nextStep(_ kind: CycleAdvice.Kind) -> String {
        switch kind {
        case .earlyPull:
            return "Wait for Ready before the first pull. The dial says it, and the burst says it."
        case .hotPeak:
            return "Try 10 °F lower on this profile and grade the next cycle in Chamber check."
        case .noDraw:
            return "Open Sensor check and take one gentle pull with the pearl in, so the reading can be trusted."
        case .spikyDraw:
            return "Take one slow, even pull instead of several short ones; steadiness is what the score rewards."
        case .shortCycle:
            return "Either shorten the profile's time to match how you actually dab, or let it run to the end."
        case .chamberCare:
            return "Run a Warm Q-tip care cycle, then check the pearl and the air path."
        case .steady:
            return "Repeat the same settings."
        }
    }
}

/// R15 M3 "Session history v2": the extra reads on top of the existing summary — a peak-temperature
/// histogram, this week's heat time, and personal bests. Counted, non-care cycles only.
public struct HistoryDigest: Sendable, Equatable {
    public struct TempBucket: Sendable, Equatable, Identifiable {
        public var lowerF: Double
        public var count: Int
        public var upperF: Double { lowerF + HistoryDigest.bucketWidthF }
        public var id: Double { lowerF }
        public var label: String { "\(Int(lowerF))–\(Int(upperF))" }
    }

    public static let bucketWidthF: Double = 25
    public static let bucketLowF: Double = 400
    public static let bucketCount = 10

    public var buckets: [TempBucket]
    public var weeklyHeatS: Double
    public var bestPeakF: Double?
    public var bestRipScore: Double?
    public var longestCycleS: Double?
    public var mostPulls: Int?

    public static func make(from records: [SessionHistoryRecord], now: Date = Date(),
                            calendar: Calendar = .current) -> HistoryDigest {
        let counted = records.filter { $0.counted && !$0.isCare }
        var buckets = (0..<bucketCount).map {
            TempBucket(lowerF: bucketLowF + Double($0) * bucketWidthF, count: 0)
        }
        for r in counted where r.peakTempF.isFinite {
            let index = Int(((r.peakTempF - bucketLowF) / bucketWidthF).rounded(.down))
            guard index >= 0, index < bucketCount else { continue }
            buckets[index].count += 1
        }
        let weekStart = now.addingTimeInterval(-7 * 86_400)
        let weekly = counted
            .filter { $0.startedAt >= weekStart && $0.startedAt <= now }
            .map { $0.heatTimeS ?? $0.durationS }
            .reduce(0, +)
        return HistoryDigest(
            buckets: buckets,
            weeklyHeatS: weekly,
            bestPeakF: counted.map(\.peakTempF).max(),
            bestRipScore: counted.compactMap(\.ripScore).max(),
            longestCycleS: counted.map(\.durationS).max(),
            mostPulls: counted.map(\.drawCount).max())
    }

    public var hasBuckets: Bool { buckets.contains { $0.count > 0 } }
}

/// R15 M5 "Race the ghost": the owner's best recorded cycle, replayed as the opponent. It compares
/// the live temperature at the same elapsed second with the ghost's. Read-only; nothing is written.
public struct GhostRace: Sendable, Equatable {
    public struct Point: Sendable, Equatable, Identifiable {
        public var t: Double
        public var tempF: Double
        public var id: Double { t }
        public init(t: Double, tempF: Double) { self.t = t; self.tempF = tempF }
    }

    public enum Standing: Sendable, Equatable {
        case ahead(Double)
        case behind(Double)
        case level

        /// Positive means ahead by that many °F.
        public var deltaF: Double {
            switch self {
            case .ahead(let d): d
            case .behind(let d): -d
            case .level: 0
            }
        }
    }

    public var profileName: String
    public var targetF: Double
    public var durationS: Double
    public var points: [Point]
    /// Seconds the ghost held temperature, used to pick the best.
    public var timeAtTempS: Double

    /// Within this many °F of the ghost counts as level.
    public static let levelBandF: Double = 5

    public init?(record: SessionHistoryRecord) {
        let clean = record.telemetry
            .filter { $0.t.isFinite && $0.tempF.isFinite && $0.tempF > 0 }
            .map { Point(t: $0.t, tempF: $0.tempF) }
            .sorted { $0.t < $1.t }
        guard clean.count >= 2, record.durationS > 0 else { return nil }
        profileName = record.profileName
        targetF = record.targetTempF
        durationS = record.durationS
        points = clean
        timeAtTempS = GhostRace.timeAtTemp(clean, targetF: record.targetTempF, durationS: record.durationS)
    }

    /// The counted, non-care cycle that held temperature the longest. Ties go to the later cycle.
    public static func best(in records: [SessionHistoryRecord]) -> GhostRace? {
        records
            .filter { $0.counted && !$0.isCare && $0.telemetry.count >= 2 }
            .compactMap { GhostRace(record: $0) }
            .max { ($0.timeAtTempS, $0.durationS) < ($1.timeAtTempS, $1.durationS) }
    }

    /// The ghost's temperature at `t`, linearly between recorded samples. Nil outside its cycle.
    public func ghostTemp(at t: Double, tolerance: Double = 2) -> Double? {
        guard t >= points[0].t - tolerance, t <= points[points.count - 1].t + tolerance else { return nil }
        if let exact = points.last(where: { $0.t <= t }) {
            guard let next = points.first(where: { $0.t > t }) else { return exact.tempF }
            let span = next.t - exact.t
            guard span > 0 else { return next.tempF }
            let u = Swift.min(Swift.max((t - exact.t) / span, 0), 1)
            return exact.tempF + (next.tempF - exact.tempF) * u
        }
        return points[0].tempF
    }

    /// Where the live cycle stands against the ghost at the same second.
    public func standing(liveTempF: Double?, elapsedS: Double) -> Standing {
        guard let live = liveTempF, live.isFinite, live > 0,
              let ghost = ghostTemp(at: elapsedS) else { return .level }
        let delta = live - ghost
        if delta > Self.levelBandF { return .ahead(delta) }
        if delta < -Self.levelBandF { return .behind(-delta) }
        return .level
    }

    /// Chart samples, one per `step` seconds, so a 6-minute cycle is ~60 points.
    public func sampled(every step: Double = 6) -> [Point] {
        guard step > 0 else { return points }
        var out: [Point] = []
        var t = points[0].t
        while t <= points[points.count - 1].t {
            if let v = ghostTemp(at: t) { out.append(Point(t: t, tempF: v)) }
            t += step
        }
        if let last = points.last, out.last?.t != last.t { out.append(last) }
        return out
    }

    static func timeAtTemp(_ points: [Point], targetF: Double, durationS: Double) -> Double {
        let threshold = targetF - CycleRecap.readyBandF
        var total = 0.0
        for i in 0..<points.count where points[i].tempF >= threshold {
            let end = i + 1 < points.count ? points[i + 1].t : durationS
            total += Swift.max(0, Swift.min(end, durationS) - points[i].t)
        }
        return total
    }
}
