import Foundation

/// What the device looks like right now, as the Warm Q-tip planner sees it.
public struct WarmQtipObservation: Sendable, Equatable {
    /// Seconds on any monotonic clock (`TerpyClock.now`).
    public var time: Double
    public var state: OperatingState?
    public var chamberTempF: Double?

    public init(time: Double, state: OperatingState?, chamberTempF: Double?) {
        self.time = time
        self.state = state
        self.chamberTempF = chamberTempF
    }
}

/// UI cues the planner emits. There is deliberately **no** cue that starts heat (§12.1): the
/// `offerStart` cue shows a Start button; heat starts only if the owner taps it (or presses the
/// device button), through the normal interlocked Start path.
public enum WarmQtipCue: Sendable, Equatable {
    case instructions([String])
    /// Show a Start button for this preset. Never acted on automatically.
    case offerStart(presetID: String)
    /// Keep Stop visible while the chamber is heating.
    case offerStop
    case status(String)
    /// The moment to swab.
    case swabNow(String)
    case haptic
    case finished(String)
    case aborted(String)
}

/// Warm Q-tip assist (§7.10 Care): the owner runs the care preset (`warm-qtip`, device minimum
/// temperature, not counted in stats), and Terpy prompts at the right moment to swab.
///
/// The "right moment" is a guess until checked against Puffco's support pages [UNCONFIRMED]:
/// by default Terpy prompts once the cycle has ended and the chamber is still warm, and closes
/// the window when the chamber has cooled below `windowCloseTempF` or after `windowMaxSeconds`.
public struct WarmQtipPlanner: Sendable, Equatable {
    public struct Config: Sendable, Equatable {
        public var presetID: String = "warm-qtip"
        /// Wait this long after the cycle ends before prompting.
        public var promptDelayAfterCycleEndS: Double = 0
        /// If set, also wait until the chamber is at or below this (°F). [UNCONFIRMED]
        public var swabMaxTempF: Double?
        /// Swab window closes when the chamber cools below this (°F). [UNCONFIRMED]
        public var windowCloseTempF: Double = 150
        /// …or after this long.
        public var windowMaxSeconds: Double = 90
        /// Give up waiting for the owner to start the cycle after this long.
        public var startTimeoutS: Double = 300
        public init() {}
    }

    public enum Phase: String, Sendable, Equatable {
        case idle, waitingForStart, warming, waitingToSwab, swabbing, finished, aborted, cancelled
    }

    public var config: Config
    public private(set) var phase: Phase = .idle
    private var phaseStartedAt: Double = 0
    private var cycleEndedAt: Double?

    public init(config: Config = Config()) { self.config = config }

    public var isActive: Bool {
        switch phase {
        case .waitingForStart, .warming, .waitingToSwab, .swabbing: return true
        case .idle, .finished, .aborted, .cancelled: return false
        }
    }

    /// Start the assist. Shows instructions and a Start button — it does not heat anything.
    public mutating func begin(at time: Double) -> [WarmQtipCue] {
        phase = .waitingForStart
        phaseStartedAt = time
        cycleEndedAt = nil
        return [
            .instructions([
                "Have a cotton swab ready and take off the carb cap.",
                "Tap Start (or press the device button) to run the Warm Q-tip preset at the device's lowest temperature.",
                "Terpy will tell you when to swab.",
            ]),
            .offerStart(presetID: config.presetID),
        ]
    }

    public mutating func cancel() -> [WarmQtipCue] {
        guard isActive else { return [] }
        phase = .cancelled
        return [.finished("Warm Q-tip cancelled.")]
    }

    /// The owner tapped "Done swabbing".
    public mutating func swabDone() -> [WarmQtipCue] {
        guard phase == .swabbing || phase == .waitingToSwab else { return [] }
        phase = .finished
        return [.finished("Nice. Logged a Warm Q-tip clean.")]
    }

    public mutating func observe(_ o: WarmQtipObservation) -> [WarmQtipCue] {
        if o.state == .error, isActive {
            phase = .aborted
            return [.aborted("The device reported an error. Let it cool and check the fault log.")]
        }
        let heating = o.state?.isHeating ?? false
        switch phase {
        case .idle, .finished, .aborted, .cancelled:
            return []
        case .waitingForStart:
            if heating {
                enter(.warming, at: o.time)
                return [.status("Warming the chamber…"), .offerStop]
            }
            if o.time - phaseStartedAt >= config.startTimeoutS {
                phase = .cancelled
                return [.finished("No cycle started, so Warm Q-tip stopped waiting.")]
            }
            return []
        case .warming:
            if heating { return [] }
            cycleEndedAt = o.time
            enter(.waitingToSwab, at: o.time)
            return promptIfReady(o)
        case .waitingToSwab:
            if heating { return [] }
            return promptIfReady(o)
        case .swabbing:
            if heating { return [.offerStop] }
            let cooled = o.chamberTempF.map { $0 < config.windowCloseTempF } ?? false
            if cooled || o.time - phaseStartedAt >= config.windowMaxSeconds {
                phase = .finished
                return [.finished("The chamber has cooled. Run Warm Q-tip again if it needs another pass.")]
            }
            return []
        }
    }

    private mutating func enter(_ p: Phase, at t: Double) {
        phase = p
        phaseStartedAt = t
    }

    private mutating func promptIfReady(_ o: WarmQtipObservation) -> [WarmQtipCue] {
        let ended = cycleEndedAt ?? o.time
        guard o.time - ended >= config.promptDelayAfterCycleEndS else { return [] }
        if let maxF = config.swabMaxTempF, let t = o.chamberTempF, t > maxF { return [] }
        enter(.swabbing, at: o.time)
        return [.haptic, .swabNow("Swab now while the chamber is warm. Gently, around the walls and base.")]
    }
}
