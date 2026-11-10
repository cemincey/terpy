import Foundation

/// Write pacing for ramps (§7.5): at least `minIntervalS` and `minDeltaF` between writes.
/// Floors are 0.6 s and 2 °F no matter what is configured.
public struct RampPacing: Sendable, Equatable, Codable {
    public static let floorIntervalS: Double = 0.6
    public static let floorDeltaF: Double = 2

    public let minIntervalS: Double
    public let minDeltaF: Double

    public init(minIntervalS: Double = 1.5, minDeltaF: Double = 2) {
        self.minIntervalS = Swift.max(minIntervalS.isFinite ? minIntervalS : 1.5, Self.floorIntervalS)
        self.minDeltaF = Swift.max(minDeltaF.isFinite ? minDeltaF : 2, Self.floorDeltaF)
    }

    /// Default per §7.5 (configurable per device).
    public static let standard = RampPacing()
    /// The fastest allowed (puffsn0w's normal mode).
    public static let fastest = RampPacing(minIntervalS: 0.6, minDeltaF: 2)
    /// After a mid-ramp link loss (puffsn0w safe mode).
    public static let safe = RampPacing(minIntervalS: 1.2, minDeltaF: 3)

    /// The slower of two pacings, field by field.
    public func slowest(with other: RampPacing) -> RampPacing {
        RampPacing(minIntervalS: Swift.max(minIntervalS, other.minIntervalS), minDeltaF: Swift.max(minDeltaF, other.minDeltaF))
    }
}

/// Decides whether a new target is worth writing yet.
public struct RampPacer: Sendable, Equatable {
    public let pacing: RampPacing
    public private(set) var lastWriteAtS: Double?
    /// The last target written (or the device's current target, when seeded).
    public private(set) var lastTargetF: Double?

    public init(pacing: RampPacing = .standard, seedTargetF: Double? = nil) {
        self.pacing = pacing
        self.lastTargetF = seedTargetF.flatMap { $0.isFinite ? $0 : nil }
    }

    public func shouldWrite(_ targetF: Double, atS nowS: Double) -> Bool {
        guard targetF.isFinite, nowS.isFinite else { return false }
        if let last = lastTargetF, abs(targetF - last) < pacing.minDeltaF { return false }
        if let t = lastWriteAtS, nowS - t < pacing.minIntervalS - 1e-9 { return false }
        return true
    }

    /// Re-anchors the delta check on what the device is actually aiming for (after a failed
    /// verification), so the same value is re-sent; the interval check is kept.
    public mutating func reanchor(onTargetF targetF: Double) {
        if targetF.isFinite { lastTargetF = targetF }
    }

    public mutating func record(_ targetF: Double, atS nowS: Double) {
        lastTargetF = targetF
        lastWriteAtS = nowS
    }
}
