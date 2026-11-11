import Foundation

// M4: pure heat-control rules the app's Heat/Home screens use (§6.9 Start/Stop/Boost, §7.3).
// None of this sends anything. Start still goes only through `DeviceSession.startHeatCycle`,
// which needs a `UserHeatRequest` (§12.1).

/// Plain-language reasons why Start or Boost is unavailable, shown before the user taps.
public enum HeatControlRules {
    /// The ~700 ms hold that arms Start (both reference apps, §7.3).
    public static let holdToStartS: Double = 0.7
    /// Default "warn above" cap (§7.10). Boost may not take the target past it (§6.9).
    public static let defaultWarnLimitF: Double = 560

    /// nil when Start may be sent; otherwise a short reason with a next step.
    /// Mirrors `Interlocks.checkStart` (the session re-checks on send).
    public static func startBlockReason(_ c: StartConditions) -> String? {
        guard let state = c.state else { return "Waiting for the device's state…" }
        switch state {
        case .cooldown: return "Cooling down. Start unlocks when the cycle ends."
        case .error: return "The device reports an error. Check it, then try again."
        case .off: return "The device is off. Press its button to wake it."
        case .booting: return "The device is starting up…"
        case .unknown(let raw): return "Unknown device state (\(raw)). Terpy won't start heat until it's idle."
        default:
            if state.isHeating { return "A cycle is already running." }
        }
        guard let t = c.lastTempC else { return "Waiting for a chamber temperature…" }
        if Temperature.cToF(t) > Interlocks.hotChamberF {
            return "Chamber is still hot (over \(Int(Interlocks.hotChamberF)) °F). Let it cool a moment."
        }
        if !c.charging {
            guard let b = c.batteryPct else { return "Reading the battery…" }
            if b < Interlocks.minBatteryPct { return "Battery under \(Int(Interlocks.minBatteryPct)) %. Charge it first." }
        }
        return nil
    }

    /// Boost is allowed only while heating and only if target + the slot's boost delta stays at or
    /// under the warn limit (§6.9). `boostDeltaF` nil = unknown (the session reads it on send).
    public static func boostBlockReason(state: OperatingState?, targetF: Double?, boostDeltaF: Double?,
                                        warnLimitF: Double = defaultWarnLimitF) -> String? {
        guard let state, state.isHeating else { return "Boost works only while heating." }
        if let targetF, let boostDeltaF, targetF.isFinite, boostDeltaF.isFinite,
           targetF + boostDeltaF > warnLimitF {
            return "Boost would reach \(Int((targetF + boostDeltaF).rounded())) °F, over your \(Int(warnLimitF)) °F warn limit."
        }
        return nil
    }
}

/// Hold-to-start gate: Start arms only after the press has lasted `requiredS` (§7.3).
/// The view drives it with press/release and a display tick; it fires at most once per press.
public struct HoldToStartGate: Sendable, Equatable {
    public let requiredS: Double
    public private(set) var pressedAt: Double?
    public private(set) var fired = false

    public init(requiredS: Double = HeatControlRules.holdToStartS) {
        self.requiredS = Swift.max(0.1, requiredS)
    }

    public mutating func press(at t: Double) {
        pressedAt = t
        fired = false
    }

    /// Release cancels a press that hasn't fired. Returns true only if this release completes the hold.
    @discardableResult
    public mutating func release(at t: Double) -> Bool {
        defer { pressedAt = nil }
        return tick(at: t)
    }

    /// True exactly once, when the hold first reaches `requiredS`.
    public mutating func tick(at t: Double) -> Bool {
        guard let p = pressedAt, !fired, t - p + 1e-9 >= requiredS else { return false }
        fired = true
        return true
    }

    public func progress(at t: Double) -> Double {
        guard let p = pressedAt else { return fired ? 1 : 0 }
        return Swift.min(Swift.max((t - p) / requiredS, 0), 1)
    }
}

/// Optimistic UI for Start/Stop (§6.9 "optimistic UI, revert if refused"). The view shows the
/// expected phase at once; telemetry confirms it, or a refusal / timeout reverts it.
public struct OptimisticHeat: Sendable, Equatable {
    public enum Intent: String, Sendable, Equatable { case start, stop }

    public enum Resolution: Sendable, Equatable {
        case none
        case confirmed(Intent)
        /// Not confirmed: show the real state again and tell the user.
        case reverted(Intent, reason: String)
    }

    public struct Pending: Sendable, Equatable {
        public let intent: Intent
        public let sentAt: Double
    }

    public var startConfirmTimeoutS: Double = 4
    public var stopConfirmTimeoutS: Double = 4
    public private(set) var pending: Pending?

    public init() {}

    public mutating func begin(_ intent: Intent, at t: Double) { pending = Pending(intent: intent, sentAt: t) }

    /// The command itself failed (interlock, timeout, refused): revert now.
    public mutating func refused(reason: String) -> Resolution {
        guard let p = pending else { return .none }
        pending = nil
        return .reverted(p.intent, reason: reason)
    }

    /// Feed each telemetry tick. Start is confirmed by a heating state, Stop by a non-heating one.
    public mutating func observe(state: OperatingState?, at t: Double) -> Resolution {
        guard let p = pending else { return .none }
        if let state {
            switch p.intent {
            case .start where state.isHeating: pending = nil; return .confirmed(.start)
            case .stop where !state.isHeating: pending = nil; return .confirmed(.stop)
            default: break
            }
        }
        let limit = p.intent == .start ? startConfirmTimeoutS : stopConfirmTimeoutS
        if t - p.sentAt >= limit {
            pending = nil
            return .reverted(p.intent, reason: p.intent == .start
                             ? "The device didn't start heating. Check it's awake, then try again."
                             : "The device is still heating. Press the device button to stop.")
        }
        return .none
    }

    /// What the dial shows while a command is pending.
    public func displayPhase(actual: DashboardState.Phase) -> DashboardState.Phase {
        guard let p = pending else { return actual }
        switch p.intent {
        case .start: return actual == .idle ? .preheat : actual
        case .stop: return actual == .idle ? .idle : .cooldown
        }
    }
}
