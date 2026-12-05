import Foundation

// MARK: - Telemetry input

/// Heat state as the Faceoff core sees it. M7 integration maps the device's operating
/// state (`/p/app/stat/id`, §6) and safety pauses onto this; the Faceoff core never reads
/// the device directly and never issues commands.
public enum FaceoffHeatState: String, Codable, Sendable, CaseIterable {
    case idle, preheat, active, ready, fade, cooldown, error
    /// The device paused the cycle for heat or battery safety (§7.8.2). The round clock stops.
    case safetyPause

    /// Chamber is heating (preheat, active, ready or fade — §7.3).
    public var isHeating: Bool {
        switch self {
        case .preheat, .active, .ready, .fade: return true
        default: return false
        }
    }

    /// Still inside a heat cycle (heating or safety-paused).
    public var isInCycle: Bool { isHeating || self == .safetyPause }

    /// Map the research-derived operating-state enum (§7.3, unverified on the Proxy, §13).
    /// Undefined values (including 4) map to `.idle`.
    public init(deviceStateID: Int) {
        switch deviceStateID {
        case 7: self = .preheat
        case 8: self = .active
        case 9: self = .fade
        case 10: self = .ready
        case 11: self = .cooldown
        case 12: self = .error
        default: self = .idle
        }
    }
}

/// One telemetry sample. Time is plain seconds (any monotonic origin).
public struct FaceoffSample: Codable, Sendable, Equatable {
    public var time: Double
    public var tempF: Double
    /// Draw sensor value (`/p/app/led/dif` decoded, §7.8.3). Unitless; the normalizer adapts.
    public var drawRaw: Double
    public var state: FaceoffHeatState
    /// Already-normalized 0-1 level from the app's direct detector (Proxy `direct01`). When set,
    /// scoring uses this instead of feeding `drawRaw` to `DrawNormalizer`: the Proxy's inhale
    /// reading is a pinned 0-1 signal, so the adaptive normalizer reads every pull as a maximum.
    public var drawLevel: Double?
    /// True while that detector says a pull is in progress. Only meaningful with `drawLevel`.
    public var drawPulling: Bool?

    public init(time: Double, tempF: Double, drawRaw: Double, state: FaceoffHeatState,
                drawLevel: Double? = nil, drawPulling: Bool? = nil) {
        self.time = time
        self.tempF = tempF
        self.drawRaw = drawRaw
        self.state = state
        self.drawLevel = drawLevel
        self.drawPulling = drawPulling
    }
}

// MARK: - Adaptive draw normalization (MinceWare `$r`, research 03 §A.7)

/// Adaptive draw-sensor normalization: a baseline that follows the raw signal down at once
/// and drifts up slowly, a span from the 90th percentile of recent pull peaks, and a 0–1
/// output. A pull starts above `pullStartFraction·span` and ends below `pullEndFraction·span`.
public struct DrawNormalizer: Sendable, Equatable {
    public struct Config: Codable, Sendable, Equatable {
        public var baselineDriftPerSecond: Double = 0.01
        public var minSpan: Double = 0.04
        /// Span before enough pulls have been seen. `.live` uses a smaller one (see below).
        public var defaultSpan: Double = 0.25
        public var peakMultiplier: Double = 1.15
        public var peakPercentile: Double = 0.9
        public var minPeaksForSpan: Int = 3
        public var peakHistory: Int = 30
        public var pullStartFraction: Double = 0.3
        public var pullEndFraction: Double = 0.12
        /// R6 F2: a pull needs at least this much lift in raw units, whatever the span.
        public var absoluteMinLift: Double = 0
        /// R6 F2: ...and at least this many times the resting jitter (smoothed |raw − baseline|).
        public var noiseMultiple: Double = 0
        /// R6 F2: hold the baseline still while a pull is in progress.
        public var freezeBaselineInPull: Bool = false
        public init() {}

        /// R6 F2: the heat-cycle detector (meter, graph, puff count, recap). The old defaults
        /// need a 0.075 lift before the first pull and only adapt after three pulls, so a
        /// weak sensor never registered. This starts at a 0.03 lift (above the resting jitter
        /// gate), adapts after the first pull, and no longer absorbs slow pulls into the baseline.
        /// Faceoff keeps the default config (its scoring is tuned to it).
        public static var live: Config {
            var c = Config()
            c.defaultSpan = 0.10
            c.minPeaksForSpan = 1
            c.absoluteMinLift = 0.012
            c.noiseMultiple = 5
            c.freezeBaselineInPull = true
            return c
        }
    }

    public struct Output: Sendable, Equatable {
        /// Normalized draw 0–1.
        public var level: Double
        public var inPull: Bool
        public var pullStarted: Bool
        public var pullEnded: Bool
        /// The span used for this sample.
        public var span: Double
    }

    public let config: Config
    public private(set) var baseline: Double?
    /// Recent pull peaks (above baseline), oldest first. Persist these between sessions.
    public private(set) var peaks: [Double]
    public private(set) var inPull = false
    private var currentPeak = 0.0
    private var lastTime: Double?
    /// Smoothed resting jitter of the raw signal around the baseline (raw units).
    public private(set) var noise: Double = 0

    public init(config: Config = Config(), peaks: [Double] = []) {
        self.config = config
        self.peaks = Array(peaks.suffix(Swift.max(config.peakHistory, 1)))
    }

    /// Current span: `max(minSpan, P90(peaks)·1.15)`, or `defaultSpan` until enough peaks.
    public var span: Double {
        guard peaks.count >= config.minPeaksForSpan else { return config.defaultSpan }
        return Swift.max(config.minSpan, FaceoffStats.percentile(peaks, config.peakPercentile) * config.peakMultiplier)
    }

    /// Lift (raw units) a sample must exceed to start a pull: the span fraction, but never below
    /// the absolute floor or a multiple of the resting jitter, so noise is not a pull.
    public var startThreshold: Double {
        Swift.max(config.pullStartFraction * span, config.absoluteMinLift, config.noiseMultiple * noise)
    }
    public var endThreshold: Double {
        config.absoluteMinLift > 0 || config.noiseMultiple > 0
            ? Swift.min(config.pullEndFraction * span, startThreshold * 0.6)
            : config.pullEndFraction * span
    }

    public mutating func update(raw: Double, time: Double) -> Output {
        let currentSpan = span
        guard raw.isFinite, time.isFinite else {
            return Output(level: 0, inPull: inPull, pullStarted: false, pullEnded: false, span: currentSpan)
        }
        let dt = Swift.max(0, time - (lastTime ?? time))
        lastTime = time

        // R6 F2: the baseline does not creep up while a pull is in progress, so a slow or long
        // pull is no longer absorbed into the baseline.
        if let b = baseline, raw >= b {
            baseline = (inPull && config.freezeBaselineInPull) ? b : Swift.min(raw, b + config.baselineDriftPerSecond * dt)
        } else {
            baseline = raw
        }
        let lift = raw - (baseline ?? raw)
        var started = false
        var ended = false
        // The start test uses the noise estimate from before this sample, so a pull cannot
        // raise its own gate.
        if !inPull, lift > startThreshold {
            inPull = true
            started = true
            currentPeak = lift
        }
        if !inPull, config.noiseMultiple > 0 {
            // Resting jitter only; one sample can add at most a start-fraction of the span.
            let capped = Swift.min(abs(lift), config.pullStartFraction * currentSpan)
            noise += (capped - noise) * 0.2   // ~5-sample smoothing
        }
        if inPull {
            currentPeak = Swift.max(currentPeak, lift)
            if !started, lift < endThreshold {
                inPull = false
                ended = true
                peaks.append(currentPeak)
                if peaks.count > config.peakHistory { peaks.removeFirst(peaks.count - config.peakHistory) }
            }
        }
        let level = Swift.min(Swift.max(lift / currentSpan, 0), 1)
        return Output(level: level, inPull: inPull, pullStarted: started, pullEnded: ended, span: currentSpan)
    }
}

// MARK: - One set of pull thresholds (R6 F2)

/// Every surface that marks or counts a pull uses these, so the heat meter, the heat graph,
/// Stats and the recap agree. Levels are the normalized 0–1 draw (`DrawNormalizer.Output.level`).
public enum PullThresholds {
    /// At or above this the draw counts as a pull (graph mark, "Drawing", puff count).
    public static let markLevel: Double = 0.35
    /// Back at or below this the puff counter re-arms.
    public static let rearmLevel: Double = 0.15
    /// Samples at or below this are not part of a pull (recap steadiness).
    public static let floorLevel: Double = 0.1
}

// MARK: - Puff counter (MinceWare `Pr(.35,.15)`)

/// Hysteresis puff counter: counts when the normalized draw reaches `countAt` after having
/// dropped to `rearmAt` or below.
public struct PuffCounter: Sendable, Equatable, Codable {
    public var countAt: Double
    public var rearmAt: Double
    public private(set) var count = 0
    private var armed = true

    public init(countAt: Double = PullThresholds.markLevel, rearmAt: Double = PullThresholds.rearmLevel) {
        self.countAt = countAt
        self.rearmAt = rearmAt
    }

    /// Feed one normalized level. Returns `true` when this sample counted a puff.
    @discardableResult
    public mutating func update(level: Double) -> Bool {
        guard level.isFinite else { return false }
        if armed, level >= countAt {
            armed = false
            count += 1
            return true
        }
        if level <= rearmAt { armed = true }
        return false
    }
}

// MARK: - Temperature-dip pull detection (puffsn0w telemetry analyzer, research 03 §B.7)

/// Detects pulls from chamber temperature dips — a cross-check for the draw sensor.
/// Rolling window slope; a dip starts at slope ≤ `startSlopeFPerSecond` (baseline = window
/// max) and ends at slope ≥ `endSlopeFPerSecond` or after `maxPullSeconds`. Valid if it
/// lasted ≥ `minDurationSeconds` and dropped ≥ `minDipF`.
public struct TempDipDetector: Sendable, Equatable {
    public struct Config: Codable, Sendable, Equatable {
        public var windowSeconds: Double = 2.5
        public var minActiveTempF: Double = 350
        public var startSlopeFPerSecond: Double = -2.0
        public var endSlopeFPerSecond: Double = 0.5
        public var maxPullSeconds: Double = 30
        public var minDurationSeconds: Double = 1.0
        public var minDipF: Double = 6
        public init() {}
    }

    public struct Dip: Codable, Sendable, Equatable {
        public var start: Double
        public var end: Double
        public var dipF: Double
        public var duration: Double { end - start }
    }

    private struct Point: Sendable, Equatable { var t: Double; var f: Double }
    private struct Active: Sendable, Equatable { var start: Double; var baseline: Double; var maxDip: Double }

    public let config: Config
    public private(set) var dips: [Dip] = []
    private var window: [Point] = []
    private var active: Active?

    public init(config: Config = Config()) {
        self.config = config
    }

    /// Feed one temperature sample. Returns a dip when a valid one has just completed.
    @discardableResult
    public mutating func update(time: Double, tempF: Double) -> Dip? {
        guard time.isFinite, tempF.isFinite else { return nil }
        window.append(Point(t: time, f: tempF))
        window.removeAll { $0.t < time - config.windowSeconds }

        if tempF < config.minActiveTempF {
            return active == nil ? nil : finish(at: time)
        }
        guard let oldest = window.first, let newest = window.last else { return nil }
        let span = newest.t - oldest.t
        let slope = span > 0 ? (newest.f - oldest.f) / span : 0

        if var a = active {
            a.maxDip = Swift.max(a.maxDip, a.baseline - tempF)
            active = a
            if slope >= config.endSlopeFPerSecond || time - a.start >= config.maxPullSeconds {
                return finish(at: time)
            }
            return nil
        }
        if span > 0, slope <= config.startSlopeFPerSecond {
            let top = window.max { $0.f < $1.f } ?? oldest
            active = Active(start: top.t, baseline: top.f, maxDip: top.f - tempF)
        }
        return nil
    }

    private mutating func finish(at time: Double) -> Dip? {
        guard let a = active else { return nil }
        active = nil
        let dip = Dip(start: a.start, end: time, dipF: a.maxDip)
        guard dip.duration >= config.minDurationSeconds, dip.dipF >= config.minDipF else { return nil }
        dips.append(dip)
        return dip
    }
}

// MARK: - Session quality gate (§7.3, Emberline)

/// A cycle counts toward stats and faceoffs only if it ran ≥20 s and reached ≥450 °F.
public struct SessionQualityGate: Codable, Sendable, Equatable {
    public enum Reason: String, Codable, Sendable { case tooShort, tooCool }

    public struct Verdict: Codable, Sendable, Equatable {
        public var counted: Bool
        public var reasons: [Reason]
        public var durationSeconds: Double
        public var peakTempF: Double
    }

    public var minDurationSeconds: Double = 20
    public var minPeakTempF: Double = 450

    public init(minDurationSeconds: Double = 20, minPeakTempF: Double = 450) {
        self.minDurationSeconds = minDurationSeconds
        self.minPeakTempF = minPeakTempF
    }

    public func evaluate(durationSeconds: Double, peakTempF: Double) -> Verdict {
        var reasons: [Reason] = []
        if !(durationSeconds >= minDurationSeconds) { reasons.append(.tooShort) }
        if !(peakTempF >= minPeakTempF) { reasons.append(.tooCool) }
        return Verdict(counted: reasons.isEmpty, reasons: reasons,
                       durationSeconds: durationSeconds.isFinite ? durationSeconds : 0,
                       peakTempF: peakTempF.isFinite ? peakTempF : 0)
    }

    /// Duration = first to last in-cycle sample; peak = hottest in-cycle sample.
    public func evaluate(_ samples: [FaceoffSample]) -> Verdict {
        let cycle = samples.filter { $0.state.isInCycle && $0.time.isFinite && $0.tempF.isFinite }
        guard let first = cycle.first, let last = cycle.last else {
            return evaluate(durationSeconds: 0, peakTempF: 0)
        }
        let peak = cycle.map(\.tempF).max() ?? 0
        return evaluate(durationSeconds: last.time - first.time, peakTempF: peak)
    }
}

// MARK: - Small statistics helpers

public enum FaceoffStats {
    public static func mean(_ xs: [Double]) -> Double {
        xs.isEmpty ? 0 : xs.reduce(0, +) / Double(xs.count)
    }

    /// Population standard deviation.
    public static func standardDeviation(_ xs: [Double]) -> Double {
        guard xs.count > 1 else { return 0 }
        let m = mean(xs)
        return (xs.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(xs.count)).squareRoot()
    }

    /// Coefficient of variation (sd / mean); 0 for a non-positive mean.
    public static func coefficientOfVariation(_ xs: [Double]) -> Double {
        let m = mean(xs)
        return m > 0 ? standardDeviation(xs) / m : 0
    }

    /// Linear-interpolated percentile, `p` in 0...1. Empty input returns 0.
    public static func percentile(_ xs: [Double], _ p: Double) -> Double {
        let sorted = xs.filter(\.isFinite).sorted()
        guard !sorted.isEmpty else { return 0 }
        let pos = Swift.min(Swift.max(p, 0), 1) * Double(sorted.count - 1)
        let lo = Int(pos.rounded(.down))
        let hi = Swift.min(lo + 1, sorted.count - 1)
        return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - Double(lo))
    }

    public static func clamp01(_ x: Double) -> Double {
        x.isFinite ? Swift.min(Swift.max(x, 0), 1) : 0
    }
}
