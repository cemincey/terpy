import Foundation

/// One earlier cycle's heat-up, used as the owner's rolling baseline (R6 group C).
public struct HeatUpSample: Codable, Sendable, Equatable {
    public var targetF: Double
    /// Chamber temperature at the first recorded point (cold start vs warm restart).
    public var startTempF: Double?
    public var heatUpS: Double

    public init(targetF: Double, startTempF: Double?, heatUpS: Double) {
        self.targetF = targetF
        self.startTempF = startTempF
        self.heatUpS = heatUpS
    }
}

/// Chamber-health grade: an ESTIMATE from heat-up speed against the owner's own earlier cycles.
public struct ChamberHealth: Codable, Sendable, Equatable {
    public enum Grade: String, Codable, Sendable, CaseIterable { case a = "A", b = "B", c = "C", d = "D" }

    /// nil = no grade (not enough data, or the cycle gave nothing to judge).
    public var grade: Grade?
    public var reason: String
    /// Earlier similar cycles the grade was measured against.
    public var baselineCount: Int
    /// This heat-up divided by the baseline median (1.0 = typical); nil without a grade.
    public var ratio: Double?

    public static let estimateNote = "Estimate from your own earlier cycles; not a diagnosis of the chamber."
    public var isGraded: Bool { grade != nil }
    /// "B (estimate)" / "Not enough data".
    public var shortText: String { grade.map { "\($0.rawValue) (estimate)" } ?? "Not enough data" }
}

public struct CycleAnalysis: Codable, Sendable, Equatable {
    /// Seconds from the first point until the chamber was within the ready band of target; nil if it never was.
    public var heatUpS: Double?
    /// Seconds at or above (target minus ready band) after first reaching it.
    public var timeAtTempS: Double
    /// Pulls inferred from temperature dips (independent of the draw sensor).
    public var pullCount: Int
    public var pullDips: [TempDipDetector.Dip]
    public var startTempF: Double?
    public var targetF: Double?
    public var health: ChamberHealth

    /// Plain summary lines for the diagnostics export.
    public var summaryLines: [String] {
        let heat = heatUpS.map { CycleRecap.clock($0) } ?? "never reached"
        return [
            "Heat-up to Ready: \(heat)",
            "Time at temperature: \(CycleRecap.clock(timeAtTempS))",
            "Pulls from temperature dips: \(pullCount)",
            "Chamber health: \(health.shortText) - \(health.reason) (\(ChamberHealth.estimateNote))",
        ]
    }
}

/// Pure analysis of one recorded cycle's telemetry. Reads recorded points only; sends nothing.
public enum CycleAnalyzer {
    public static let minBaselineCycles = 3
    public static let baselineWindow = 10
    public static let targetToleranceF: Double = 25
    public static let startToleranceF: Double = 40
    /// Heat-up this many times the baseline median or less: A, B, C; slower is D.
    public static let gradeCutoffs: (a: Double, b: Double, c: Double) = (1.10, 1.25, 1.50)
    static let readyBandF = CycleRecap.readyBandF

    public static func analyze(points: [CyclePoint], targetF: Double?, durationS: Double? = nil,
                               baseline: [HeatUpSample] = []) -> CycleAnalysis {
        let pts = points.filter { $0.t.isFinite }.sorted { $0.t < $1.t }
        let startF = pts.first(where: { $0.tempF != nil })?.tempF
        let origin = pts.first?.t ?? 0
        var heatUp: Double?
        var atTemp = 0.0
        if let target = targetF, target.isFinite {
            let threshold = target - readyBandF
            if let i = pts.firstIndex(where: { ($0.tempF ?? -.infinity) >= threshold }) {
                heatUp = pts[i].t - origin
                let lastT = pts.last?.t ?? 0
                let endT = durationS.map { Swift.max($0, lastT) } ?? lastT
                for j in i..<pts.count {
                    guard let f = pts[j].tempF, f >= threshold else { continue }
                    let end = j + 1 < pts.count ? pts[j + 1].t : endT
                    atTemp += Swift.max(0, end - pts[j].t)
                }
            }
        }
        var det = TempDipDetector()
        for p in pts { if let f = p.tempF { det.update(time: p.t, tempF: f) } }
        let health = grade(heatUpS: heatUp, targetF: targetF, startTempF: startF, baseline: baseline)
        return CycleAnalysis(heatUpS: heatUp, timeAtTempS: atTemp, pullCount: det.dips.count, pullDips: det.dips,
                             startTempF: startF, targetF: targetF, health: health)
    }

    public static func analyze(cycle: RecordedCycle, prior: [RecordedCycle] = []) -> CycleAnalysis {
        analyze(points: cycle.points, targetF: cycle.targetTempF ?? cycle.profile.tempF, durationS: cycle.durationS,
                baseline: baseline(from: prior, before: cycle))
    }

    /// Heat-up samples from earlier cycles of the same kind (real vs demo), oldest first.
    public static func baseline(from cycles: [RecordedCycle], before cycle: RecordedCycle? = nil) -> [HeatUpSample] {
        let eligible = cycles
            .filter { c in
                guard c.id != cycle?.id, c.endReason != .emergencyStop else { return false }
                if let cycle { return c.startedAt < cycle.startedAt && c.isDemo == cycle.isDemo }
                return true
            }
            .sorted { $0.startedAt < $1.startedAt }
        let samples: [HeatUpSample] = eligible.compactMap { c in
            guard let target = c.targetTempF ?? c.profile.tempF else { return nil }
            let a = analyze(points: c.points, targetF: target, durationS: c.durationS)
            guard let h = a.heatUpS, h > 0 else { return nil }
            return HeatUpSample(targetF: target, startTempF: a.startTempF, heatUpS: h)
        }
        return Array(samples.suffix(baselineWindow * 3))
    }

    public static func grade(heatUpS: Double?, targetF: Double?, startTempF: Double?,
                             baseline: [HeatUpSample]) -> ChamberHealth {
        guard let target = targetF, target.isFinite else {
            return ChamberHealth(grade: nil, reason: "This cycle had no target temperature to judge against.",
                                 baselineCount: 0, ratio: nil)
        }
        let similar = baseline.filter { s in
            guard abs(s.targetF - target) <= targetToleranceF, s.heatUpS > 0 else { return false }
            if let a = s.startTempF, let b = startTempF { return abs(a - b) <= startToleranceF }
            return true
        }
        let recent = Array(similar.suffix(baselineWindow))
        guard recent.count >= minBaselineCycles else {
            let need = minBaselineCycles - recent.count
            let plural = need == 1 ? "" : "s"
            return ChamberHealth(grade: nil,
                                 reason: "Needs \(need) more cycle\(plural) near \(Int(target.rounded())) °F from a similar start to compare against.",
                                 baselineCount: recent.count, ratio: nil)
        }
        guard let h = heatUpS, h > 0 else {
            return ChamberHealth(grade: nil, reason: "The chamber never reached Ready in this cycle, so there is no heat-up to grade.",
                                 baselineCount: recent.count, ratio: nil)
        }
        let sorted = recent.map(\.heatUpS).sorted()
        let mid = sorted.count / 2
        let median = sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
        let ratio = h / median
        let pct = Int((abs(ratio - 1) * 100).rounded())
        let g: ChamberHealth.Grade
        let why: String
        switch ratio {
        case ...gradeCutoffs.a:
            g = .a
            why = ratio < 0.95 ? "Heated up \(pct)% faster than your usual." : "Heated up about as fast as your usual."
        case ...gradeCutoffs.b:
            g = .b
            why = "Heated up \(pct)% slower than your usual."
        case ...gradeCutoffs.c:
            g = .c
            why = "Heated up \(pct)% slower than your usual. Check the battery level and that the chamber is clean."
        default:
            g = .d
            why = "Heated up \(pct)% slower than your usual. Check the battery level, clean the chamber, and compare the next cycle."
        }
        return ChamberHealth(grade: g, reason: why + " (vs \(recent.count) earlier cycles)", baselineCount: recent.count, ratio: ratio)
    }
}
