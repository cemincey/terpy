import Foundation

/// Rip Score component weights (§7.8.3). Defaults sum to 100.
public struct ScoringWeights: Codable, Sendable, Equatable {
    public var timing: Double = 25
    public var smoothness: Double = 25
    public var consistency: Double = 20
    public var temperatureAdherence: Double = 20
    public var efficiency: Double = 10

    public init(timing: Double = 25, smoothness: Double = 25, consistency: Double = 20,
                temperatureAdherence: Double = 20, efficiency: Double = 10) {
        self.timing = timing
        self.smoothness = smoothness
        self.consistency = consistency
        self.temperatureAdherence = temperatureAdherence
        self.efficiency = efficiency
    }

    public var total: Double { timing + smoothness + consistency + temperatureAdherence + efficiency }
}

/// Control penalty: a pull held above the pull-warn threshold for ≥ `minOverSeconds`
/// subtracts points (and is where the app fires its haptic warning). Drawing harder never scores.
public struct ControlPenaltyConfig: Codable, Sendable, Equatable {
    public var minOverSeconds: Double = 0.6
    public var pointsPerEvent: Double = 5
    public var maxPoints: Double = 20
    public init() {}
}

/// Heat-difficulty normalization for "Your Rules" matches, where players run different
/// profiles. Hotter set points show larger temperature swings during a pull, so holding the
/// band is harder; the factor scales the Temperature-adherence points only (capped at its
/// weight), so the effect is a few points at most and never rewards heat for its own sake.
/// factor = clamp(1 + perHundredF·(targetF − referenceF)/100, minFactor, maxFactor).
/// [UNCONFIRMED] tune on real sessions.
public struct HeatDifficultyConfig: Codable, Sendable, Equatable {
    public var referenceF: Double = 500
    public var perHundredF: Double = 0.06
    public var minFactor: Double = 0.95
    public var maxFactor: Double = 1.06
    public init() {}

    public func factor(targetF: Double) -> Double {
        guard targetF.isFinite else { return 1 }
        let raw = 1 + perHundredF * (targetF - referenceF) / 100
        return Swift.min(Swift.max(raw, minFactor), maxFactor)
    }
}

/// Everything tunable about Faceoff scoring. Shape of the app's `Resources/Scoring.json`;
/// the defaults below are the embedded fallback. Decoding requires the full shape — generate
/// the file from `ScoringConfig.default.encodedJSON()` and edit values.
public struct ScoringConfig: Codable, Sendable, Equatable {
    public var version: Int = 1
    public var weights = ScoringWeights()
    public var controlPenalty = ControlPenaltyConfig()
    /// Normalized draw level that counts as "too hard" (MinceWare: 0.85 easy, 0.75 normal, 0.6 strict).
    /// The app passes the user's setting. Fallback is "easy" because the adaptive span puts a
    /// typical strong pull near 1/1.15 ≈ 0.87 of span. [UNCONFIRMED] check on the Proxy.
    public var pullWarnThreshold: Double = 0.85
    /// ± band around the profile's target temp for Temperature adherence (°F).
    public var temperatureBandF: Double = 15
    /// Pulls shorter than this are sensor blips and ignored for scoring.
    public var minScoredPullSeconds: Double = 0.5
    /// Timing: first pull within this many seconds of the window opening gets full latency credit…
    public var timingFullCreditSeconds: Double = 8
    /// …falling linearly to `timingMinLatencyFactor` at this many seconds.
    public var timingZeroCreditSeconds: Double = 45
    public var timingMinLatencyFactor: Double = 0.5
    /// Smoothness: within-pull CV at which a pull scores 0 (edges trimmed by `smoothnessTrimFraction`).
    public var smoothnessCVForZero: Double = 0.5
    public var smoothnessTrimFraction: Double = 0.15
    /// Consistency: across-pull CV (duration and mean level) at which the component scores 0.
    public var consistencyCVForZero: Double = 0.6
    /// Steady Hand mode: each control-penalty event costs this multiple of the normal penalty.
    public var steadyHandPenaltyMultiplier: Double = 2
    /// Round ties: scores closer than this are compared on smoothness, then drawn.
    public var tieEpsilon: Double = 0.5
    public var heatDifficulty = HeatDifficultyConfig()
    public var qualityGate = SessionQualityGate()
    public var normalizer = DrawNormalizer.Config()
    public var puffCountAt: Double = 0.35
    public var puffRearmAt: Double = 0.15
    public var tempDip = TempDipDetector.Config()

    public init() {}

    public static let `default` = ScoringConfig()

    public static func load(from data: Data) throws -> ScoringConfig {
        try JSONDecoder().decode(ScoringConfig.self, from: data)
    }

    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
