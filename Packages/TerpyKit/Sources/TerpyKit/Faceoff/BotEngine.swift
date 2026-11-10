import Foundation

/// Bot difficulty scales the component means (§7.8.4).
public enum BotDifficulty: String, Codable, Sendable, CaseIterable {
    case chill, real, legendary

    public var meanScale: Double {
        switch self {
        case .chill: return 0.82
        case .real: return 1.0
        case .legendary: return 1.12
        }
    }
}

/// Tunables for the bot engine. [UNCONFIRMED] tune against real player scores.
public struct BotTuning: Codable, Sendable, Equatable {
    /// mean = baseMean + statMean·(stat/100)^statExponent, before difficulty and modifiers.
    public var baseMean: Double = 0.10
    public var statMean: Double = 0.90
    public var statExponent: Double = 1.5
    public var maxMean: Double = 0.98
    /// sd = baseSD + sdFromInconsistency·(1 − consistency/100).
    public var baseSD: Double = 0.03
    public var sdFromInconsistency: Double = 0.17
    /// Per-round form loss after round 1, scaled by (1 − stamina/100).
    public var fatiguePerRound: Double = 0.06
    /// Won the last round → +momentum; lost it → −momentum.
    public var momentum: Double = 0.02
    /// Final-round lift at Clutch 100.
    public var clutchLift: Double = 0.08
    /// Chance of a random fumble at consistency 0 (scaled by 1 − consistency/100).
    public var fumbleChance: Double = 0.12
    public var fumbleLoss: Double = 0.15
    /// Chance of an over-hard pull (control penalty) at consistency 0.
    public var hardPullChance: Double = 0.12
    /// "Keep it close": blend share toward the player's level, and the max shift.
    public var keepCloseBlend: Double = 0.5
    public var keepCloseMaxShift: Double = 0.15
    public init() {}
}

/// What the bot knows about the match when it plays a round.
public struct BotRoundContext: Sendable, Equatable {
    public var roundNumber: Int
    public var maxRounds: Int
    public var botWins: Int
    public var playerWins: Int
    /// `nil` before round 2 or after a drawn round.
    public var lastRoundBotWon: Bool?
    /// Player's mean round score so far (0–100), for "keep it close".
    public var playerAverageScore: Double?
    /// Local hour 0–23 (After Hours). `nil` = unknown, no bonus.
    public var localHour: Int?
    /// Best smoothness fraction the bot has posted earlier in this match (Cloud Wall).
    public var bestSmoothnessSoFar: Double?
    /// "Your Rules": apply heat-difficulty normalization using the bot's preferred heat.
    public var normalizeHeat: Bool

    public init(roundNumber: Int, maxRounds: Int = 3, botWins: Int = 0, playerWins: Int = 0,
                lastRoundBotWon: Bool? = nil, playerAverageScore: Double? = nil,
                localHour: Int? = nil, bestSmoothnessSoFar: Double? = nil, normalizeHeat: Bool = false) {
        self.roundNumber = roundNumber
        self.maxRounds = maxRounds
        self.botWins = botWins
        self.playerWins = playerWins
        self.lastRoundBotWon = lastRoundBotWon
        self.playerAverageScore = playerAverageScore
        self.localHour = localHour
        self.bestSmoothnessSoFar = bestSmoothnessSoFar
        self.normalizeHeat = normalizeHeat
    }

    public var isFinalRound: Bool { maxRounds > 1 && roundNumber >= maxRounds }
    /// Final round with the match level (e.g. 1–1 going into round 3).
    public var isDecidingRound: Bool { isFinalRound && botWins == playerWins }
}

public enum BotEventTag: String, Codable, Sendable {
    case fumble, laughFit, hardPull, fatigue, clutch, momentumUp, momentumDown
    case perfectPresentation, afterHours, cruiseControl, qualityControl, oldSchool
    case firstRoundKnockout, cloudWall, roadDog, neverCoughs, tagOut, lungsOfSteel, keepItClose
}

/// One scripted pull in the bot's on-screen performance (seconds from window open).
public struct ScriptedPull: Codable, Sendable, Equatable {
    public var start: Double
    public var duration: Double
    public var level: Double
    public var wobble: Double
}

/// The bot's animated "live" performance (ghost curve + rip meter), generated from the
/// sampled result so the animation matches the score (§7.8.4). Pure functions of time.
public struct BotPerformanceScript: Codable, Sendable, Equatable {
    public var windowSeconds: Double
    public var targetTempF: Double
    public var pulls: [ScriptedPull]

    /// Draw meter level 0–1 at `t` seconds after the window opened.
    public func drawLevel(at t: Double) -> Double {
        for p in pulls where t >= p.start && t <= p.start + p.duration {
            let ramp = 0.4
            let x = t - p.start
            let envelope = Swift.min(1, x / ramp, (p.duration - x) / ramp)
            let wobble = p.wobble * Foundation.sin(2 * Double.pi * 1.3 * x)
            return FaceoffStats.clamp01((p.level + wobble) * Swift.max(envelope, 0))
        }
        return 0
    }

    /// Ghost temperature curve at `t`: dips during pulls, recovers over 3 s after.
    public func tempF(at t: Double) -> Double {
        var dip = 0.0
        for p in pulls where t >= p.start {
            let into = t - p.start
            if into <= p.duration {
                dip = Swift.max(dip, 10 * p.level * Swift.min(1, into / 1.5))
            } else {
                let peak = 10 * p.level * Swift.min(1, p.duration / 1.5)
                dip = Swift.max(dip, peak * Swift.max(0, 1 - (into - p.duration) / 3))
            }
        }
        return targetTempF - dip
    }
}

public struct BotRoundResult: Codable, Sendable, Equatable {
    public var personaID: String
    public var round: Int
    public var presetID: String
    public var breakdown: RipBreakdown
    public var events: [BotEventTag]
    public var script: BotPerformanceScript
}

/// Samples a bot's round from its stats, difficulty, match state and signature mechanic.
/// Deterministic for a given RNG state. Bots never touch the device (no heat, no commands).
public struct BotEngine: Sendable {
    public var config: ScoringConfig
    public var tuning: BotTuning

    public init(config: ScoringConfig = .default, tuning: BotTuning = BotTuning()) {
        self.config = config
        self.tuning = tuning
    }

    public func sampleRound(persona: BotPersona, difficulty: BotDifficulty, context: BotRoundContext,
                            keepItClose: Bool = false, rng: inout FaceoffRandom) -> BotRoundResult {
        let sig = persona.signature
        var (fractions, hardPulls, events) = sampleOnce(persona, difficulty, context, keepItClose, &rng)

        let tagRound = Int(sig.param("round", default: 3))
        if sig.kind == .tagOut, context.roundNumber == tagRound {
            let second = sampleOnce(persona, difficulty, context, keepItClose, &rng)
            let a = RipBreakdown.make(fractions: fractions, hardPulls: hardPulls, config: config).total
            let b = RipBreakdown.make(fractions: second.0, hardPulls: second.1, config: config).total
            if b > a { (fractions, hardPulls, events) = second }
            events.append(.tagOut)
        }

        let factor = context.normalizeHeat
            ? config.heatDifficulty.factor(targetF: persona.stats.preferredTargetF) : 1
        let breakdown = RipBreakdown.make(fractions: fractions, hardPulls: hardPulls,
                                          heatFactor: factor, config: config)
        return BotRoundResult(personaID: persona.id, round: context.roundNumber,
                              presetID: persona.preset(forRound: context.roundNumber),
                              breakdown: breakdown, events: events,
                              script: script(persona, breakdown.fractions))
    }

    // MARK: Sampling

    private func sampleOnce(_ persona: BotPersona, _ difficulty: BotDifficulty, _ ctx: BotRoundContext,
                            _ keepItClose: Bool, _ rng: inout FaceoffRandom)
        -> (ComponentFractions, Int, [BotEventTag]) {
        let s = persona.stats
        let sig = persona.signature
        let st = { (x: Int) in Double(Swift.min(Swift.max(x, 0), 100)) / 100 }
        let C = st(s.consistency), S = st(s.stamina), L = st(s.lungs), P = st(s.pace), Cl = st(s.clutch)
        var events: [BotEventTag] = []

        // Component skill from stats (all technique).
        let skills = [
            0.6 * P + 0.4 * C,   // timing: ready promptly, draw in the window
            0.6 * L + 0.4 * C,   // smoothness: long, steady draw
            C,                   // consistency
            0.7 * C + 0.3 * S,   // temperature adherence
            0.5 * S + 0.5 * P,   // efficiency: clean, no overrun
        ]

        // Round/match modifiers (multiplicative on the mean).
        var m = 1.0
        let r = ctx.roundNumber
        let noFatigue = sig.kind == .roadDog
            || (sig.kind == .oldSchool && r <= Int(sig.param("throughRound", default: 2)))
            || sig.kind == .lungsOfSteel
        if r > 1 {
            if noFatigue {
                events.append(sig.kind == .roadDog ? .roadDog : (sig.kind == .oldSchool ? .oldSchool : .lungsOfSteel))
            } else {
                m -= Double(r - 1) * tuning.fatiguePerRound * (1 - S)
                events.append(.fatigue)
            }
        }
        if sig.kind != .roadDog, let won = ctx.lastRoundBotWon {
            m += won ? tuning.momentum : -tuning.momentum
            events.append(won ? .momentumUp : .momentumDown)
        }
        if ctx.isFinalRound {
            var lift = tuning.clutchLift * Cl
            if sig.kind == .afterHours { lift *= sig.param("clutchMultiplier", default: 2) }
            m += lift
            events.append(.clutch)
        }
        if sig.kind == .afterHours, let hour = ctx.localHour, Self.isAfterHours(hour, sig) {
            m += sig.param("bonus", default: 0.10)
            events.append(.afterHours)
        }
        if sig.kind == .firstRoundKnockout {
            m += r == 1 ? sig.param("roundOneBonus", default: 0.15) : -sig.param("laterPenalty", default: 0.10)
            events.append(.firstRoundKnockout)
        }
        if sig.kind == .lungsOfSteel, ctx.isDecidingRound {
            m += sig.param("decidingBonus", default: 0.08)
            events.append(.lungsOfSteel)
        }

        var sd = tuning.baseSD + tuning.sdFromInconsistency * (1 - C)
        if sig.kind == .cruiseControl {
            sd *= sig.param("varianceMultiplier", default: 0.5).squareRoot()   // variance halved
            events.append(.cruiseControl)
        }

        var f = skills.map { skill -> Double in
            var mean = (tuning.baseMean + tuning.statMean * Foundation.pow(skill, tuning.statExponent))
                * difficulty.meanScale * m
            mean = Swift.min(mean, tuning.maxMean)
            if keepItClose, let p = ctx.playerAverageScore {
                let shift = tuning.keepCloseBlend * (FaceoffStats.clamp01(p / 100) - mean)
                mean += Swift.min(Swift.max(shift, -tuning.keepCloseMaxShift), tuning.keepCloseMaxShift)
            }
            return FaceoffStats.clamp01(rng.normal(mean: mean, sd: sd))
        }
        if keepItClose, ctx.playerAverageScore != nil { events.append(.keepItClose) }

        // Signature multipliers.
        switch sig.kind {
        case .perfectPresentation:
            let k = sig.param("multiplier", default: 1.15)
            f[0] *= k; f[3] *= k
            events.append(.perfectPresentation)
        case .qualityControl:
            f[4] *= sig.param("multiplier", default: 1.25)
            events.append(.qualityControl)
        case .neverCoughs:
            f[1] *= sig.param("smoothnessMultiplier", default: 1.1)
            events.append(.neverCoughs)
        default:
            break
        }

        // Random negative events (Never Coughs and Lungs of Steel are immune).
        let immune = sig.kind == .neverCoughs || sig.kind == .lungsOfSteel
        var hardPulls = 0
        if !immune {
            if rng.chance(tuning.fumbleChance * (1 - C)) {
                f[rng.index(5)] *= 1 - tuning.fumbleLoss
                events.append(.fumble)
            }
            if rng.chance(tuning.hardPullChance * (1 - C)) {
                hardPulls = 1
                events.append(.hardPull)
            }
        }
        if sig.kind == .laughFit, rng.chance(sig.param("chance", default: 0.2)) {
            f[rng.index(5)] *= 1 - sig.param("loss", default: 0.25)
            events.append(.laughFit)
        }

        // Floors apply last: they are "never drops below" guarantees.
        if sig.kind == .cloudWall, let best = ctx.bestSmoothnessSoFar {
            let floor = sig.param("floor", default: 0.7) * best
            if f[1] < floor { f[1] = floor; events.append(.cloudWall) }
        }
        if sig.kind == .lungsOfSteel {
            f[1] = Swift.max(f[1], sig.param("smoothnessFloor", default: 0.9))
        }

        let fr = ComponentFractions(timing: f[0], smoothness: f[1], consistency: f[2],
                                    temperatureAdherence: f[3], efficiency: f[4]).clamped
        return (fr, hardPulls, events)
    }

    static func isAfterHours(_ hour: Int, _ sig: SignatureMechanic) -> Bool {
        let from = Int(sig.param("fromHour", default: 22))
        let until = Int(sig.param("untilHour", default: 4))
        let h = ((hour % 24) + 24) % 24
        return from <= until ? (h >= from && h < until) : (h >= from || h < until)
    }

    // MARK: Animation script

    private func script(_ persona: BotPersona, _ f: ComponentFractions) -> BotPerformanceScript {
        let lungs = Double(persona.stats.lungs) / 100
        let count = persona.stats.lungs >= 85 ? 1 : 2
        let full = 3 + 7 * lungs
        let duration = count == 1 ? full : full * 0.6
        var start = 1 + (1 - f.timing) * 12
        var pulls: [ScriptedPull] = []
        for _ in 0..<count {
            pulls.append(ScriptedPull(start: start, duration: duration, level: 0.55,
                                      wobble: (1 - f.smoothness) * 0.25))
            start += duration + 4
        }
        let end = (pulls.last.map { $0.start + $0.duration } ?? 0) + 5
        return BotPerformanceScript(windowSeconds: Swift.max(end, 30),
                                    targetTempF: persona.stats.preferredTargetF, pulls: pulls)
    }
}
