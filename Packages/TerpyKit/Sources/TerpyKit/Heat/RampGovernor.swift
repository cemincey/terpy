import Foundation

/// How the ramp reaches the heater (research 03 §B.6 driver modes).
public enum RampDriverMode: String, Sendable, Codable, Equatable {
    /// Write the running-session target `/p/app/thc/temp` (no flash write).
    case live
    /// Write a delta to the boost-override path `/p/app/tmpo`.
    case boostOffset
    /// Ramping has stopped; the session keeps running on its base target.
    case none
}

/// Per-device "driver memory", persisted by the app between runs.
public struct RampGovernorMemory: Sendable, Codable, Equatable {
    /// Mode to start in next time (`live` until the device proves otherwise).
    public var preferredMode: RampDriverMode
    /// Learned boost-offset caps (°F magnitudes). Start at +15 / −60 and only ever tighten.
    public var boostCapUpF: Double
    public var boostCapDownF: Double
    /// Set after a mid-ramp link loss: slower pacing next time (1.2 s / 3 °F).
    public var safeMode: Bool

    public static let defaultBoostCapUpF: Double = 15
    public static let defaultBoostCapDownF: Double = 60

    public init(preferredMode: RampDriverMode = .live, boostCapUpF: Double = defaultBoostCapUpF,
                boostCapDownF: Double = defaultBoostCapDownF, safeMode: Bool = false) {
        self.preferredMode = preferredMode == .none ? .live : preferredMode
        self.boostCapUpF = RampMath.clampFinite(boostCapUpF, 0, Self.defaultBoostCapUpF, fallback: Self.defaultBoostCapUpF)
        self.boostCapDownF = RampMath.clampFinite(boostCapDownF, 0, Self.defaultBoostCapDownF, fallback: Self.defaultBoostCapDownF)
        self.safeMode = safeMode
    }
}

/// Something the governor decided, for the deep log and the UI.
public enum RampGovernorEvent: Sendable, Equatable {
    case verified(mode: RampDriverMode, requestedF: Double, heaterF: Double)
    case verificationFailed(mode: RampDriverMode, requestedF: Double, heaterF: Double, failures: Int)
    case writeRefused(mode: RampDriverMode, refusals: Int)
    case switchedMode(from: RampDriverMode, to: RampDriverMode)
    case learnedBoostCap(upF: Double, downF: Double)
}

/// The adaptive governor (research 03 §B.6), as a pure state machine.
///
/// - A write "counts" for verification only if it asked the heater to move > 6 °F from the last
///   heater-command reading (`/p/app/htr/tcmd`).
/// - It succeeds if the heater command then moved > 3 °F in the requested direction, or landed
///   within 5 °F of the request. Otherwise, once `verifyAfterS` has passed, it fails.
/// - 2 consecutive failures (or 2 refused writes) in `live` → `boostOffset`; 2 more → `none`.
public struct RampGovernor: Sendable, Equatable {
    public static let countThresholdF: Double = 6
    public static let movedThresholdF: Double = 3
    public static let landedWithinF: Double = 5
    public static let failuresToSwitch = 2

    struct Pending: Sendable, Equatable {
        let requestedF: Double
        let beforeF: Double
        let writtenAtS: Double
    }

    public private(set) var mode: RampDriverMode
    public private(set) var memory: RampGovernorMemory
    public private(set) var failures = 0
    public private(set) var refusals = 0
    public private(set) var lastHeaterCommandF: Double?
    public let verifyAfterS: Double
    var pending: Pending?

    public init(memory: RampGovernorMemory = RampGovernorMemory(), verifyAfterS: Double = 1.5) {
        self.memory = memory
        self.mode = memory.preferredMode
        self.verifyAfterS = RampMath.clampFinite(verifyAfterS, 0.2, 10, fallback: 1.5)
    }

    /// The offset actually sent for a wanted target in boost mode, after learned caps and limits.
    public func boostDelta(desiredF: Double, baseF: Double, limits: ProfileLimits) -> Double {
        let lo = Swift.max(-memory.boostCapDownF, limits.minTempF - baseF)
        let hi = Swift.min(memory.boostCapUpF, limits.rampCeilingF - baseF)
        guard lo <= hi else { return Swift.min(0, hi) }   // base already above ceiling: only go down
        return Swift.min(Swift.max(desiredF - baseF, lo), hi).rounded()
    }

    /// Marks that a write was sent. `requestedF` is the absolute target the heater should aim for
    /// (for boost mode, base + delta).
    public mutating func didSend(requestedF: Double, atS nowS: Double) {
        guard pending == nil, let before = lastHeaterCommandF else { return }
        if abs(requestedF - before) > Self.countThresholdF {
            pending = Pending(requestedF: requestedF, beforeF: before, writtenAtS: nowS)
        }
    }

    /// The device refused a write. Two refusals switch mode like two failures.
    public mutating func didRefuse() -> [RampGovernorEvent] {
        guard mode != .none else { return [] }
        refusals += 1
        var ev: [RampGovernorEvent] = [.writeRefused(mode: mode, refusals: refusals)]
        if refusals >= Self.failuresToSwitch { ev += advanceMode() }
        return ev
    }

    /// Feed every heater-command reading (°F). Returns what happened.
    public mutating func observeHeaterCommand(_ heaterF: Double, atS nowS: Double) -> [RampGovernorEvent] {
        guard heaterF.isFinite else { return [] }
        defer { lastHeaterCommandF = heaterF }
        guard let p = pending, mode != .none else { return [] }
        let wanted = p.requestedF - p.beforeF
        let moved = heaterF - p.beforeF
        let rightWay = (wanted > 0 && moved > Self.movedThresholdF) || (wanted < 0 && moved < -Self.movedThresholdF)
        if rightWay || abs(heaterF - p.requestedF) <= Self.landedWithinF {
            pending = nil
            failures = 0
            refusals = 0
            memory.preferredMode = mode
            return [.verified(mode: mode, requestedF: p.requestedF, heaterF: heaterF)]
        }
        guard nowS - p.writtenAtS >= verifyAfterS else { return [] }
        pending = nil
        failures += 1
        var ev: [RampGovernorEvent] = [.verificationFailed(mode: mode, requestedF: p.requestedF, heaterF: heaterF, failures: failures)]
        if failures >= Self.failuresToSwitch { ev += advanceMode() }
        return ev
    }

    /// Learns tighter caps from a read-back of the boost-offset path.
    public mutating func observeBoostOffsetReadBack(requestedDeltaF: Double, readDeltaF: Double) -> [RampGovernorEvent] {
        guard requestedDeltaF.isFinite, readDeltaF.isFinite else { return [] }
        var changed = false
        if requestedDeltaF > 0, readDeltaF < requestedDeltaF - 0.5 {
            let cap = Swift.max(0, readDeltaF)
            if cap < memory.boostCapUpF { memory.boostCapUpF = cap; changed = true }
        }
        if requestedDeltaF < 0, readDeltaF > requestedDeltaF + 0.5 {
            let cap = Swift.max(0, -readDeltaF)
            if cap < memory.boostCapDownF { memory.boostCapDownF = cap; changed = true }
        }
        return changed ? [.learnedBoostCap(upF: memory.boostCapUpF, downF: memory.boostCapDownF)] : []
    }

    /// Stop ramping for good (e.g. link loss or user cancel).
    public mutating func halt() { mode = .none; pending = nil }

    public mutating func markSafeMode() { memory.safeMode = true }

    mutating func advanceMode() -> [RampGovernorEvent] {
        let from = mode
        switch mode {
        case .live: mode = .boostOffset
        case .boostOffset: mode = .none
        case .none: return []
        }
        failures = 0
        refusals = 0
        pending = nil
        // Neither path proved itself: probe from `live` again next session.
        memory.preferredMode = mode == .boostOffset ? .boostOffset : .live
        return [.switchedMode(from: from, to: mode)]
    }
}
