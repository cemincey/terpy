import Foundation

/// Phases of one player round (§7.8.2). The engine only *observes* telemetry: the owner
/// starts the heat on the device or with an explicit tap; nothing here can start heat.
public enum FaceoffRoundPhase: String, Codable, Sendable {
    /// Countdown done; waiting for the owner to start the heat.
    case waitingForHeat
    /// Heating toward the ready temperature. The round clock has not started.
    case preheating
    /// Scored window open; round clock running.
    case live
    /// Device safety pause (heat or battery); round clock stopped.
    case paused
    /// The cycle ended; recording the short tail before finishing.
    case cycleEnded
    /// Cycle ended (or the tail after it was recorded); the round can be scored.
    case finished
}

public enum FaceoffRoundEvent: Codable, Sendable, Equatable {
    case heatStarted(at: Double)
    /// `capped` = the preheat cap fired before the ready temperature was reached.
    case windowOpened(at: Double, capped: Bool)
    case paused(at: Double)
    case resumed(at: Double)
    case cycleEnded(at: Double)
    case finished(at: Double)
}

/// Round state machine: ready-window start, a round clock that pauses with device safety
/// pauses, and resolution when the cycle ends. Feed it samples in time order.
public struct FaceoffRoundEngine: Sendable {
    public let intent: FaceoffProfileIntent
    /// Open the window anyway this long after heat start (Emberline caps preheat at ~90 s).
    public let preheatCapSeconds: Double
    /// Keep recording this long after the cycle ends, so drawing on a cooling chamber
    /// counts against Efficiency.
    public let tailSeconds: Double

    public private(set) var phase: FaceoffRoundPhase = .waitingForHeat
    /// Seconds the scored window has been open, excluding safety pauses.
    public private(set) var roundClock: Double = 0
    public private(set) var heatStartedAt: Double?
    public private(set) var windowOpenedAt: Double?
    public private(set) var cycleEndedAt: Double?
    public private(set) var pausedSeconds: Double = 0
    public private(set) var samples: [FaceoffSample] = []
    private var lastTime: Double?

    public init(intent: FaceoffProfileIntent, preheatCapSeconds: Double = 90, tailSeconds: Double = 5) {
        self.intent = intent
        self.preheatCapSeconds = preheatCapSeconds
        self.tailSeconds = tailSeconds
    }

    /// Feed one sample. Out-of-order or non-finite samples are ignored.
    @discardableResult
    public mutating func ingest(_ s: FaceoffSample) -> [FaceoffRoundEvent] {
        guard s.time.isFinite, s.tempF.isFinite, phase != .finished else { return [] }
        if let last = lastTime, s.time < last { return [] }
        let dt = lastTime.map { s.time - $0 } ?? 0
        lastTime = s.time
        var events: [FaceoffRoundEvent] = []

        if let ended = cycleEndedAt {
            // Tail after the cycle. A new heat cycle ends this round without joining it.
            if s.state.isHeating { phase = .finished; return [.finished(at: s.time)] }
            samples.append(s)
            if s.time - ended >= tailSeconds { phase = .finished; return [.finished(at: s.time)] }
            return []
        }

        switch phase {
        case .waitingForHeat:
            guard s.state.isHeating else { return [] }
            heatStartedAt = s.time
            phase = .preheating
            events.append(.heatStarted(at: s.time))
            samples.append(s)
            events += checkWindow(s)

        case .preheating:
            samples.append(s)
            if !s.state.isInCycle {
                events += endCycle(at: s.time)
            } else if s.state == .safetyPause {
                phase = .paused
                events.append(.paused(at: s.time))
            } else {
                events += checkWindow(s)
            }

        case .live:
            samples.append(s)
            roundClock += dt
            if !s.state.isInCycle {
                events += endCycle(at: s.time)
            } else if s.state == .safetyPause {
                phase = .paused
                events.append(.paused(at: s.time))
            }

        case .paused:
            samples.append(s)
            pausedSeconds += dt
            if !s.state.isInCycle {
                events += endCycle(at: s.time)
            } else if s.state.isHeating {
                phase = windowOpenedAt == nil ? .preheating : .live
                events.append(.resumed(at: s.time))
                if phase == .preheating { events += checkWindow(s) }
            }

        case .cycleEnded, .finished:
            break
        }
        return events
    }

    /// Force the round to resolve now (e.g. the app lost telemetry). Safe to call repeatedly.
    @discardableResult
    public mutating func finish(at time: Double) -> [FaceoffRoundEvent] {
        guard phase != .finished else { return [] }
        var events: [FaceoffRoundEvent] = []
        if cycleEndedAt == nil { cycleEndedAt = time; events.append(.cycleEnded(at: time)) }
        phase = .finished
        events.append(.finished(at: time))
        return events
    }

    /// Score the round (any time; normally once `phase == .finished`).
    public func report(config: ScoringConfig = .default, priorPeaks: [Double] = [],
                       normalizeHeat: Bool = false) -> RipReport {
        RipScorer(config: config, priorPeaks: priorPeaks)
            .score(samples, intent: intent, windowOpen: windowOpenedAt,
                   windowClose: cycleEndedAt, normalizeHeat: normalizeHeat)
    }

    private mutating func checkWindow(_ s: FaceoffSample) -> [FaceoffRoundEvent] {
        guard windowOpenedAt == nil, s.state.isHeating else { return [] }
        let reached = s.tempF >= intent.readyTempF || s.state == .ready
        let capped = !reached && (s.time - (heatStartedAt ?? s.time)) >= preheatCapSeconds
        guard reached || capped else { return [] }
        windowOpenedAt = s.time
        phase = .live
        return [.windowOpened(at: s.time, capped: capped)]
    }

    private mutating func endCycle(at time: Double) -> [FaceoffRoundEvent] {
        guard cycleEndedAt == nil else { return [] }
        cycleEndedAt = time
        guard tailSeconds > 0 else {
            phase = .finished
            return [.cycleEnded(at: time), .finished(at: time)]
        }
        phase = .cycleEnded
        return [.cycleEnded(at: time)]
    }
}
