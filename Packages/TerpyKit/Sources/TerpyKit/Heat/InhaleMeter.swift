import Foundation

/// Which detector the heat path uses for `/p/app/led/dif`.
///
/// - `adaptive`: the original `DrawNormalizer` (MinceWare `$r`). Best for a proportional raw
///   signal on older Peaks. Kept for Peak Pro and for Faceoff's scoring pipeline.
/// - `direct01`: the Proxy's inhale reading. A labeled capture of the Proxy (Emberline, 2026-12)
///   shows the value jumps to 1.0 within ~0.4 s of a pull, sits at 1.0 while pulling, holds about
///   0.9 s after the pull, then fades over ~5 s. Idle wobble reaches ~0.4. It is not a
///   proportional airflow number, so a baseline/span normalizer either calls the wobble a pull
///   or loses a real one in the baseline.
public enum DrawSensorMode: String, Sendable, Equatable, Codable {
    case adaptive
    case direct01
}

/// Pull detector for a direct 0-1 inhale reading (the Proxy's `/p/app/led/dif`).
///
/// The absolute level varies by device and by how hard the pull is: one owner's recording pegs at
/// 1.0, another only reaches ~0.6 unless the pull is hard. A fixed 0.90 start therefore missed
/// ordinary pulls. The meter tracks the quiet floor and starts when the reading rises
/// `startRise` above it, with an absolute floor (`minStartLevel`) above the documented ~0.4 idle
/// wobble. A reading that starts high and stays high (a held preheat value, or a sensor that is
/// pinned) never rises above its own baseline, so it cannot become a 30 s hit.
///
/// R12: the coarse 180 ms sampler made a short sip a coin flip and let a single noisy sample count
/// as a hit. A start now has to hold for `startConfirmS` before it can count, a release close to the
/// quiet floor ends at the first low sample, and only a shallow dip waits out the merge window. A
/// reading pinned for `maxPullS` is discarded instead of being recorded as a very long hit.
///
/// The reading lags the real pull by about 0.4 s at the start and 0.6 s at the end, so the reported
/// pull time is corrected by those constants. The display level only rises while a pull is active
/// and falls quickly after it ends, which stops the 5 s sensor fade from looking like a 5 s draw.
///
/// Pure value type: no I/O, no timers, no BLE traffic.
public struct InhaleMeter: Sendable, Equatable {
    public struct Config: Sendable, Equatable {
        /// Absolute floor for a pull start, above the ~0.4 idle wobble in the Proxy capture.
        public var minStartLevel: Double = 0.5
        /// A pull must also rise this far above the quiet floor. This is what makes a soft pull
        /// (0.6 on a device whose rest is 0.5) register while a held preheat value does not.
        public var startRise: Double = 0.1
        /// A pull ends this far above the quiet floor...
        public var endRise: Double = 0.05
        /// ...but never below this absolute floor.
        public var minEndLevel: Double = 0.34
        /// A pull shorter than this (after the lag correction) is a blip, not a puff.
        public var minPullS: Double = 0.35
        /// The sensor sees a pull about this long after it really starts.
        public var startLeadS: Double = 0.55
        /// The sensor holds its pinned value about this long after the pull really ends. The
        /// reported hit time subtracts it; otherwise every pull looked ~1 s long.
        public var postHoldS: Double = 0.9
        /// A fall this far below the pull's peak marks the start of the release. A pinned 0-1
        /// sensor does not fade gradually, so this catches the end long before the 5 s tail.
        public var releaseDrop: Double = 0.1
        /// A relative drop must persist this long before it ends the pull. A short airflow dip
        /// that recovers is still one rip.
        public var releaseConfirmS: Double = 0.5
        /// A dip below the end level shorter than this is the same pull. Real pulls often wobble at
        /// the sensor for a fraction of a second; splitting one rip into two made each look short.
        public var mergeGapS: Double = 0.7
        /// How fast the bar falls after a pull ends, in level per second.
        public var releasePerS: Double = 4
        /// A frozen reading is not an eternal pull. End it after this long and discard it.
        public var maxPullS: Double = 30
        /// How quickly the quiet floor follows a fall (fast) and a rise (slow). A real pull
        /// outruns the slow rise; a preheat fade pulls the floor down quickly.
        public var baselineFallPerSample: Double = 0.8
        public var baselineRisePerSample: Double = 0.04
        /// A start must hold this long before it can count. One noisy sample is not a hit.
        public var startConfirmS: Double = 0.12
        /// A release closer than this to the quiet floor is a real release. It closes at the first
        /// low sample instead of waiting the whole merge window.
        public var deepDipRise: Double = 0.12
        /// A deep release must persist this long. A one-sample dropout is not the end of a pull.
        public var endConfirmS: Double = 0.1
        /// Which pearl (if any) is in the chamber. Accessory calibration only; see `TerpPearlSize`.
        public var pearls: TerpPearlSize = .none
        public init() {}

        /// Config tuned for a chamber with this pearl size. Heat is untouched; only the draw
        /// confirmation, merge and rise windows move.
        public init(pearls: TerpPearlSize) {
            self.init()
            self.pearls = pearls
            self.startConfirmS = pearls.startConfirmS
            self.mergeGapS = pearls.mergeGapS
            self.startRise = pearls.startRise
        }

        /// R15 M6: the whole chamber (pearl, glass, cap), clamped so no setup can blind the
        /// detector. Heat, temperature, time and every device path stay untouched.
        public init(setup: ChamberSetup) {
            self.init()
            self.pearls = setup.pearls
            self.startConfirmS = Swift.min(Swift.max(setup.startConfirmS, ChamberSetup.confirmRange.lowerBound),
                                           ChamberSetup.confirmRange.upperBound)
            self.mergeGapS = Swift.min(Swift.max(setup.mergeGapS, ChamberSetup.mergeRange.lowerBound),
                                       ChamberSetup.mergeRange.upperBound)
            self.startRise = Swift.min(Swift.max(setup.startRise, ChamberSetup.riseRange.lowerBound),
                                       ChamberSetup.riseRange.upperBound)
        }
    }

    public struct Output: Sendable, Equatable {
        /// Display level 0-1. Rises only in a pull; falls after it.
        public var level: Double
        public var inPull: Bool
        public var pullStarted: Bool
        public var pullEnded: Bool
        /// This sample completed a pull that met `minPullS` and held long enough to confirm.
        public var counted: Bool
        /// The pull ran into the stuck-sensor guard and was thrown away.
        public var abandoned: Bool = false
        /// Live hit time while pulling; 0 when not.
        public var seconds: Double
        public var span: Double
    }

    public let config: Config
    public private(set) var inPull = false
    /// Lifetime pulls seen by this meter (the recorder keeps its own per-cycle count).
    public private(set) var puffs = 0
    /// Pulls thrown away by the stuck-sensor guard (diagnostics; never a hit).
    public private(set) var discardedPulls = 0
    /// Duration of the last completed pull, lag-corrected.
    public private(set) var lastPullS: Double = 0
    public private(set) var level: Double = 0
    private var startedAt: Double?
    /// True once the start has held for `startConfirmS`; only a confirmed pull can count.
    private var startConfirmed = false
    /// Highest level seen during this pull. The release is a fall from this value, not the slow
    /// fade crossing a fixed threshold.
    private var peak: Double = 0
    private var lastTime: Double?
    private var lastLiveTime: Double?
    /// The quiet floor this cycle, learned from live samples while not pulling. nil until the
    /// first live sample after preheat (or after a paused sensor). A held high value becomes the
    /// floor, so it cannot start a pull by itself.
    private var baseline: Double?
    /// The sample where the reading first fell below the end level. The pull is only closed once
    /// the merge gap (or the shorter deep-release window) passes, so a short dip stays one hit.
    private var pendingEndAt: Double?
    /// True when the dip reached the quiet floor (a real release, not a shallow wobble).
    private var pendingEndDeep = false

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        inPull = false
        puffs = 0
        discardedPulls = 0
        lastPullS = 0
        level = 0
        startedAt = nil
        startConfirmed = false
        peak = 0
        lastTime = nil
        lastLiveTime = nil
        baseline = nil
        pendingEndAt = nil
        pendingEndDeep = false
    }

    /// Feed one reading. `live` is false when the Proxy says dynamic inhale is off (`/p/app/led/dia`
    /// is 0) or before the cycle has reached temperature: the reading is frozen or is heat-up, so it
    /// must not count as a pull.
    public mutating func update(raw: Double, time: Double, live: Bool = true) -> Output {
        guard time.isFinite else {
            return Output(level: level, inPull: inPull, pullStarted: false, pullEnded: false,
                          counted: false, seconds: seconds, span: 1)
        }
        let dt = Swift.min(Swift.max(0, time - (lastTime ?? time)), 1)
        lastTime = time
        let isLive = live && raw.isFinite
        let v = isLive ? Swift.min(Swift.max(raw, 0), 1) : 0
        if isLive {
            lastLiveTime = time
        } else {
            // Frozen, or heat-up. Forget the quiet floor so the first live sample after Ready
            // becomes the new baseline instead of inheriting a preheat value.
            baseline = nil
        }
        var started = false
        var ended = false
        var counted = false
        var abandoned = false

        // A paused sensor or a finished cycle ends the pull at the last live sample. It can count
        // only if it had already confirmed as a real pull.
        if !isLive, inPull {
            let result = close(at: lastLiveTime ?? startedAt ?? time, countIfConfirmed: true, floor: 0)
            // Keep the "first live sample becomes the floor" rule: a held preheat or paused value
            // must not be measured against an empty floor and start a phantom pull.
            baseline = nil
            ended = true
            counted = result
            level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
        }

        if inPull {
            // A start has to hold for a moment. Until it does, a single noisy sample cannot count.
            if !startConfirmed, v >= startLevel, let startedAt,
               time - startedAt >= config.startConfirmS {
                startConfirmed = true
            }

            if let endAt = pendingEndAt {
                let waited = time - endAt
                if v < endLevel, v < (baseline ?? 0) + config.deepDipRise {
                    pendingEndDeep = true
                }
                if pendingEndDeep, waited >= config.endConfirmS {
                    // A release to the quiet floor ends at the first low sample, so the hit time
                    // does not grow by the merge window. A one-sample dropout cannot get here.
                    counted = close(at: endAt, countIfConfirmed: true, floor: v)
                    ended = true
                } else if v > peak - config.releaseDrop / 2, waited < config.mergeGapS {
                    // The reading came back: a short airflow dip, not the end of the rip.
                    pendingEndAt = nil
                    pendingEndDeep = false
                } else if !pendingEndDeep, waited >= config.releaseConfirmS {
                    // The pinned value has started to fall and has not come back. That is the
                    // release; close where it started so the fade is never part of the hit.
                    counted = close(at: endAt, countIfConfirmed: true, floor: v)
                    ended = true
                } else if waited >= config.mergeGapS {
                    // A shallow dip that will not recover: close where it started.
                    counted = close(at: endAt, countIfConfirmed: true, floor: v)
                    ended = true
                }
            }
            if inPull {
                if pendingEndAt == nil {
                    peak = Swift.max(peak, v)
                    level = Swift.max(level, v)
                    if v <= peak - config.releaseDrop || v < endLevel {
                        pendingEndAt = time
                        pendingEndDeep = v < (baseline ?? 0) + config.deepDipRise
                    }
                } else {
                    // The sensor has let go; let the bar fall while we wait out the merge gap.
                    level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
                }
                // A pinned sensor is not a 30 s hit. Throw it away instead of recording it.
                let span = (pendingEndAt ?? time) - (startedAt ?? time)
                if span >= config.maxPullS {
                    _ = close(at: pendingEndAt ?? time, countIfConfirmed: false, floor: v)
                    discardedPulls += 1
                    abandoned = true
                    ended = true
                }
            }
            if ended {
                level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
            }
        } else if isLive {
            if baseline == nil {
                // The first live sample sets the floor, but cannot itself be a pull: a held
                // preheat value is high at Ready and must not start a 30 s hit.
                baseline = v
                level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
            } else if v >= startLevel {
                inPull = true
                startConfirmed = false
                started = true
                startedAt = time
                pendingEndAt = nil
                pendingEndDeep = false
                peak = v
                level = v
            } else {
                updateBaseline(with: v)
                level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
            }
        } else {
            level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
        }

        return Output(level: level, inPull: inPull, pullStarted: started, pullEnded: ended,
                      counted: counted, abandoned: abandoned, seconds: seconds, span: 1)
    }

    /// Close the pull at `end`. Returns `true` only when it met the minimum and had confirmed.
    private mutating func close(at end: Double, countIfConfirmed: Bool, floor: Double) -> Bool {
        let corrected = Swift.max(0, end - (startedAt ?? end) + config.startLeadS - config.postHoldS)
        let counts = countIfConfirmed && startConfirmed && corrected >= config.minPullS
        // The sensor often stays high for a moment after the pull. Make that the quiet floor so
        // the tail cannot immediately start a second, phantom pull.
        baseline = Swift.max(baseline ?? 0, floor)
        inPull = false
        startConfirmed = false
        startedAt = nil
        pendingEndAt = nil
        pendingEndDeep = false
        lastPullS = corrected
        if counts { puffs += 1 }
        return counts
    }

    /// The level a pull must reach. `minStartLevel` clears the documented idle wobble; the rise
    /// above the quiet floor is what lets a soft pull (or a device whose rest is high) count.
    private var startLevel: Double {
        Swift.max(config.minStartLevel, (baseline ?? 0) + config.startRise)
    }

    /// The level a pull must fall below to have ended, kept below the start for hysteresis.
    private var endLevel: Double {
        let floor = Swift.max(config.minEndLevel, (baseline ?? 0) + config.endRise)
        return Swift.min(startLevel - 0.04, floor)
    }

    /// Follow a quiet reading: quickly downward (the preheat fade) and slowly upward (noise).
    private mutating func updateBaseline(with v: Double) {
        guard let b = baseline else { baseline = v; return }
        let rate = v < b ? config.baselineFallPerSample : config.baselineRisePerSample
        baseline = b + (v - b) * rate
    }

    /// Seconds in the current pull, 0 when not pulling. Corrected by the sensor's start lag. While
    /// a short dip is inside the merge gap the clock stops at that dip, not at the current sample.
    public var seconds: Double {
        guard inPull, let startedAt, let lastTime else { return 0 }
        let end = pendingEndAt ?? lastTime
        return Swift.max(0, end - startedAt + config.startLeadS)
    }
}

