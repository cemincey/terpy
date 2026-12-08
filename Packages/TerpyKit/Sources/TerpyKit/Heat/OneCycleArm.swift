import Foundation

/// R15 M6 "One-cycle ramp": an arm that applies to exactly one cycle the owner starts, then clears
/// itself. Storing the curve means no library profile is edited and nothing is written to the device
/// until a cycle is already running (§12.1). A Faceoff round can never run it.
public struct OneCycleRampArm: Codable, Sendable, Equatable {
    public var profileID: String
    public var profileName: String
    public var presetID: String?
    public var curve: RampCurve
    public var armedAt: Date
    /// The slot the arm belongs to. A cycle on another slot leaves it waiting.
    public var slot: Int?

    /// A forgotten arm should never surprise the owner a day later.
    public static let maxAgeS: Double = 12 * 3_600

    public init(profileID: String, profileName: String, presetID: String? = nil,
                curve: RampCurve, armedAt: Date = Date(), slot: Int? = nil) {
        self.profileID = profileID
        self.profileName = profileName
        self.presetID = presetID
        self.curve = curve
        self.armedAt = armedAt
        self.slot = slot
    }

    public func isExpired(now: Date = Date()) -> Bool {
        now.timeIntervalSince(armedAt) > Self.maxAgeS
    }
}

/// What a starting cycle should do with an arm.
public enum OneCycleArmDecision: Sendable, Equatable {
    /// Run this curve for this cycle, then clear the arm.
    case run(OneCycleRampArm)
    /// The cycle is a Faceoff round: drop the arm so it can never leak into a round.
    case dropFaceoff
    /// Armed too long ago: drop it rather than fire unexpectedly.
    case dropExpired
    /// The cycle started on another slot: leave the arm waiting.
    case waitForSlot
    case none
}

public enum OneCycleArmPolicy {
    public static func decide(arm: OneCycleRampArm?, now: Date = Date(),
                              isFaceoff: Bool, slot: Int?) -> OneCycleArmDecision {
        guard let arm else { return .none }
        if isFaceoff { return .dropFaceoff }
        if arm.isExpired(now: now) { return .dropExpired }
        if let armedSlot = arm.slot, armedSlot != slot { return .waitForSlot }
        return .run(arm)
    }
}
