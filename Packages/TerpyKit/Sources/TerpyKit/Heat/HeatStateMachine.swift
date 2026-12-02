import Foundation

/// `/p/app/stat/id` values (research 03 §A.6 — a best guess until verified on the Proxy, §13 #4).
/// State 4 is undefined; unknown raw values are kept, never assumed.
public enum OperatingState: Sendable, Equatable, Hashable {
    case idle(UInt8)        // 0, 5, 13
    case off                // 1
    case booting            // 2
    case sleep              // 3
    case select             // 6
    case preheat            // 7
    case active             // 8
    case fade               // 9
    case ready              // 10
    case cooldown           // 11
    case error              // 12
    case unknown(UInt8)

    public init(raw: UInt8) {
        switch raw {
        case 0, 5, 13: self = .idle(raw)
        case 1: self = .off
        case 2: self = .booting
        case 3: self = .sleep
        case 6: self = .select
        case 7: self = .preheat
        case 8: self = .active
        case 9: self = .fade
        case 10: self = .ready
        case 11: self = .cooldown
        case 12: self = .error
        default: self = .unknown(raw)
        }
    }

    public var raw: UInt8 {
        switch self {
        case .idle(let r): r
        case .off: 1
        case .booting: 2
        case .sleep: 3
        case .select: 6
        case .preheat: 7
        case .active: 8
        case .fade: 9
        case .ready: 10
        case .cooldown: 11
        case .error: 12
        case .unknown(let r): r
        }
    }

    /// "Heating" = preheat, active, ready or fade.
    public var isHeating: Bool {
        switch self {
        case .preheat, .active, .ready, .fade: true
        default: false
        }
    }

    /// States in which Start is refused.
    public var blocksStart: Bool {
        switch self {
        case .cooldown, .error, .off, .booting, .unknown: true
        default: isHeating
        }
    }
}

/// High-level heat-cycle phase the UI and recorder see.
public enum HeatPhase: String, Sendable, Equatable {
    case disconnected, idle, preheating, ready, active, fading, cooldown, sleeping, off, error, unknown
}

/// One telemetry snapshot (temperatures in °C; nil = not read this tick).
public struct TelemetrySample: Sendable, Equatable {
    public var time: Double
    public var state: OperatingState?
    public var tempC: Double?
    public var targetC: Double?
    public var elapsedS: Double?
    public var totalS: Double?
    public var draw: Double?
    public var batteryPct: Double?
    public var charging: Bool?

    public init(time: Double, state: OperatingState? = nil, tempC: Double? = nil, targetC: Double? = nil,
                elapsedS: Double? = nil, totalS: Double? = nil, draw: Double? = nil,
                batteryPct: Double? = nil, charging: Bool? = nil) {
        self.time = time
        self.state = state
        self.tempC = tempC
        self.targetC = targetC
        self.elapsedS = elapsedS
        self.totalS = totalS
        self.draw = draw
        self.batteryPct = batteryPct
        self.charging = charging
    }
}

public enum EmergencyReason: String, Sendable, Equatable, Codable {
    case overTemperature      // chamber ≥ 600 °F
    case staleTemperature     // no temperature for > 4 s while heating
    case targetAboveLimit     // device target > min(590, user max) + 5 °F
}

public enum HeatEvent: Sendable, Equatable {
    case phaseChanged(from: HeatPhase, to: HeatPhase)
    case cycleStarted(at: Double)
    /// Preheat finished (Ready/Active reached) — "Ready" notification.
    case reachedTemperature(at: Double, tempC: Double)
    case cycleEnded(CycleSummary)
    case emergencyStop(EmergencyReason)
}

/// Emberline's quality gate (§7.3): counts only if ≥ 20 s and ≥ 450 °F.
public struct CycleSummary: Sendable, Equatable {
    public let startedAt: Double
    public let endedAt: Double
    public let peakTempC: Double
    public var durationS: Double { endedAt - startedAt }
    public var counted: Bool { durationS >= 20 && Temperature.cToF(peakTempC) >= 450 }
}

/// Inputs to the Start interlock (§6.9 Start).
public struct StartConditions: Sendable, Equatable {
    public var state: OperatingState?
    public var lastTempC: Double?
    public var batteryPct: Double?
    public var charging: Bool

    public init(state: OperatingState?, lastTempC: Double?, batteryPct: Double?, charging: Bool) {
        self.state = state
        self.lastTempC = lastTempC
        self.batteryPct = batteryPct
        self.charging = charging
    }
}

public enum Interlocks {
    public static let hotChamberF: Double = 480
    public static let minBatteryPct: Double = 12

    /// Throws `.interlock` with a plain reason when Start must be refused.
    public static func checkStart(_ c: StartConditions) throws {
        guard let state = c.state else { throw TerpyError.interlock("device state not read yet") }
        if state.blocksStart { throw TerpyError.interlock("device is \(state) — wait until it's idle") }
        guard let t = c.lastTempC else { throw TerpyError.interlock("no chamber temperature seen yet") }
        if Temperature.cToF(t) > hotChamberF { throw TerpyError.interlock("chamber is still hot (over \(Int(hotChamberF)) °F)") }
        if !c.charging {
            guard let b = c.batteryPct else { throw TerpyError.interlock("battery level unknown") }
            if b < minBatteryPct { throw TerpyError.interlock("battery under \(Int(minBatteryPct)) % — charge first") }
        }
    }

    /// Profile writes: not in a session and chamber ≤ 480 °F.
    public static func checkProfileWrite(state: OperatingState?, lastTempC: Double?) throws {
        if let s = state, s.isHeating { throw TerpyError.interlock("a heat cycle is running") }
        if let t = lastTempC, Temperature.cToF(t) > hotChamberF { throw TerpyError.interlock("chamber is still hot") }
    }

    /// "Restore originals" (N1 S7): the slot-write interlock, and an unknown state or chamber
    /// temperature blocks the write too (the old check read an unknown temperature as 0 °F).
    public static func checkSlotRestore(state: OperatingState?, lastTempC: Double?) throws {
        guard state != nil else { throw TerpyError.interlock("device state not read yet") }
        guard lastTempC != nil else { throw TerpyError.interlock("chamber temperature unknown — wait for a reading") }
        try checkProfileWrite(state: state, lastTempC: lastTempC)
    }
}

/// Pure state machine over telemetry. Feed it samples; it tracks the phase, emits events and
/// decides emergency stops (§7.3). It never sends anything itself — the caller acts on events.
public struct HeatStateMachine: Sendable {
    public struct Config: Sendable, Equatable {
        public var cutoffF: Double = HeatLimits.hardCutoffF
        public var staleAfterS: Double = 4
        /// Extra seconds allowed before "stale" while reads are timing out (link trouble, R7).
        public var linkTroubleExtraS: Double = 4
        public var emergencyMinIntervalS: Double = 3
        public var stopGuardS: Double = 2.5
        public var userMaxF: Double = 590
        public init() {}
    }

    public let config: Config
    public private(set) var phase: HeatPhase = .disconnected
    public private(set) var lastState: OperatingState?
    public private(set) var lastTempC: Double?
    public private(set) var lastTempAt: Double?
    public private(set) var cycleStart: Double?
    public private(set) var peakTempC: Double = -.infinity
    /// The device's own last state, before the stop guard re-labels it. Safety checks use this,
    /// so they never pause while the guard is showing cooldown (N1 S4).
    public private(set) var lastDeviceState: OperatingState?
    private var lastEmergencyAt: Double = -.infinity
    private var stopGuardUntil: Double = -.infinity
    private var reachedThisCycle = false
    /// The previous sample's time; a gap longer than `staleAfterS` is a slow tick (background wake,
    /// BLE stall), not a silent sensor (R7).
    private var lastIngestAt: Double?
    private var staleGraceFrom: Double = -.infinity
    public private(set) var linkTrouble = false

    public init(config: Config = Config()) { self.config = config }

    /// The caller saw consecutive read timeouts (true) or a clean tick (false). While true the
    /// stale-temperature limit is longer; over-temperature and target limits are unchanged.
    public mutating func setLinkTrouble(_ trouble: Bool) { linkTrouble = trouble }

    /// Lets the confirm read (R7) re-evaluate straight after a stale emergency was raised.
    public mutating func resetEmergencyThrottle() { lastEmergencyAt = -.infinity }

    var staleLimitS: Double { config.staleAfterS + (linkTrouble ? config.linkTroubleExtraS : 0) }

    /// Call once a Stop write is acknowledged: heating states show as cooldown for `stopGuardS`.
    /// The cycle itself ends only when the device reports a non-heating state, so a device that
    /// keeps heating after the guard is still the same cycle, not a new device-button one.
    public mutating func noteStopSent(at t: Double) { stopGuardUntil = t + config.stopGuardS }

    /// A Stop was acknowledged and the device has not left its heating states yet.
    public func stopPending(at t: Double) -> Bool {
        t < stopGuardUntil && cycleStart != nil
    }

    public static func phase(for s: OperatingState) -> HeatPhase {
        switch s {
        case .idle, .select: .idle
        case .off: .off
        case .booting: .unknown
        case .sleep: .sleeping
        case .preheat: .preheating
        case .active: .active
        case .fade: .fading
        case .ready: .ready
        case .cooldown: .cooldown
        case .error: .error
        case .unknown: .unknown
        }
    }

    public mutating func ingest(_ s: TelemetrySample) -> [HeatEvent] {
        var events: [HeatEvent] = []
        if let prev = lastIngestAt, s.time.isFinite, s.time - prev > config.staleAfterS { staleGraceFrom = s.time }
        lastIngestAt = s.time

        if let t = s.tempC {
            lastTempC = t
            lastTempAt = s.time
            if cycleStart != nil { peakTempC = max(peakTempC, t) }
        }

        if let deviceState = s.state {
            lastDeviceState = deviceState
            var state = deviceState
            let guarded = deviceState.isHeating && s.time < stopGuardUntil
            if guarded { state = .cooldown }  // stop guard: the UI shows cooldown at once
            lastState = state
            let newPhase = Self.phase(for: state)
            if newPhase != phase {
                let old = phase
                phase = newPhase
                events.append(.phaseChanged(from: old, to: newPhase))
                if (newPhase == .ready || newPhase == .active), !reachedThisCycle, cycleStart != nil {
                    reachedThisCycle = true
                    events.append(.reachedTemperature(at: s.time, tempC: lastTempC ?? .nan))
                }
            }
            // Cycle identity follows the device, not the guard's label.
            if deviceState.isHeating, !guarded, cycleStart == nil {
                cycleStart = s.time
                peakTempC = lastTempC ?? -.infinity
                reachedThisCycle = false
                events.append(.cycleStarted(at: s.time))
                if newPhase == .ready || newPhase == .active {
                    reachedThisCycle = true
                    events.append(.reachedTemperature(at: s.time, tempC: lastTempC ?? .nan))
                }
            }
            if !deviceState.isHeating, let start = cycleStart {
                events.append(.cycleEnded(CycleSummary(startedAt: start, endedAt: s.time, peakTempC: peakTempC)))
                cycleStart = nil
                stopGuardUntil = -.infinity
            }
        }

        if let reason = emergencyReason(at: s.time, sample: s), s.time - lastEmergencyAt >= config.emergencyMinIntervalS {
            lastEmergencyAt = s.time
            events.append(.emergencyStop(reason))
        }
        return events
    }

    private func emergencyReason(at now: Double, sample s: TelemetrySample) -> EmergencyReason? {
        guard let state = lastDeviceState, state.isHeating else { return nil }
        if let t = s.tempC ?? lastTempC, Temperature.cToF(t) >= config.cutoffF { return .overTemperature }
        let limit = staleLimitS
        if let at = lastTempAt { if now - max(at, staleGraceFrom) > limit { return .staleTemperature } }
        else if let start = cycleStart, now - max(start, staleGraceFrom) > limit { return .staleTemperature }
        if let target = s.targetC, Temperature.cToF(target) > min(590, config.userMaxF) + 5 { return .targetAboveLimit }
        return nil
    }
}
