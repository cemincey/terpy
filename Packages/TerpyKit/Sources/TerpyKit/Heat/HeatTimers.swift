import Foundation

// M4 timers beyond the device cycle (§7.3): a reload countdown between dabs and a session timer
// for multi-dab sessions. Pure; the app ticks them with any monotonic clock. Neither ever starts heat.

/// Optional countdown between dabs ("reload"). Started when a cycle ends; a new cycle cancels it.
public struct ReloadCountdown: Sendable, Equatable {
    public static let allowedRangeS: ClosedRange<Double> = 10...600
    public var durationS: Double
    public private(set) var endsAt: Double?

    public init(durationS: Double = 60) {
        self.durationS = Self.clamp(durationS)
    }

    public static func clamp(_ s: Double) -> Double {
        guard s.isFinite else { return 60 }
        return Swift.min(Swift.max(s, allowedRangeS.lowerBound), allowedRangeS.upperBound)
    }

    public mutating func start(at t: Double) { endsAt = t + durationS }
    public mutating func cancel() { endsAt = nil }

    public func isRunning(at t: Double) -> Bool { endsAt.map { t < $0 } ?? false }

    /// Seconds left (rounded up), nil when not running or finished.
    public func remaining(at t: Double) -> Int? {
        guard let e = endsAt, t < e else { return nil }
        return Int((e - t).rounded(.up))
    }

    /// 0…1 elapsed fraction, for a ring.
    public func progress(at t: Double) -> Double {
        guard let e = endsAt else { return 0 }
        return Swift.min(Swift.max(1 - (e - t) / durationS, 0), 1)
    }
}

/// Multi-dab session timer: begins with the first cycle, counts cycles and counted dabs, and
/// ends on its own after `idleGapS` with no cycle (or when the user ends it).
public struct MultiDabSession: Sendable, Equatable {
    public var idleGapS: Double
    public private(set) var startedAt: Double?
    public private(set) var lastActivityAt: Double?
    public private(set) var cycles = 0
    public private(set) var countedDabs = 0
    public private(set) var cycleRunning = false
    /// R6 F1: time spent at temperature across the session's cycles. Heat-up is excluded; it is
    /// anchored by `noteHoldStarted` (the cycle reached Ready/Active).
    public private(set) var holdAccumulatedS: Double = 0
    private var holdStartedAt: Double?

    public init(idleGapS: Double = 15 * 60) {
        self.idleGapS = Swift.max(60, idleGapS.isFinite ? idleGapS : 900)
    }

    public func isActive(at t: Double) -> Bool {
        guard startedAt != nil, let last = lastActivityAt else { return false }
        return cycleRunning || t - last < idleGapS
    }

    public mutating func noteCycleStarted(at t: Double) {
        if !isActive(at: t) { reset(); startedAt = t }
        cycles += 1
        cycleRunning = true
        lastActivityAt = t
    }

    /// The running cycle reached temperature at `t` (first call per cycle wins).
    public mutating func noteHoldStarted(at t: Double) {
        guard startedAt != nil, cycleRunning, holdStartedAt == nil, t.isFinite else { return }
        holdStartedAt = t
        lastActivityAt = Swift.max(lastActivityAt ?? t, t)
    }

    /// Time at temperature so far, including the running hold. nil when no session.
    public func holdElapsed(at t: Double) -> Double? {
        guard startedAt != nil else { return nil }
        let running = holdStartedAt.map { Swift.max(0, t - $0) } ?? 0
        return holdAccumulatedS + running
    }

    public mutating func noteCycleEnded(at t: Double, counted: Bool) {
        guard startedAt != nil else { return }
        if let h = holdStartedAt { holdAccumulatedS += Swift.max(0, t - h); holdStartedAt = nil }
        cycleRunning = false
        if counted { countedDabs += 1 }
        lastActivityAt = t
    }

    /// Session length so far (to the last activity once idle), nil when no session.
    public func elapsed(at t: Double) -> Double? {
        guard let s = startedAt else { return nil }
        return isActive(at: t) ? t - s : (lastActivityAt ?? s) - s
    }

    public mutating func end() { reset() }

    private mutating func reset() {
        startedAt = nil
        lastActivityAt = nil
        cycles = 0
        countedDabs = 0
        cycleRunning = false
        holdAccumulatedS = 0
        holdStartedAt = nil
    }
}

/// "1:05" / "12:00" / "1:02:03".
public enum DurationText {
    public static func clock(_ seconds: Double) -> String {
        let s = Swift.max(0, Int(seconds.isFinite ? seconds.rounded(.down) : 0))
        let h = s / 3600, m = (s % 3600) / 60, r = s % 60
        func two(_ v: Int) -> String { v < 10 ? "0\(v)" : "\(v)" }
        return h > 0 ? "\(h):\(two(m)):\(two(r))" : "\(m):\(two(r))"
    }
}
