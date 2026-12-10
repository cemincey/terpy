import Foundation

/// R16: the arithmetic behind nudging a running cycle.
///
/// The device keeps one temperature offset and one time offset on top of the active profile
/// (`/p/app/tmpo`, `/p/app/timo`). A nudge reads the current offset, works out the new one and
/// writes it back. These functions decide the new offset. They never raise a total past the
/// ceiling, never drop it under the floor and never let the offset itself pass its limit.
public enum LiveNudge {
    /// One tap of the temperature buttons (°F).
    public static let tempStepF: Double = 5
    /// One tap of the time buttons (s).
    public static let timeStepS: Double = 10

    /// The new temperature offset in °F.
    /// - Parameters:
    ///   - baseF: the active profile's own temperature.
    ///   - currentOffsetF: the offset the device holds now.
    ///   - deltaF: the change asked for. A non-finite value changes nothing.
    ///   - minF: the lowest total allowed.
    ///   - ceilingF: the highest total allowed (the owner's cap, never above the device limit).
    ///   - maxOffsetF: the largest offset allowed in either direction.
    public static func tempOffsetF(baseF: Double, currentOffsetF: Double, deltaF: Double,
                                   minF: Double, ceilingF: Double, maxOffsetF: Double) -> Double {
        let current = currentOffsetF.isFinite ? currentOffsetF : 0
        guard baseF.isFinite, deltaF.isFinite else { return current }
        // A profile already at or over the ceiling is left where it is by an up-nudge; only a
        // down-nudge moves it.
        if deltaF > 0, baseF + current >= ceilingF { return current }
        let wanted = baseF + current + deltaF
        let total = Swift.min(Swift.max(wanted, minF), Swift.max(minF, ceilingF))
        let limit = Swift.max(0, maxOffsetF)
        return Swift.min(Swift.max(total - baseF, -limit), limit)
    }

    /// The new time offset in seconds, keeping the total inside `minS...maxS`.
    public static func timeOffsetS(baseS: Double, currentOffsetS: Double, deltaS: Double,
                                   minS: Double, maxS: Double) -> Double {
        let current = currentOffsetS.isFinite ? currentOffsetS : 0
        guard baseS.isFinite, deltaS.isFinite else { return current }
        let total = Swift.min(Swift.max(baseS + current + deltaS, minS), Swift.max(minS, maxS))
        return total - baseS
    }
}

/// What a nudge did: the resulting total (°F or seconds) and the offset now on the device.
public struct LiveNudgeOutcome: Sendable, Equatable {
    public let total: Double
    public let offset: Double
    /// The offset before this nudge. Equal to `offset` when the nudge changed nothing (at a limit).
    public let previousOffset: Double
    public init(total: Double, offset: Double, previousOffset: Double = 0) {
        self.total = total
        self.offset = offset
        self.previousOffset = previousOffset
    }

    public var changed: Bool { abs(offset - previousOffset) > 0.05 }
}
