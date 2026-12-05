import Foundation

/// Best values from earlier cycles, supplied by the app so the recap can say "new best".
public struct CycleRecapBests: Codable, Sendable, Equatable {
    public var timeAtTempS: Double?
    public var steadinessPct: Double?
    public var peakTempF: Double?

    public init(timeAtTempS: Double? = nil, steadinessPct: Double? = nil, peakTempF: Double? = nil) {
        self.timeAtTempS = timeAtTempS
        self.steadinessPct = steadinessPct
        self.peakTempF = peakTempF
    }

    /// Fold a recap in (call after showing it).
    public mutating func absorb(_ r: CycleRecap) {
        timeAtTempS = Swift.max(timeAtTempS ?? 0, r.timeAtTempS)
        if let s = r.steadinessPct { steadinessPct = Swift.max(steadinessPct ?? 0, s) }
        peakTempF = Swift.max(peakTempF ?? 0, r.peakTempF)
    }
}

/// The card shown when a cycle ends (N3 §4.1). Information only: a solo cycle never pays XP or
/// Terps, wording is neutral, and there are no daily totals.
public struct CycleRecap: Codable, Sendable, Equatable {
    /// Seconds at or above `thresholdF`.
    public var timeAtTempS: Double
    public var thresholdF: Double
    public var peakTempF: Double
    public var pulls: Int
    /// 0–100, nil when there were too few draw samples to judge.
    public var steadinessPct: Double?
    public var newBestLine: String?
    /// Heat-up, pulls from temperature dips and the chamber-health estimate (R6 C). nil in records saved before.
    public var analysis: CycleAnalysis?
    /// One actionable read of the cycle (R8). nil in records saved before R8.
    public var advice: CycleAdvice?

    /// Within this many °F of target counts as "at temperature" (matches the Faceoff ready band).
    public static let readyBandF: Double = 10
    /// Draw samples below this are not part of a pull.
    public static let drawFloor: Double = PullThresholds.floorLevel
    public static let minDrawSamples: Int = 3

    public static func make(from cycle: RecordedCycle, bests: CycleRecapBests? = nil, prior: [RecordedCycle] = []) -> CycleRecap {
        let target: Double? = cycle.targetTempF ?? cycle.profile.tempF
        let threshold: Double = (target ?? cycle.peakTempF) - readyBandF
        let points = cycle.points

        var atTemp = 0.0
        for i in 0..<points.count {
            guard let f = points[i].tempF, f >= threshold else { continue }
            let end = i + 1 < points.count ? points[i + 1].t : cycle.durationS
            atTemp += Swift.max(0, Swift.min(end, cycle.durationS) - points[i].t)
        }

        let draws: [Double] = points.compactMap { $0.draw }.filter { $0.isFinite && $0 > drawFloor }
        var steadiness: Double?
        if draws.count >= minDrawSamples {
            let mean = draws.reduce(0, +) / Double(draws.count)
            let variance = draws.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(draws.count)
            let cv = mean > 0 ? variance.squareRoot() / mean : 1
            steadiness = Swift.min(Swift.max(1 - cv, 0), 1) * 100
        }

        var line: String?
        if let b = bests {
            if let s = steadiness, let prev = b.steadinessPct, s > prev {
                line = "New best steadiness: \(Int(s.rounded()))%"
            } else if let prev = b.timeAtTempS, prev > 0, atTemp > prev {
                line = "Longest time at temperature: \(CycleRecap.clock(atTemp))"
            } else if let prev = b.peakTempF, cycle.peakTempF > prev {
                line = "Highest peak: \(Int(cycle.peakTempF.rounded())) °F"
            }
        }
        let analysis = CycleAnalyzer.analyze(cycle: cycle, prior: prior)
        let advice = CycleAdvice.make(cycle: cycle, analysis: analysis,
                                      pulls: cycle.drawCount, steadinessPct: steadiness)
        return CycleRecap(timeAtTempS: atTemp, thresholdF: threshold, peakTempF: cycle.peakTempF,
                          pulls: cycle.drawCount, steadinessPct: steadiness, newBestLine: line,
                          analysis: analysis, advice: advice)
    }

    /// "1:05" / "0:42".
    public static func clock(_ seconds: Double) -> String {
        let s = Int(Swift.max(0, seconds).rounded())
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }

    /// Display rows, label then value, in card order.
    public var rows: [(label: String, value: String)] {
        var out: [(label: String, value: String)] = [
            (label: "At temperature", value: CycleRecap.clock(timeAtTempS)),
            (label: "Peak", value: "\(Int(peakTempF.rounded())) °F"),
            (label: "Pulls", value: "\(pulls)"),
        ]
        if let s = steadinessPct { out.append((label: "Steadiness", value: "\(Int(s.rounded()))%")) }
        return out
    }
}
