import Foundation

/// Terpy-side hold clock (R6 F1). Heat-up is not session time: the clock anchors at the moment
/// the state machine reports `reachedTemperature` (Ready/Active) and counts the hold from there.
/// Pure value type: no I/O, no timers, never touches the device.
///
/// Why it exists: the device's `elap` may run from the button press (PROTOCOL_NOTES Q21), which
/// would make `tott − elap` count the heat-up. This clock does not depend on that answer.
/// The hold length is passed in on every call (not stored) so a boost that lengthens the
/// device total extends the countdown.
public struct HoldClock: Sendable, Equatable {
    /// Hold lengths outside this range are clamped (never trust outside values).
    public static let allowedDurationS: ClosedRange<Double> = 1...1800

    public private(set) var startedAt: Double?

    public init() {}

    public static func clampDuration(_ s: Double) -> Double? {
        guard s.isFinite, s > 0 else { return nil }
        return Swift.min(Swift.max(s, allowedDurationS.lowerBound), allowedDurationS.upperBound)
    }

    public var isRunning: Bool { startedAt != nil }

    /// Anchor at `t`. Ignored when already anchored this cycle or `t` is not finite.
    public mutating func start(at t: Double) {
        guard startedAt == nil, t.isFinite else { return }
        startedAt = t
    }

    public mutating func reset() { startedAt = nil }

    /// Seconds held so far (≥ 0, capped at `total`). nil when not anchored or `total` unusable.
    public func elapsed(at t: Double, total: Double) -> Double? {
        guard let s = startedAt, t.isFinite, let d = Self.clampDuration(total) else { return nil }
        return Swift.min(Swift.max(t - s, 0), d)
    }

    /// Whole seconds left (rounded up). nil when not anchored.
    public func remaining(at t: Double, total: Double) -> Int? {
        guard let d = Self.clampDuration(total), let e = elapsed(at: t, total: total) else { return nil }
        return Swift.max(0, Int((d - e).rounded(.up)))
    }

    /// 0…1 fraction of the hold done. nil when not anchored.
    public func progress(at t: Double, total: Double) -> Double? {
        guard let d = Self.clampDuration(total), let e = elapsed(at: t, total: total) else { return nil }
        return Swift.min(Swift.max(e / d, 0), 1)
    }
}
