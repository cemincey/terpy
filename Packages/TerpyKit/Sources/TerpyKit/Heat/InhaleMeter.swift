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
/// A pull starts at `startLevel` and ends at `endLevel`, both well above the idle wobble. The
/// reading lags the real pull by about 0.4 s at the start and 0.6 s at the end, so the reported
/// pull time is corrected by those constants. The display level only rises while a pull is
/// active and falls quickly after it ends, which stops the 5 s sensor fade from looking like a
/// 5 s draw.
///
/// Pure value type: no I/O, no timers, no BLE traffic.
public struct InhaleMeter: Sendable, Equatable {
    public struct Config: Sendable, Equatable {
        /// At or above this the reading is a pull. The Proxy recording pegs at 1.0.
        public var startLevel: Double = 0.9
        /// Below this the pull has ended. Hysteresis keeps a shaky pull as one hit.
        public var endLevel: Double = 0.86
        /// A pull shorter than this (after the lag correction) is a blip, not a puff.
        public var minPullS: Double = 0.45
        /// The sensor sees a pull about this long after it really starts.
        public var startLeadS: Double = 0.55
        /// ...and it lets go about this long after it really ends.
        public var endLagS: Double = 0.6
        /// A dip below `endLevel` shorter than this is the same pull. Real pulls often wobble at
        /// the sensor for a fraction of a second; splitting one rip into two made each look short.
        public var mergeGapS: Double = 0.7
        /// The meter only starts timing after one live sample below this. A value left over from
        /// preheat (the Proxy holds its last reading, then fades) otherwise counted as a long hit.
        public var armBelowLevel: Double = 0.6
        /// How fast the bar falls after a pull ends, in level per second.
        public var releasePerS: Double = 4
        /// A frozen reading is not an eternal pull. End it after this long.
        public var maxPullS: Double = 30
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
    /// Set at the first sample below `armBelowLevel`, so a leftover preheat value cannot start a
    /// pull. Cleared again while the sensor is not live.
    private var armed = false
    /// The sample where the reading first fell below `endLevel`. The pull is only closed once the
    /// merge gap passes, so a short dip stays one hit.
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
        armed = false
        pendingEndAt = nil
    }

    /// Feed one reading. `live` is false when the Proxy says dynamic inhale is off (`/p/app/led/dia`
    /// is 0): the reading is frozen then, so it must not count as a pull.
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
            // The reading is frozen or not meaningful yet. Do not let it arm the meter; the first
            // live quiet sample after Ready does that.
            armed = false
        }
        var started = false
        var ended = false
        var counted = false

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
            if let endAt = pendingEndAt, v >= config.endLevel, time - endAt < config.mergeGapS {
                pendingEndAt = nil
            }
            if pendingEndAt == nil {
                level = Swift.max(level, v)
                if v < config.endLevel { pendingEndAt = time }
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
        } else if armed, v >= config.startLevel {
            inPull = true
            started = true
            startedAt = time
            pendingEndAt = nil
            level = v
        } else {
            // Idle wobble never rises here; the bar only decays. A quiet live sample arms timing.
            if !armed, isLive, v < config.armBelowLevel { armed = true }
            level = Swift.max(0, Swift.min(v, level - config.releasePerS * dt))
        }

        return Output(level: level, inPull: inPull, pullStarted: started, pullEnded: ended,
                      counted: counted, seconds: seconds, span: 1)
    }

    /// Seconds in the current pull, 0 when not pulling. Corrected by the sensor's start lag. While
    /// a short dip is inside the merge gap the clock stops at that dip, not at the current sample.
    public var seconds: Double {
        guard inPull, let startedAt, let lastTime else { return 0 }
        let end = pendingEndAt ?? lastTime
        return Swift.max(0, end - startedAt + config.startLeadS)
    }
}
