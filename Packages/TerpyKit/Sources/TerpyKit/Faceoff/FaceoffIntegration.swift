import Foundation

// Pure-logic pieces the app's M7 integration needs (FaceoffStore), kept here so they are
// unit-tested on Windows/Linux: preset mapping, heat-phase mapping, the live hard-pull watch,
// draw-sensor calibration and the Demo-mode draw synthesizer.

// MARK: - Persona preset IDs → M5 built-in presets

/// Persona JSON names a preferred preset per round (`flavor`, `balanced-hot`, `hot-cloud`, …).
/// Most are M5 built-in preset IDs; two are Faceoff variants of a built-in with a different target.
/// Every result is clamped to `HeatLimits` before it can reach a write (§12.1).
public enum FaceoffPresetMap {
    /// Variant IDs that are not M5 presets: base preset ID, display name, target °F.
    public static let variants: [String: (base: String, name: String, targetF: Double)] = [
        "balanced-hot": ("balanced", "Balanced (hot)", 540),
        "hot-cloud": ("max-vapor", "Hot Cloud", 585),
    ]

    /// The M5 preset (or Faceoff variant of one) for a persona preset ID. Unknown IDs fall back to
    /// M5's default preset so a typo in `Personas.json` never blocks a match.
    public static func preset(for personaPresetID: String, limits: HeatLimits = HeatLimits()) -> Preset {
        var preset: Preset
        if let v = variants[personaPresetID], var base = BuiltInPresets.preset(id: v.base) {
            base.name = v.name
            base.targetF = v.targetF
            base.ramp = nil   // the base ramp's keyframes belong to the base target
            preset = base
        } else if let p = BuiltInPresets.preset(id: personaPresetID) {
            preset = p
        } else {
            preset = BuiltInPresets.preset(id: BuiltInPresets.defaultPresetId)!
        }
        preset.targetF = limits.clamp(preset.targetF)
        preset.durationS = Swift.min(Swift.max(preset.durationS, 10), 120)
        return preset
    }

    /// Whether the ID resolves without falling back.
    public static func isKnown(_ personaPresetID: String) -> Bool {
        variants[personaPresetID] != nil || BuiltInPresets.preset(id: personaPresetID) != nil
    }
}

// MARK: - Heat phase → Faceoff heat state

extension FaceoffHeatState {
    /// Map the app's state-machine phase (from `DashboardState.heatPhase`) to the round engine's state.
    /// Disconnected/unknown map to `nil`: the caller should skip the sample rather than end the round.
    public static func from(_ phase: HeatPhase) -> FaceoffHeatState? {
        switch phase {
        case .preheating: return .preheat
        case .ready: return .ready
        case .active: return .active
        case .fading: return .fade
        case .cooldown: return .cooldown
        case .error: return .error
        case .idle, .sleeping, .off: return .idle
        case .disconnected, .unknown: return nil
        }
    }
}

// MARK: - Live hard-pull watch (haptic warning)

/// Fires once per run of the normalized draw above the pull-warn threshold lasting ≥ `minOverSeconds`
/// (the same rule `RipScorer` penalizes), so the app can play MinceWare's haptic warning live.
public struct HardPullWatch: Sendable, Equatable {
    public var threshold: Double
    public var minOverSeconds: Double
    private var overSince: Double?
    private var firedThisRun = false

    public init(threshold: Double, minOverSeconds: Double = 0.6) {
        self.threshold = threshold
        self.minOverSeconds = minOverSeconds
    }

    /// Returns true exactly when a warning should fire.
    public mutating func update(level: Double, time: Double) -> Bool {
        guard level.isFinite, time.isFinite else { return false }
        if level > threshold {
            if overSince == nil { overSince = time; firedThisRun = false }
            if !firedThisRun, let s = overSince, time - s >= minOverSeconds {
                firedThisRun = true
                return true
            }
        } else {
            overSince = nil
            firedThisRun = false
        }
        return false
    }
}

// MARK: - Draw-sensor calibration (§7.1 step 4)

/// Tunes draw detection to this device: a short rest measures the sensor's resting value and noise,
/// then a few normal pulls (no heat needed) seed `DrawNormalizer`'s peak history, so the first
/// faceoff already has a real span instead of the 0.25 default.
public struct DrawCalibration: Sendable, Equatable {
    public enum Stage: String, Sendable, Equatable { case rest, pulls, done, failed }

    public struct Config: Sendable, Equatable {
        public var restSeconds: Double = 4
        public var pullsNeeded: Int = 3
        /// Give up after this long without enough pulls.
        public var timeoutSeconds: Double = 60
        /// Lift that starts a pull: max(minStartLift, noiseMultiple × rest SD).
        public var minStartLift: Double = 0.02
        public var noiseMultiple: Double = 6
        /// A pull ends when the lift drops below this fraction of its peak.
        public var endFractionOfPeak: Double = 0.35
        /// Pulls shorter than this are blips.
        public var minPullSeconds: Double = 0.5
        /// A "pull" that never ends (sensor stuck high, or a held demo control that missed its
        /// release) fails with `.pullNeverEnded` instead of waiting out the whole timeout.
        public var maxPullSeconds: Double = 10
        public init() {}
    }

    public struct Result: Codable, Sendable, Equatable {
        public var baseline: Double
        public var noise: Double
        /// Pull peaks above baseline: pass to `DrawNormalizer(peaks:)` / `priorPeaks`.
        public var peaks: [Double]
        /// Span the normalizer will use with these peaks.
        public var span: Double
    }

    /// Why calibration failed (plain-language text for the result card).
    public enum Failure: String, Sendable, Equatable {
        case timedOut, pullNeverEnded
        public var message: String {
            switch self {
            case .timedOut: return "Didn't catch three pulls in time. Take steady pulls of a second or more, and let go fully between them."
            case .pullNeverEnded: return "A pull never ended. Let go fully between pulls (the meter should drop back to empty)."
            }
        }
    }

    public let config: Config
    public private(set) var stage: Stage = .rest
    public private(set) var failure: Failure?
    public private(set) var peaks: [Double] = []
    public private(set) var baseline: Double?
    public private(set) var noise: Double = 0
    /// Normalized 0–1 live level for the on-screen meter during the pulls stage.
    public private(set) var liveLevel: Double = 0
    private var startTime: Double?
    private var restValues: [Double] = []
    private var pullStart: Double?
    private var pullPeak = 0.0
    private var lastTime: Double?

    public init(config: Config = Config()) { self.config = config }

    public var startLift: Double { Swift.max(config.minStartLift, config.noiseMultiple * noise) }

    public var result: Result? {
        guard stage == .done, let baseline else { return nil }
        let normalizer = DrawNormalizer(peaks: peaks)
        return Result(baseline: baseline, noise: noise, peaks: peaks, span: normalizer.span)
    }

    /// Overall progress 0–1: the rest stage is the first quarter, each pull an equal share after it.
    public var progress: Double {
        switch stage {
        case .done: return 1
        case .failed: return 0
        case .rest:
            guard let s = lastTime, let st = startTime else { return 0 }
            return 0.25 * Swift.min(1, (s - st) / Swift.max(config.restSeconds, 0.001))
        case .pulls:
            return 0.25 + 0.75 * Double(peaks.count) / Double(Swift.max(config.pullsNeeded, 1))
        }
    }

    /// True while a pull is in progress (for the "Pulling…" label).
    public var isPulling: Bool { pullStart != nil }

    /// Advances the clock without a sample, so a dead sensor still times out (call it on every
    /// loop tick, sample or not).
    @discardableResult
    public mutating func tick(time: Double) -> Stage {
        guard time.isFinite, stage == .rest || stage == .pulls else { return stage }
        if startTime == nil { startTime = time }
        lastTime = time
        if time - startTime! > config.timeoutSeconds { fail(.timedOut) }
        return stage
    }

    private mutating func fail(_ f: Failure) {
        stage = .failed
        failure = f
        liveLevel = 0
        pullStart = nil
    }

    /// Seconds left in the rest stage (for the countdown label).
    public func restRemaining(at time: Double) -> Double {
        guard let s = startTime else { return config.restSeconds }
        return Swift.max(0, config.restSeconds - (time - s))
    }

    @discardableResult
    public mutating func ingest(time: Double, raw: Double) -> Stage {
        guard raw.isFinite, time.isFinite, stage == .rest || stage == .pulls else { return stage }
        if startTime == nil { startTime = time }
        lastTime = time
        let elapsed = time - startTime!
        if elapsed > config.timeoutSeconds { fail(.timedOut); return stage }

        switch stage {
        case .rest:
            restValues.append(raw)
            if elapsed >= config.restSeconds, restValues.count >= 3 {
                // Median is robust to a stray breath during the rest.
                let sorted = restValues.sorted()
                baseline = sorted[sorted.count / 2]
                noise = FaceoffStats.standardDeviation(restValues)
                stage = .pulls
            }
        case .pulls:
            guard let b = baseline else { return stage }
            let lift = raw - b
            liveLevel = FaceoffStats.clamp01(lift / Swift.max(startLift * 6, 0.05))
            if pullStart == nil {
                if lift > startLift { pullStart = time; pullPeak = lift }
            } else {
                pullPeak = Swift.max(pullPeak, lift)
                if time - pullStart! > config.maxPullSeconds { fail(.pullNeverEnded); return stage }
                if lift < config.endFractionOfPeak * pullPeak {
                    if time - pullStart! >= config.minPullSeconds { peaks.append(pullPeak) }
                    pullStart = nil
                    pullPeak = 0
                    if peaks.count >= config.pullsNeeded { stage = .done }
                }
            }
        case .done, .failed:
            break
        }
        return stage
    }
}

// MARK: - Demo-mode draw synthesizer

/// Demo mode has no airflow sensor, so the app synthesizes the raw draw value while the owner holds
/// the on-screen "Hold to draw" control: a 0.4 s ramp to a steady pull with a little wobble and
/// sensor noise, then a quick release. Deterministic for a given seed.
public struct DemoDrawSynth: Sendable {
    public var restRaw: Double = 0.03
    /// Sized so a held pull reads ~0.75 of the default 0.25 span (under the 0.85 pull-warn).
    public var pullLift: Double = 0.19
    public var rampSeconds: Double = 0.4
    public var wobble: Double = 0.015
    public var noise: Double = 0.004
    private var rng: FaceoffRandom
    private var level = 0.0
    private var lastTime: Double?

    public init(seed: UInt64 = 0x7E2F) { rng = FaceoffRandom(seed: seed) }

    /// Back to rest (call before a new calibration or round so an old pull doesn't leak in).
    public mutating func reset() {
        level = 0
        lastTime = nil
    }

    public mutating func sample(time: Double, holding: Bool) -> Double {
        let dt = Swift.max(0, time - (lastTime ?? time))
        lastTime = time
        let step = dt / Swift.max(rampSeconds, 0.05)
        level = holding ? Swift.min(1, level + step) : Swift.max(0, level - step * 1.5)
        let wob = level > 0 ? wobble * Foundation.sin(2 * Double.pi * 0.9 * time) : 0
        let n = (rng.unit() - 0.5) * 2 * noise
        return restRaw + pullLift * level + wob * level + n
    }
}
