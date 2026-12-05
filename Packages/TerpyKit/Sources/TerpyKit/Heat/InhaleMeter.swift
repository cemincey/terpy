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
/// ordinary pulls. The meter now tracks the quiet floor and starts when the reading rises
/// `startRise` above it, with an absolute floor (`minStartLevel`) above the documented ~0.4 idle
/// wobble. A reading that starts high and stays high (a held preheat value, or a sensor that is
/// pinned) never rises above its own baseline, so it cannot become a 30 s hit.
///
/// The reading lags the real pull by about 0.4 s at the start and 0.6 s at the end, so the
/// reported pull time is corrected by those constants. The display level only rises while a pull
/// is active and falls quickly after it ends, which stops the 5 s sensor fade from looking like a
/// 5 s draw.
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
        /// ...and it lets go about this long after it really ends.
        public var endLagS: Double = 0.6
        /// A dip below the end level shorter than this is the same pull. Real pulls often wobble at
        /// the sensor for a fraction of a second; splitting one rip into two made each look short.
        public var mergeGapS: Double = 0.7
        /// How fast the bar falls after a pull ends, in level per second.
        public var releasePerS: Double = 4
        /// A frozen reading is not an eternal pull. End it after this long.
        public var maxPullS: Double = 30
        /// How quickly the quiet floor follows a fall (fast) and a rise (slow). A real pull
        /// outruns the slow rise; a preheat fade pulls the floor down quickly.
        public var baselineFallPerSample: Double = 0.8
        public var baselineRisePerSample: Double = 0.04
        public init() {}
    }

    public struct Output: Sendable, Equatable {
        /// Display level 0-1. Rises only in a pull; falls after it.
        public var level: Double
        public var inPull: Bool
        public var pullStarted: Bool
        public var pullEnded: Bool
        /// This sample completed a pull that met `minPullS`.
        public var counted: Bool
        /// Live hit time while pulling; 0 when not.
        public var seconds: Double
        public var span: Double
    }

    public let config: Config
    public private(set) var inPull = false
    /// Lifetime pulls seen by this meter (the recorder keeps its own per-cycle count).
    public private(set) var puffs = 0
    /// Duration of the last completed pull, lag-corrected.
    public private(set) var lastPullS: Double = 0
    public private(set) var level: Double = 0
    private var startedAt: Double?
    private var lastTime: Double?
    /// The quiet floor this cycle, learned from live samples while not pulling. nil until the
    /// first live sample after preheat (or after a paused sensor). A held high value becomes the
    /// floor, so it cannot start a pull by itself.
    private var baseline: Double?
    /// The sample where the reading first fell below the end level. The pull is only closed once
    /// the merge gap passes, so a short dip stays one hit.
    private var pendingEndAt: Double?

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        inPull = false
        puffs = 0
        lastPullS = 0
        level = 0
        startedAt = nil
        lastTime = nil
        baseline = nil
        pendingEndAt = nil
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
        if !isLive {
            // Frozen, or heat-up. Forget the quiet floor so the first live sample after Ready
            // becomes the new baseline instead of inheriting a preheat value.
            baseline = nil
        }
        var started = false
        var ended = false
        var counted = false
        let endLevel = self.endLevel

        // Close a pull once its short dip has lasted longer than the merge gap. Closing at the
        // dip's first low sample keeps the hit time from growing by the merge window.
        if inPull, let endAt = pendingEndAt, time - endAt >= config.mergeGapS {
            let corrected = Swift.max(0, endAt - (startedAt ?? endAt) + config.startLeadS - config.endLagS)
            inPull = false
            ended = true
            lastPullS = corrected
            if corrected >= config.minPullS {
                puffs += 1
                counted = true
            }
            startedAt = nil
            pendingEndAt = nil
            level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
        }

        if inPull {
            // A reading that comes back inside the merge gap is the same pull: cancel the pending
            // end and keep the original start time.
            if let endAt = pendingEndAt, v >= endLevel, time - endAt < config.mergeGapS {
                pendingEndAt = nil
            }
            if pendingEndAt == nil {
                level = Swift.max(level, v)
                if v < endLevel { pendingEndAt = time }
            } else {
                // The sensor has let go; let the bar fall while we wait out the merge gap.
                level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
            }
            let rawDuration = (pendingEndAt ?? time) - (startedAt ?? time)
            if rawDuration >= config.maxPullS {
                let corrected = Swift.max(0, rawDuration + config.startLeadS - config.endLagS)
                inPull = false
                ended = true
                lastPullS = corrected
                if corrected >= config.minPullS {
                    puffs += 1
                    counted = true
                }
                startedAt = nil
                pendingEndAt = nil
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
                started = true
                startedAt = time
                pendingEndAt = nil
                level = v
            } else {
                updateBaseline(with: v)
                level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
            }
        } else {
            level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
        }

        return Output(level: level, inPull: inPull, pullStarted: started, pullEnded: ended,
                      counted: counted, seconds: seconds, span: 1)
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
