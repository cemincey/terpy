import Foundation

/// Where a Stop came from (R7). Recorded with the cycle so a stop that was nobody's intent can be
/// traced. Pure tag: it never changes what is sent.
public enum StopSource: String, Codable, Sendable, CaseIterable {
    case userCard = "user-card"
    case strip
    case faceoff
    case liveActivity = "live-activity"
    /// Terpy's own emergency stop.
    case safety
    /// A Stop tapped while the link was down and replayed on reconnect.
    case queued
    case other

    public var label: String {
        switch self {
        case .userCard: "Heat card"
        case .strip: "Cycle strip"
        case .faceoff: "Faceoff"
        case .liveActivity: "Live Activity / widget"
        case .safety: "Terpy safety stop"
        case .queued: "Queued stop (replayed on reconnect)"
        case .other: "Other"
        }
    }
}

/// Whether a Stop queued while the link was down may still be replayed (R7, early-stop cause 4).
/// Stop never starts anything; this only avoids stopping a cycle the owner began after tapping.
public enum QueuedStopPolicy {
    public static let defaultWindowS: Double = 60
    /// Slack for clock and read jitter when comparing the device's own cycle age.
    public static let ageSlackS: Double = 3

    public enum Decision: Equatable, Sendable {
        case send
        case dropExpired
        case dropNotHeating
        /// A cycle began after the tap (Terpy start, or the device's own age is younger than the tap).
        case dropNewCycle
    }

    /// - Parameters:
    ///   - sinceTapS: seconds between the tap and now.
    ///   - cycleStartedAfterTap: Terpy itself started a cycle after the tap.
    ///   - deviceElapsedS: the device's `elap` (counts from the button press or later, so it is never
    ///     longer than the cycle's real age). Younger than `sinceTapS` means the cycle began after the tap.
    public static func decide(sinceTapS: Double, deviceIsHeating: Bool, cycleStartedAfterTap: Bool,
                              deviceElapsedS: Double?, windowS: Double = defaultWindowS) -> Decision {
        guard sinceTapS.isFinite, sinceTapS >= 0, sinceTapS <= max(1, min(windowS, 300)) else { return .dropExpired }
        guard deviceIsHeating else { return .dropNotHeating }
        if cycleStartedAfterTap { return .dropNewCycle }
        if let e = deviceElapsedS, e.isFinite, e >= 0, e + ageSlackS < sinceTapS { return .dropNewCycle }
        return .send
    }
}
