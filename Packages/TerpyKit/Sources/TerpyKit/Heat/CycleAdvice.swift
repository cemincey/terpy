import Foundation

/// One actionable read of a finished cycle (R8). Built from recorded telemetry only: it never
/// reads or writes the device, and it never changes a profile by itself.
///
/// The app turns `kind` and the measured values into a sentence in the owner's units; the two
/// decisions that matter (what happened, what to try next) are made here so they can be tested.
public struct CycleAdvice: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        /// No pull was detected in the cycle.
        case noDraw
        /// The first pull started before the chamber reached Ready.
        case earlyPull
        /// Peak ran materially above the cycle's target.
        case hotPeak
        /// The owner stopped well short of the profile's stored time.
        case shortCycle
        /// Pulls were detected but unsteady.
        case spikyDraw
        /// Chamber-health estimate is C or D.
        case chamberCare
        /// Nothing stood out; repeat the same settings.
        case steady
    }

    /// A one-tap edit the owner can review. Never applied automatically, never mid-cycle.
    public enum Suggestion: Codable, Sendable, Equatable {
        case raiseTempF(Double)
        case lowerTempF(Double)
        case addTimeS(Double)
        case shortenTimeS(Double)

        public var isTemperature: Bool {
            switch self {
            case .raiseTempF, .lowerTempF: true
            case .addTimeS, .shortenTimeS: false
            }
        }

        /// Signed change in the field's own units (°F or seconds).
        public var signedDelta: Double {
            switch self {
            case .raiseTempF(let d), .addTimeS(let d): Swift.abs(d)
            case .lowerTempF(let d), .shortenTimeS(let d): -Swift.abs(d)
            }
        }
    }

    public var kind: Kind
    /// Seconds the first detected pull preceded Ready. Positive = early.
    public var secondsEarly: Double?
    /// Peak above the cycle's target, °F. Only set when it exceeded `hotToleranceF`.
    public var degreesHot: Double?
    /// Seconds short of the profile's stored time (only when the owner stopped the cycle).
    public var secondsShort: Double?
    /// Chamber-health grade letter, when the analysis could produce one.
    public var healthGrade: String?
    public var steadinessPct: Double?
    public var suggestion: Suggestion?
    /// The cycle began with no Terpy Start: the device button.
    public var fromDeviceButton: Bool

    /// A pull this close to Ready is normal; only earlier starts get a note.
    public static let earlyWindowS: Double = 2
    /// Peak this far above target is worth a temperature suggestion.
    public static let hotToleranceF: Double = 20
    /// Only a stop this far short of the stored time gets a shortening suggestion.
    public static let shortToleranceS: Double = 8
    /// Below this steadiness, the advice is about draw control.
    public static let spikySteadinessPct: Double = 55
    public static let tempStepF: Double = 10
    public static let timeStepS: Double = 5

    public init(kind: Kind, secondsEarly: Double? = nil, degreesHot: Double? = nil,
                secondsShort: Double? = nil, healthGrade: String? = nil,
                steadinessPct: Double? = nil, suggestion: Suggestion? = nil,
                fromDeviceButton: Bool = false) {
        self.kind = kind
        self.secondsEarly = secondsEarly
        self.degreesHot = degreesHot
        self.secondsShort = secondsShort
        self.healthGrade = healthGrade
        self.steadinessPct = steadinessPct
        self.suggestion = suggestion
        self.fromDeviceButton = fromDeviceButton
    }

    public static func make(cycle: RecordedCycle, analysis: CycleAnalysis,
                            pulls: Int, steadinessPct: Double?) -> CycleAdvice {
        let target = cycle.targetTempF ?? cycle.profile.tempF ?? cycle.peakTempF
        let firstPull = firstPullTime(in: cycle.points)
        let early: Double? = {
            guard let firstPull, let ready = analysis.heatUpS,
                  firstPull < ready - earlyWindowS else { return nil }
            return ready - firstPull
        }()
        let hot = cycle.peakTempF - target
        let short: Double? = {
            guard cycle.endReason == .stoppedFromTerpy,
                  let stored = cycle.profile.timeS, stored > 0 else { return nil }
            let gap = stored - cycle.durationS
            return gap >= shortToleranceS ? gap : nil
        }()

        // Temperature first: running hot is the bigger problem, and shortening a cycle that is
        // already too hot would not fix the taste.
        var suggestion: CycleAdvice.Suggestion?
        if hot > hotToleranceF {
            suggestion = .lowerTempF(tempStepF)
        } else if let short {
            let step = Swift.max(timeStepS, (short / 5).rounded() * 5)
            suggestion = .shortenTimeS(step)
        }

        let kind: Kind
        if pulls == 0 {
            kind = .noDraw
        } else if early != nil {
            kind = .earlyPull
        } else if hot > hotToleranceF {
            kind = .hotPeak
        } else if short != nil {
            kind = .shortCycle
        } else if let s = steadinessPct, s < spikySteadinessPct {
            kind = .spikyDraw
        } else if let g = analysis.health.grade, g == .c || g == .d {
            kind = .chamberCare
        } else {
            kind = .steady
        }

        return CycleAdvice(kind: kind,
                           secondsEarly: early,
                           degreesHot: hot > hotToleranceF ? hot : nil,
                           secondsShort: short,
                           healthGrade: analysis.health.grade?.rawValue,
                           steadinessPct: steadinessPct,
                           suggestion: suggestion,
                           fromDeviceButton: cycle.source == .deviceButton)
    }

    /// First point whose normalized draw is above the recording floor.
    public static func firstPullTime(in points: [CyclePoint]) -> Double? {
        points.first { p in
            guard let d = p.draw, d.isFinite else { return false }
            return d > CycleRecap.drawFloor
        }?.t
    }
}

/// A profile change the owner's own history supports (R8). The app shows it; the owner applies it
/// through the normal reviewed profile flow.
public struct ProfileSuggestion: Codable, Sendable, Equatable {
    public enum Field: String, Codable, Sendable {
        case tempF
        case timeS
    }

    public var field: Field
    public var currentValue: Double
    public var proposedValue: Double
    public var sampleCount: Int

    public init(field: Field, currentValue: Double, proposedValue: Double, sampleCount: Int) {
        self.field = field
        self.currentValue = currentValue
        self.proposedValue = proposedValue
        self.sampleCount = sampleCount
    }
}

/// Turns a profile and the cycles it actually produced into at most one suggestion. Pure.
public enum ProfileAdvisor {
    public static let minSamples = 3
    public static let window = 10
    /// A stop must be this far short before shortening is suggested.
    public static let minStopGapS: Double = 8
    /// Peaks within this of the target are not a temperature problem.
    public static let tempToleranceF: Double = 25
    public static let tempStepF: Double = 10

    public static func suggest(profile: RecordedCycle.ProfileSnapshot,
                               cycles: [RecordedCycle],
                               minSamples: Int = minSamples) -> ProfileSuggestion? {
        let target = profile.tempF
        let eligible = Array(cycles.filter { c in
            guard c.endReason == .completed || c.endReason == .stoppedFromTerpy else { return false }
            if let target, let cTarget = c.targetTempF ?? c.profile.tempF {
                return Swift.abs(cTarget - target) <= tempToleranceF
            }
            return true
        }.suffix(window))
        guard eligible.count >= minSamples else { return nil }

        // 1. The owner keeps stopping early: shorten the stored time.
        if let stored = profile.timeS, stored > 0 {
            let stopped = eligible.filter { $0.endReason == .stoppedFromTerpy }
            if stopped.count >= minSamples {
                let avg = stopped.map(\.durationS).reduce(0, +) / Double(stopped.count)
                let gap = stored - avg
                if gap >= minStopGapS {
                    let proposed = Swift.max(15, (avg / 5).rounded() * 5)
                    if proposed <= stored - 5 {
                        return ProfileSuggestion(field: .timeS, currentValue: stored,
                                                 proposedValue: proposed, sampleCount: stopped.count)
                    }
                }
            }
        }

        // 2. Peaks consistently run hot: drop the target.
        if let target {
            let avgPeak = eligible.map(\.peakTempF).reduce(0, +) / Double(eligible.count)
            if avgPeak > target + tempToleranceF {
                return ProfileSuggestion(field: .tempF, currentValue: target,
                                         proposedValue: target - tempStepF, sampleCount: eligible.count)
            }
        }
        return nil
    }
}

/// Dabs the current charge should cover, from the owner's own battery-per-cycle history.
public enum BatteryEstimate {    public static let minSamples = 3
    /// Ignore readings outside this range: they are a bad sample or a charge mid-cycle.
    public static let usableDropRange: ClosedRange<Double> = 0.5...30

    public static func dabsLeft(batteryPct: Double, cycles: [RecordedCycle],
                                minSamples: Int = minSamples) -> Int? {
        guard batteryPct.isFinite, batteryPct > 0 else { return nil }
        let drops: [Double] = cycles.compactMap { c in
            guard let a = c.batteryStartPct, let b = c.batteryEndPct,
                  a.isFinite, b.isFinite, a > b else { return nil }
            let d = a - b
            return usableDropRange.contains(d) ? d : nil
        }
        guard drops.count >= minSamples else { return nil }
        let sorted = drops.sorted()
        let mid = sorted.count / 2
        let median = sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
        guard median > 0 else { return nil }
        return Swift.max(0, Swift.min(99, Int((batteryPct / median).rounded(.down))))
    }
}

/// How long this device usually takes to reach Ready at a target, from the owner's own cycles.
/// Used only for a calm "ready in ~Ns" line; it never affects heat control.
public enum HeatUpEstimate {
    public static let targetToleranceF: Double = 25
    public static let minSamples = 2
    public static let window = 10

    public static func typicalReadySeconds(targetF: Double, cycles: [RecordedCycle]) -> Double? {
        let baseline = CycleAnalyzer.baseline(from: cycles)
        let similar = baseline.filter { Swift.abs($0.targetF - targetF) <= targetToleranceF }.suffix(window)
        guard similar.count >= minSamples else { return nil }
        let sorted = similar.map(\.heatUpS).sorted()
        let mid = sorted.count / 2
        let median = sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2
        return median > 0 ? median : nil
    }
}

