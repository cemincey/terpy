import Foundation

/// What a ramp follows: a keyframed curve (seconds) or a MinceWare parametric shape (progress).
public enum RampSource: Sendable, Equatable, Codable {
    case curve(RampCurve)
    case parametric(ParametricRamp)

    /// Clamped, rounded target (°F) at `elapsedS` of a `totalS` cycle. nil for an empty curve.
    public func targetF(elapsedS: Double, totalS: Double, limits: ProfileLimits) -> Double? {
        switch self {
        case .curve(let c):
            guard let v = c.value(at: Swift.max(0, elapsedS.isFinite ? elapsedS : 0)), v.isFinite else { return nil }
            return RampSafety.clamp(v.rounded(), limits: limits)
        case .parametric(let p):
            let progress = totalS > 0 && totalS.isFinite && elapsedS.isFinite ? elapsedS / totalS : 0
            return p.targetF(progress: progress, limits: limits)
        }
    }

    var boosts: [RampBoost] {
        if case .curve(let c) = self { return c.boosts.sorted { $0.atS < $1.atS } }
        return []
    }
}

/// The last-line clamp every ramp write passes through: [minF, min(warn, max, 590)], never ≥ 600.
public enum RampSafety {
    public static func clamp(_ f: Double, limits: ProfileLimits) -> Double {
        guard f.isFinite else { return limits.minTempF }
        let ceiling = Swift.min(limits.rampCeilingF, ProfileLimits.hardCutoffF - 1)
        return Swift.min(Swift.max(f, limits.minTempF), ceiling)
    }
}

// MARK: - Preview schedule

public struct RampScheduledWrite: Sendable, Equatable {
    public let atS: Double
    public let targetF: Double
}

public struct RampScheduledBoost: Sendable, Equatable {
    public let atS: Double
    public let allowed: Bool
}

/// A precomputed write plan for the curve editor's preview and for tests.
public struct RampSchedule: Sendable, Equatable {
    public let writes: [RampScheduledWrite]
    public let boosts: [RampScheduledBoost]
}

// MARK: - Live engine

/// Configuration for one ramp run.
public struct RampEngineConfig: Sendable, Equatable {
    public var pacing: RampPacing
    /// The device's boost delta (°F) if known. Unknown → scheduled boosts are skipped (safe default).
    public var deviceBoostDeltaF: Double?
    public var verifyAfterS: Double
    public var maxLogEntries: Int

    public init(pacing: RampPacing = .standard, deviceBoostDeltaF: Double? = nil, verifyAfterS: Double = 1.5,
                maxLogEntries: Int = 3000) {
        self.pacing = pacing
        self.deviceBoostDeltaF = deviceBoostDeltaF
        self.verifyAfterS = verifyAfterS
        self.maxLogEntries = Swift.max(10, maxLogEntries)
    }
}

/// One observation of a running (or not running) device, fed every read-loop tick.
public struct RampTickInput: Sendable, Equatable {
    /// Seconds since the cycle went active, and the cycle length (already converted from the
    /// learned unit by the caller).
    public var elapsedS: Double
    public var totalS: Double
    /// Monotonic clock in seconds (any origin).
    public var nowS: Double
    /// True only in preheat / active / ready / fade.
    public var isHeating: Bool
    /// The session target the cycle started with (°F). Captured once as the ramp's base.
    public var sessionTargetF: Double?
    /// Latest `/p/app/htr/tcmd` reading (°F), if one was taken since the last tick.
    public var heaterCommandF: Double?

    public init(elapsedS: Double, totalS: Double, nowS: Double, isHeating: Bool,
                sessionTargetF: Double? = nil, heaterCommandF: Double? = nil) {
        self.elapsedS = elapsedS
        self.totalS = totalS
        self.nowS = nowS
        self.isHeating = isHeating
        self.sessionTargetF = sessionTargetF
        self.heaterCommandF = heaterCommandF
    }
}

/// What the engine asks the device layer to do. There is deliberately no "start heat" action:
/// a ramp only ever adjusts a cycle the user already started (§12.1).
public enum RampAction: Sendable, Equatable {
    /// Write `/p/app/thc/temp` (running session only, no flash write).
    case writeLiveTarget(Double)
    /// Write `/p/app/tmpo` with this delta (°F).
    case writeBoostOffset(Double)
    /// Device boost (`/p/app/mc` ← 9). Only emitted while heating and when target + delta ≤ warn.
    case requestBoost
}

public enum RampStopReason: String, Sendable, Equatable {
    case verificationFailed, linkLost, cancelled, noTarget
}

public enum RampStatus: Sendable, Equatable {
    case waitingForCycle
    case running(RampDriverMode)
    case finished
    case stopped(RampStopReason)

    public var isTerminal: Bool {
        switch self {
        case .finished, .stopped: return true
        default: return false
        }
    }
}

public struct RampLogEntry: Sendable, Equatable {
    public let atS: Double
    public let message: String
}

/// Turns a curve or parametric shape into clamped, rate-limited writes for a running cycle, with
/// the adaptive governor choosing the live-target or boost-offset path.
///
/// Usage: call `tick(_:)` every read-loop tick; perform the returned actions; report each with
/// `didPerform(_:accepted:atS:)`. On disconnect call `linkLost(atS:)`. Persist `memory` afterwards.
/// `step(_:sink:)` does all of that against a `RampSink`.
public struct RampEngine: Sendable, Equatable {
    public let source: RampSource
    public let limits: ProfileLimits
    public let config: RampEngineConfig
    public private(set) var status: RampStatus = .waitingForCycle
    public private(set) var governor: RampGovernor
    public private(set) var pacer: RampPacer
    public private(set) var baseTargetF: Double?
    public private(set) var log: [RampLogEntry] = []
    public private(set) var events: [RampGovernorEvent] = []
    /// Non-zero once a boost offset has been sent; cleared back to 0 when the ramp ends.
    public private(set) var activeBoostOffsetF: Double = 0
    var firedBoosts: Set<Int> = []
    /// Clean-up actions (clearing the boost offset) not yet handed out; drained by the next
    /// `tick`, `cancel` or `step`, even after the ramp has ended.
    var outbox: [RampAction] = []

    public init(source: RampSource, limits: ProfileLimits = .default, config: RampEngineConfig = RampEngineConfig(),
                memory: RampGovernorMemory = RampGovernorMemory()) {
        self.source = source
        self.limits = limits
        self.config = config
        let pacing = memory.safeMode ? config.pacing.slowest(with: .safe) : config.pacing
        self.pacer = RampPacer(pacing: pacing)
        self.governor = RampGovernor(memory: memory, verifyAfterS: config.verifyAfterS)
    }

    public var memory: RampGovernorMemory { governor.memory }
    public var mode: RampDriverMode { governor.mode }

    // MARK: Preview

    /// Simulates a whole cycle at `stepS` resolution with this engine's pacing and limits.
    /// `startTargetF` seeds the pacer (the device's current target); nil means "write at t = 0".
    public static func schedule(_ source: RampSource, durationS: Double, limits: ProfileLimits = .default,
                                config: RampEngineConfig = RampEngineConfig(), startTargetF: Double? = nil,
                                stepS: Double = 0.1) -> RampSchedule {
        let step = Swift.max(stepS.isFinite ? stepS : 0.1, 0.01)
        let dur = Swift.max(0, durationS.isFinite ? durationS : 0)
        var pacer = RampPacer(pacing: config.pacing, seedTargetF: startTargetF)
        var writes: [RampScheduledWrite] = []
        var lastTarget = startTargetF
        let n = Int((dur / step).rounded(.down))
        for i in 0...n {
            let t = Double(i) * step
            guard let target = source.targetF(elapsedS: t, totalS: dur, limits: limits) else { break }
            if pacer.shouldWrite(target, atS: t) {
                pacer.record(target, atS: t)
                writes.append(RampScheduledWrite(atS: t, targetF: target))
                lastTarget = target
            }
        }
        let boosts = source.boosts.filter { $0.atS <= dur }.map { b -> RampScheduledBoost in
            let at = writes.last(where: { $0.atS <= b.atS })?.targetF ?? lastTarget ?? source.targetF(elapsedS: b.atS, totalS: dur, limits: limits)
            return RampScheduledBoost(atS: b.atS, allowed: boostAllowed(currentF: at, config: config, limits: limits))
        }
        return RampSchedule(writes: writes, boosts: boosts)
    }

    static func boostAllowed(currentF: Double?, config: RampEngineConfig, limits: ProfileLimits) -> Bool {
        guard let cur = currentF, cur.isFinite, let d = config.deviceBoostDeltaF, d.isFinite, d > 0 else { return false }
        return cur + d <= limits.warnTempF
    }

    // MARK: Live

    public mutating func tick(_ input: RampTickInput) -> [RampAction] {
        if status.isTerminal { return drainOutbox() }
        guard input.isHeating else {
            // Never start anything. If we were running, the cycle ended on its own.
            if case .running = status { return finish(.finished, at: input.nowS, note: "cycle ended") }
            return []
        }
        if status == .waitingForCycle {
            let base = input.sessionTargetF.flatMap { $0.isFinite ? $0 : nil }
                ?? source.targetF(elapsedS: 0, totalS: input.totalS, limits: limits)
            guard let b = base else { return finish(.stopped(.noTarget), at: input.nowS, note: "no target") }
            baseTargetF = b
            pacer = RampPacer(pacing: pacer.pacing, seedTargetF: b)
            status = .running(governor.mode)
            note(input.nowS, "ramp start base=\(Int(b))F mode=\(governor.mode.rawValue)")
        }
        var actions: [RampAction] = []

        if let hc = input.heaterCommandF {
            let ev = governor.observeHeaterCommand(hc, atS: input.nowS)
            record(ev, at: input.nowS)
            if let a = reactToMode(at: input.nowS) { return a }
            if ev.contains(where: { if case .verificationFailed = $0 { return true }; return false }) {
                pacer.reanchor(onTargetF: hc)   // re-send instead of waiting for the curve to move
            }
        }

        guard let desired = source.targetF(elapsedS: input.elapsedS, totalS: input.totalS, limits: limits),
              let base = baseTargetF else { return actions }

        switch governor.mode {
        case .live:
            if pacer.shouldWrite(desired, atS: input.nowS) {
                pacer.record(desired, atS: input.nowS)
                governor.didSend(requestedF: desired, atS: input.nowS)
                actions.append(.writeLiveTarget(RampSafety.clamp(desired, limits: limits)))
                note(input.nowS, "live \(Int(desired))F")
            }
        case .boostOffset:
            let delta = governor.boostDelta(desiredF: desired, baseF: base, limits: limits)
            let effective = RampSafety.clamp(base + delta, limits: limits)
            if pacer.shouldWrite(effective, atS: input.nowS) {
                pacer.record(effective, atS: input.nowS)
                governor.didSend(requestedF: effective, atS: input.nowS)
                activeBoostOffsetF = delta
                actions.append(.writeBoostOffset(delta))
                note(input.nowS, "offset \(Int(delta))F (→\(Int(effective))F)")
            }
        case .none:
            break
        }

        // Scheduled device boosts.
        for (i, b) in source.boosts.enumerated() where !firedBoosts.contains(i) && input.elapsedS >= b.atS {
            firedBoosts.insert(i)
            if input.elapsedS - b.atS > Self.boostLateToleranceS {
                note(input.nowS, "boost @\(Int(b.atS))s missed (ramp joined late)")
                continue
            }
            let current = pacer.lastTargetF ?? desired
            if Self.boostAllowed(currentF: current, config: config, limits: limits) {
                actions.append(.requestBoost)
                note(input.nowS, "boost @\(Int(b.atS))s")
            } else {
                note(input.nowS, "boost @\(Int(b.atS))s skipped (unknown delta or above warn)")
            }
        }
        return actions
    }

    /// Report the result of an action from `tick`.
    public mutating func didPerform(_ action: RampAction, accepted: Bool, atS nowS: Double) {
        guard !accepted else { return }
        switch action {
        case .writeLiveTarget, .writeBoostOffset:
            let ev = governor.didRefuse()
            record(ev, at: nowS)
            _ = reactToMode(at: nowS)
        case .requestBoost:
            note(nowS, "boost refused")
        }
    }

    /// Feed a read-back of `/p/app/tmpo` after an offset write to learn tighter caps.
    public mutating func observeBoostOffsetReadBack(requestedDeltaF: Double, readDeltaF: Double, atS nowS: Double) {
        record(governor.observeBoostOffsetReadBack(requestedDeltaF: requestedDeltaF, readDeltaF: readDeltaF), at: nowS)
    }

    /// Bluetooth dropped: stop ramping ("ramp interrupted"); the device finishes its base cycle.
    /// Pacing is slower on the next run for this device.
    public mutating func linkLost(atS nowS: Double) {
        guard !status.isTerminal else { return }
        governor.markSafeMode()
        governor.halt()
        activeBoostOffsetF = 0   // cannot clear it now; the cycle ends on its own
        status = .stopped(.linkLost)
        note(nowS, "ramp interrupted (link lost)")
    }

    /// User cancelled the ramp; the session keeps going. Returns the clean-up actions to perform.
    public mutating func cancel(atS nowS: Double) -> [RampAction] {
        guard !status.isTerminal else { return [] }
        return finish(.stopped(.cancelled), at: nowS, note: "cancelled")
    }

    mutating func reactToMode(at nowS: Double) -> [RampAction]? {
        switch governor.mode {
        case .none:
            return finish(.stopped(.verificationFailed), at: nowS, note: "ramping stopped; session continues")
        case let m:
            if case .running(let cur) = status, cur != m {
                status = .running(m)
                // Re-seed so the new path writes promptly on the next tick.
                pacer = RampPacer(pacing: pacer.pacing, seedTargetF: m == .boostOffset ? baseTargetF : pacer.lastTargetF)
            }
            return nil
        }
    }

    /// A scheduled boost more than this late (s) is skipped rather than fired.
    public static let boostLateToleranceS: Double = 3

    mutating func finish(_ s: RampStatus, at nowS: Double, note msg: String) -> [RampAction] {
        governor.halt()
        status = s
        note(nowS, msg)
        if activeBoostOffsetF != 0 {
            activeBoostOffsetF = 0
            outbox.append(.writeBoostOffset(0))
        }
        return drainOutbox()
    }

    /// Hands out pending clean-up actions (perform them; results need not be reported).
    public mutating func drainOutbox() -> [RampAction] {
        defer { outbox.removeAll() }
        return outbox
    }

    mutating func record(_ ev: [RampGovernorEvent], at nowS: Double) {
        for e in ev {
            events.append(e)
            note(nowS, "governor \(e)")
        }
        if events.count > config.maxLogEntries { events.removeFirst(events.count - config.maxLogEntries) }
    }

    mutating func note(_ atS: Double, _ msg: String) {
        log.append(RampLogEntry(atS: atS, message: msg))
        if log.count > config.maxLogEntries { log.removeFirst(log.count - config.maxLogEntries) }
    }
}

// MARK: - Device adapter

/// The device side of a running ramp. M5 integration adapts the protocol session to this.
/// Temperatures are °F; the adapter converts to the detected °C format and clamps again.
public protocol RampSink: Sendable {
    func writeLiveTarget(_ tempF: Double) async throws
    func writeBoostOffset(_ deltaF: Double) async throws
    func requestBoost() async throws
}

extension RampEngine {
    /// One tick against a sink: compute actions, perform them, report results. Returns the actions.
    @discardableResult
    public mutating func step(_ input: RampTickInput, sink: some RampSink) async -> [RampAction] {
        let actions = tick(input)
        for a in actions {
            var ok = true
            do {
                switch a {
                case .writeLiveTarget(let f): try await sink.writeLiveTarget(RampSafety.clamp(f, limits: limits))
                case .writeBoostOffset(let d): try await sink.writeBoostOffset(d)
                case .requestBoost: try await sink.requestBoost()
                }
            } catch { ok = false }
            didPerform(a, accepted: ok, atS: input.nowS)
        }
        let cleanup = drainOutbox()   // e.g. a refusal just stopped the ramp
        for a in cleanup {
            if case .writeBoostOffset(let d) = a { try? await sink.writeBoostOffset(d) }
        }
        return actions + cleanup
    }
}
