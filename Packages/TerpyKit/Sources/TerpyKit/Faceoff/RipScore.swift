import Foundation

/// What the round's heat profile is trying to do. Temperature adherence rewards the
/// *profile's* intent (a flavor profile rewards staying low), never "as hot as possible".
public struct FaceoffProfileIntent: Codable, Sendable, Equatable {
    public var targetTempF: Double
    /// The scored window opens when the chamber reaches this (§7.8.2).
    public var readyTempF: Double
    /// ± band in °F; `nil` uses `ScoringConfig.temperatureBandF`.
    public var bandF: Double?

    public init(targetTempF: Double, readyTempF: Double? = nil, bandF: Double? = nil) {
        self.targetTempF = targetTempF
        self.readyTempF = readyTempF ?? (targetTempF - 10)
        self.bandF = bandF
    }
}

/// Component scores as fractions 0–1, before weighting.
public struct ComponentFractions: Codable, Sendable, Equatable {
    public var timing: Double
    public var smoothness: Double
    public var consistency: Double
    public var temperatureAdherence: Double
    public var efficiency: Double

    public init(timing: Double, smoothness: Double, consistency: Double,
                temperatureAdherence: Double, efficiency: Double) {
        self.timing = timing
        self.smoothness = smoothness
        self.consistency = consistency
        self.temperatureAdherence = temperatureAdherence
        self.efficiency = efficiency
    }

    public static let zero = ComponentFractions(timing: 0, smoothness: 0, consistency: 0,
                                                temperatureAdherence: 0, efficiency: 0)

    public var clamped: ComponentFractions {
        ComponentFractions(timing: FaceoffStats.clamp01(timing),
                           smoothness: FaceoffStats.clamp01(smoothness),
                           consistency: FaceoffStats.clamp01(consistency),
                           temperatureAdherence: FaceoffStats.clamp01(temperatureAdherence),
                           efficiency: FaceoffStats.clamp01(efficiency))
    }
}

/// A Rip Score with its component breakdown (points). `total` is always 0–100.
public struct RipBreakdown: Codable, Sendable, Equatable {
    public var timing: Double
    public var smoothness: Double
    public var consistency: Double
    public var temperatureAdherence: Double
    public var efficiency: Double
    /// Points subtracted for over-hard pulls (≥ 0).
    public var controlPenalty: Double
    public var hardPullCount: Int
    /// Heat-difficulty factor applied to temperature adherence (1 = none).
    public var heatFactor: Double
    public var total: Double
    /// Raw fractions the points came from.
    public var fractions: ComponentFractions

    /// Build a breakdown from fractions. Points are rescaled so the weighted sum maxes at 100
    /// even if custom weights don't add up to 100.
    public static func make(fractions raw: ComponentFractions, hardPulls: Int, heatFactor: Double = 1,
                            config: ScoringConfig = .default) -> RipBreakdown {
        let f = raw.clamped
        let w = config.weights
        let scale = w.total > 0 ? 100 / w.total : 0
        let adherence = Swift.min(f.temperatureAdherence * heatFactor, 1)
        let pts = (timing: f.timing * w.timing * scale,
                   smooth: f.smoothness * w.smoothness * scale,
                   cons: f.consistency * w.consistency * scale,
                   temp: adherence * w.temperatureAdherence * scale,
                   eff: f.efficiency * w.efficiency * scale)
        let penalty = Swift.min(Double(Swift.max(hardPulls, 0)) * config.controlPenalty.pointsPerEvent,
                                config.controlPenalty.maxPoints)
        let sum = pts.timing + pts.smooth + pts.cons + pts.temp + pts.eff
        return RipBreakdown(timing: pts.timing, smoothness: pts.smooth, consistency: pts.cons,
                            temperatureAdherence: pts.temp, efficiency: pts.eff,
                            controlPenalty: penalty, hardPullCount: Swift.max(hardPulls, 0),
                            heatFactor: heatFactor,
                            total: Swift.min(Swift.max(sum - penalty, 0), 100),
                            fractions: f)
    }

    public static let zero = RipBreakdown.make(fractions: .zero, hardPulls: 0)

    /// The score that decides a round in the given mode.
    /// - Quick / Ladder / Daily / Ghost: the Rip Score.
    /// - Steady Hand: smoothness only, scaled to 100, minus a doubled control penalty.
    /// - Precision: timing + temperature adherence + consistency, scaled to 100, minus the penalty.
    public func modeScore(_ mode: FaceoffMode, config: ScoringConfig = .default) -> Double {
        let score: Double
        switch mode {
        case .quick, .ladder, .daily, .ghost:
            return total
        case .steadyHand:
            score = fractions.smoothness * 100 - controlPenalty * config.steadyHandPenaltyMultiplier
        case .precision:
            let w = config.weights
            let denom = w.timing + w.temperatureAdherence + w.consistency
            let adherence = Swift.min(fractions.temperatureAdherence * heatFactor, 1)
            let num = fractions.timing * w.timing + adherence * w.temperatureAdherence
                + fractions.consistency * w.consistency
            score = (denom > 0 ? num / denom * 100 : 0) - controlPenalty
        }
        return Swift.min(Swift.max(score, 0), 100)
    }
}

/// One detected pull from the normalized draw sensor.
public struct PullSegment: Codable, Sendable, Equatable {
    public var start: Double
    public var end: Double
    /// Normalized meter levels (drifting baseline), as the Rip Meter shows them.
    public var levels: [Double]
    /// Raw draw above the baseline frozen at pull start. Smoothness and consistency use this,
    /// because the live baseline drifts up during a long pull and would read a steady draw
    /// as a fading one.
    public var lifts: [Double] = []
    public var duration: Double { end - start }
    public var meanLevel: Double { FaceoffStats.mean(levels) }
    public var meanLift: Double { FaceoffStats.mean(lifts) }
    public var peakLevel: Double { levels.max() ?? 0 }
}

/// A pull held above the pull-warn threshold for ≥ 600 ms (fires the haptic warning).
public struct HardPullEvent: Codable, Sendable, Equatable {
    public var start: Double
    public var duration: Double
}

/// Everything the scorer found in a round.
public struct RipReport: Codable, Sendable, Equatable {
    public var breakdown: RipBreakdown
    public var pulls: [PullSegment]
    public var hardPulls: [HardPullEvent]
    public var puffCount: Int
    public var tempDips: [TempDipDetector.Dip]
    /// Share of scored draw-sensor pulls that overlap a temperature dip (cross-check, 0–1).
    public var dipAgreement: Double
    public var gate: SessionQualityGate.Verdict
    /// Normalizer peak history after this round — persist and pass back as `priorPeaks`.
    public var drawPeaks: [Double]
    public var windowOpen: Double?
    public var windowClose: Double?
}

/// Computes the Rip Score from telemetry. Pure and deterministic.
public struct RipScorer: Sendable {
    public var config: ScoringConfig
    /// Draw peaks carried over from earlier sessions (MinceWare persists 30).
    public var priorPeaks: [Double]

    public init(config: ScoringConfig = .default, priorPeaks: [Double] = []) {
        self.config = config
        self.priorPeaks = priorPeaks
    }

    /// First heating sample at or above the ready temperature (or in the device's ready state).
    public static func detectWindowOpen(_ samples: [FaceoffSample], intent: FaceoffProfileIntent) -> Double? {
        samples.first { $0.state.isHeating && ($0.tempF >= intent.readyTempF || $0.state == .ready) }?.time
    }

    /// - Parameters:
    ///   - windowOpen: when the scored window opened; `nil` auto-detects from the ready temp.
    ///   - windowClose: when the cycle ended; `nil` uses the last in-cycle sample.
    ///   - normalizeHeat: apply heat-difficulty normalization ("Your Rules" matches).
    public func score(_ rawSamples: [FaceoffSample], intent: FaceoffProfileIntent,
                      windowOpen: Double? = nil, windowClose: Double? = nil,
                      normalizeHeat: Bool = false) -> RipReport {
        let samples = rawSamples.filter { $0.time.isFinite && $0.tempF.isFinite }
        let open = windowOpen ?? Self.detectWindowOpen(samples, intent: intent)
        let close = windowClose ?? samples.last(where: { $0.state.isInCycle })?.time
        let gate = config.qualityGate.evaluate(samples)

        // Draw sensor → levels, pulls, puffs, hard pulls.
        //
        // Two input shapes: the raw sensor through `DrawNormalizer` (older Peaks), or the app's
        // already-normalized direct level for the Proxy (`led/dif` is a pinned 0-1 inhale reading,
        // not a proportional airflow value). Mixing them would make every Proxy pull score as a
        // maximum, which is exactly what made Faceoff unplayable on the Proxy.
        var normalizer = DrawNormalizer(config: config.normalizer, peaks: priorPeaks)
        let direct = samples.contains { $0.drawLevel != nil }
        var wasPulling = false
        var puffs = PuffCounter(countAt: config.puffCountAt, rearmAt: config.puffRearmAt)
        var dips = TempDipDetector(config: config.tempDip)
        var levels: [Double] = []
        var inPull: [Bool] = []
        var pulls: [PullSegment] = []
        var hardPulls: [HardPullEvent] = []
        var current: PullSegment?
        var pullBaseline = 0.0
        var overStart: Double?

        for s in samples {
            let level: Double
            let pulling: Bool
            let started: Bool
            let ended: Bool
            let beforeWindow = direct && open.map { s.time < $0 } ?? false
            if direct {
                level = FaceoffStats.clamp01(s.drawLevel ?? 0)
                if beforeWindow {
                    // Preheat / leftover sensor before the scored window is not a round pull.
                    pulling = false
                    started = false
                    ended = false
                    wasPulling = false
                } else {
                    pulling = s.drawPulling ?? (level >= 0.9)
                    started = pulling && !wasPulling
                    ended = !pulling && wasPulling
                    wasPulling = pulling
                }
            } else {
                let out = normalizer.update(raw: s.drawRaw, time: s.time)
                level = out.level
                pulling = out.inPull
                started = out.pullStarted
                ended = out.pullEnded
            }
            levels.append(level)
            inPull.append(pulling || ended)
            if !beforeWindow { puffs.update(level: level) }
            dips.update(time: s.time, tempF: s.tempF)

            if started {
                current = PullSegment(start: s.time, end: s.time, levels: [])
                pullBaseline = direct ? 0 : (normalizer.baseline ?? 0)
            }
            if pulling {
                current?.levels.append(level)
                current?.lifts.append(Swift.max(0, (direct ? level : s.drawRaw) - pullBaseline))
            }
            if ended, var c = current {
                c.end = s.time
                if direct {
                    // The pinned sensor keeps its high value through the post-pull hold, so a
                    // segment built from `drawPulling` is longer than the real rip. Remove the
                    // hold and add back the start lead the detector already accounts for.
                    let correction = InhaleMeter.Config().postHoldS - InhaleMeter.Config().startLeadS
                    c.start = Swift.min(c.end, c.start + correction)
                }
                pulls.append(c)
                current = nil
            }

            // The direct reading saturates at 1.0 for every real pull, so it cannot tell a hard
            // pull from a normal one. Skipping the control penalty is honest; inventing one would
            // punish every Proxy pull.
            if !direct {
                let over = level > config.pullWarnThreshold && s.state.isInCycle
                if over, overStart == nil { overStart = s.time }
                if !over, let st = overStart {
                    if s.time - st >= config.controlPenalty.minOverSeconds {
                        hardPulls.append(HardPullEvent(start: st, duration: s.time - st))
                    }
                    overStart = nil
                }
            }
        }
        if var c = current, let last = samples.last {
            c.end = last.time
            pulls.append(c)
        }
        if !direct, let st = overStart, let last = samples.last, last.time - st >= config.controlPenalty.minOverSeconds {
            hardPulls.append(HardPullEvent(start: st, duration: last.time - st))
        }

        let scored = pulls.filter { $0.duration >= config.minScoredPullSeconds }
        let fractions: ComponentFractions
        if scored.isEmpty {
            fractions = .zero
        } else {
            fractions = ComponentFractions(
                timing: timingFraction(samples, inPull: inPull, scored: scored, open: open, close: close),
                smoothness: smoothnessFraction(scored),
                consistency: consistencyFraction(scored),
                temperatureAdherence: adherenceFraction(samples, intent: intent, open: open, close: close),
                efficiency: efficiencyFraction(samples, inPull: inPull, all: pulls, scored: scored, close: close))
        }
        let factor = normalizeHeat ? config.heatDifficulty.factor(targetF: intent.targetTempF) : 1
        let breakdown = RipBreakdown.make(fractions: fractions, hardPulls: hardPulls.count,
                                          heatFactor: factor, config: config)

        let agreeing = scored.filter { p in
            dips.dips.contains { $0.start <= p.end + 1 && $0.end >= p.start - 1 }
        }.count
        return RipReport(breakdown: breakdown, pulls: pulls, hardPulls: hardPulls,
                         puffCount: puffs.count, tempDips: dips.dips,
                         dipAgreement: scored.isEmpty ? 0 : Double(agreeing) / Double(scored.count),
                         gate: gate, drawPeaks: direct ? priorPeaks : normalizer.peaks, windowOpen: open, windowClose: close)
    }

    // MARK: Components

    /// Share of pull time spent in the ready window with the chamber heating, times a
    /// latency factor for how promptly the first pull followed the window opening.
    private func timingFraction(_ s: [FaceoffSample], inPull: [Bool], scored: [PullSegment],
                                open: Double?, close: Double?) -> Double {
        guard let open else { return 0 }
        var total = 0.0
        var inWindow = 0.0
        for i in 0..<(s.count - 1) where inPull[i] {
            let dt = Swift.max(0, s[i + 1].time - s[i].time)
            total += dt
            if s[i].time >= open, s[i].time <= (close ?? .infinity), s[i].state.isHeating { inWindow += dt }
        }
        guard total > 0 else { return 0 }
        let firstInWindow = scored.first { $0.end >= open }?.start ?? open
        let latency = Swift.max(0, firstInWindow - open)
        let full = config.timingFullCreditSeconds
        let zero = Swift.max(config.timingZeroCreditSeconds, full + 0.001)
        let latencyFactor: Double
        if latency <= full {
            latencyFactor = 1
        } else {
            let t = Swift.min((latency - full) / (zero - full), 1)
            latencyFactor = 1 - t * (1 - config.timingMinLatencyFactor)
        }
        return inWindow / total * latencyFactor
    }

    /// Duration-weighted mean of (1 − within-pull CV / cvForZero), edges trimmed.
    private func smoothnessFraction(_ scored: [PullSegment]) -> Double {
        var weighted = 0.0
        var weight = 0.0
        for p in scored {
            let n = p.lifts.count
            let k = Int(Double(n) * config.smoothnessTrimFraction)
            let core = n - 2 * k >= 3 ? Array(p.lifts[k..<(n - k)]) : p.lifts
            let cv = FaceoffStats.coefficientOfVariation(core)
            let f = FaceoffStats.clamp01(1 - cv / config.smoothnessCVForZero)
            weighted += f * p.duration
            weight += p.duration
        }
        return weight > 0 ? weighted / weight : 0
    }

    /// Low variance across pulls in duration and mean level. A single pull is fully consistent.
    private func consistencyFraction(_ scored: [PullSegment]) -> Double {
        guard scored.count > 1 else { return 1 }
        let cvD = FaceoffStats.coefficientOfVariation(scored.map(\.duration))
        let cvL = FaceoffStats.coefficientOfVariation(scored.map(\.meanLift))
        return FaceoffStats.clamp01(1 - ((cvD + cvL) / 2) / config.consistencyCVForZero)
    }

    /// Time-weighted share of the heating window spent within the profile's band.
    private func adherenceFraction(_ s: [FaceoffSample], intent: FaceoffProfileIntent,
                                   open: Double?, close: Double?) -> Double {
        guard let open, s.count > 1 else { return 0 }
        let band = intent.bandF ?? config.temperatureBandF
        var total = 0.0
        var inBand = 0.0
        for i in 0..<(s.count - 1) {
            let t = s[i].time
            guard t >= open, t <= (close ?? .infinity), s[i].state.isHeating else { continue }
            let dt = Swift.max(0, s[i + 1].time - t)
            total += dt
            if abs(s[i].tempF - intent.targetTempF) <= band { inBand += dt }
        }
        return total > 0 ? inBand / total : 0
    }

    /// Clean result: share of pull time inside the cycle (not overrunning it), times the share
    /// of pulls that were decisive rather than sensor-blip fumbles.
    private func efficiencyFraction(_ s: [FaceoffSample], inPull: [Bool], all: [PullSegment],
                                    scored: [PullSegment], close: Double?) -> Double {
        var total = 0.0
        var inCycle = 0.0
        for i in 0..<(s.count - 1) where inPull[i] {
            let dt = Swift.max(0, s[i + 1].time - s[i].time)
            total += dt
            if s[i].state.isInCycle, s[i].time <= (close ?? .infinity) { inCycle += dt }
        }
        guard total > 0, !all.isEmpty else { return 0 }
        return inCycle / total * Double(scored.count) / Double(all.count)
    }
}
