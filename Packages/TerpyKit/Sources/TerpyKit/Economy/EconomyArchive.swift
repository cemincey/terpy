import Foundation

/// Play-money statistics shown on The House screen, not in Stats (§6.7).
public struct HouseStats: Codable, Sendable, Equatable {
    public var biggestWin: Int = 0
    public var totalWagered: Int = 0
    public var wagersPlaced: Int = 0
    public var capsulePulls: Int = 0
    public var wheelSpins: Int = 0
    public var slotsSpins: Int = 0
    public var scratchCards: Int = 0

    public init() {}

    mutating func noteWin(_ amount: Int) { biggestWin = Swift.max(biggestWin, amount) }
}

/// A result that was decided and booked but may not have been shown yet. The app removes it
/// with `House.acknowledgeReveal(_:)` once the animation finishes; after a kill it replays it.
public enum HouseRevealPayload: Codable, Sendable, Equatable {
    case capsule(CapsuleOutcome)
    case wheel(WheelOutcome)
    case slots(SlotsOutcome)
}

public struct HouseReveal: Codable, Sendable, Equatable, Identifiable {
    /// The RNG draw number that produced it (unique).
    public let id: UInt64
    public let time: Date
    public let payload: HouseRevealPayload
}

/// Everything The House persists, for the app store and the backup (§6.8). Decoding tolerates
/// missing keys (they take their defaults) so later schema versions can add fields.
public struct EconomyArchive: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 1
    public static let historyCap = 200
    public static let revealCap = 20
    public static let keptRevealedCards = 20

    public var schemaVersion: Int = EconomyArchive.currentSchemaVersion
    public var ledger = EconomyLedger()
    public var rng: EconomyRNGState
    public var capsulePity = CapsulePity()
    /// Local day of the last app open (stipend check).
    public var lastOpenDayKey: String?
    public var freePullDayKey: String?
    public var freePullsUsedToday: Int = 0
    /// Free capsule pulls from level rewards, not tied to a day.
    public var freeCapsuleCredits: Int = 0
    public var lastWheelWeekKey: String?
    public var freeScratchCredits: Int = 0
    /// Days whose completed Daily already granted a free card.
    public var freeScratchDayKeys: [String] = []
    public var openWagers: [HouseWager] = []
    /// Settled wagers, oldest first, capped.
    public var wagerHistory: [WagerRecord] = []
    /// Unscratched cards plus the most recent scratched ones.
    public var scratchCards: [ScratchCard] = []
    public var pendingReveals: [HouseReveal] = []
    /// Cosmetics owned through The House (placeholder until the §5.4 collection owns this).
    public var ownedCosmeticIDs: Set<String> = []
    public var stats = HouseStats()

    public init(seed: UInt64) {
        rng = EconomyRNGState(seed: seed)
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, ledger, rng, capsulePity, lastOpenDayKey, freePullDayKey, freePullsUsedToday
        case freeCapsuleCredits, lastWheelWeekKey, freeScratchCredits, freeScratchDayKeys, openWagers
        case wagerHistory, scratchCards, pendingReveals, ownedCosmeticIDs, stats
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rng = try c.decode(EconomyRNGState.self, forKey: .rng)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        ledger = try c.decodeIfPresent(EconomyLedger.self, forKey: .ledger) ?? EconomyLedger()
        capsulePity = try c.decodeIfPresent(CapsulePity.self, forKey: .capsulePity) ?? CapsulePity()
        lastOpenDayKey = try c.decodeIfPresent(String.self, forKey: .lastOpenDayKey)
        freePullDayKey = try c.decodeIfPresent(String.self, forKey: .freePullDayKey)
        freePullsUsedToday = try c.decodeIfPresent(Int.self, forKey: .freePullsUsedToday) ?? 0
        freeCapsuleCredits = try c.decodeIfPresent(Int.self, forKey: .freeCapsuleCredits) ?? 0
        lastWheelWeekKey = try c.decodeIfPresent(String.self, forKey: .lastWheelWeekKey)
        freeScratchCredits = try c.decodeIfPresent(Int.self, forKey: .freeScratchCredits) ?? 0
        freeScratchDayKeys = try c.decodeIfPresent([String].self, forKey: .freeScratchDayKeys) ?? []
        openWagers = try c.decodeIfPresent([HouseWager].self, forKey: .openWagers) ?? []
        wagerHistory = try c.decodeIfPresent([WagerRecord].self, forKey: .wagerHistory) ?? []
        scratchCards = try c.decodeIfPresent([ScratchCard].self, forKey: .scratchCards) ?? []
        pendingReveals = try c.decodeIfPresent([HouseReveal].self, forKey: .pendingReveals) ?? []
        ownedCosmeticIDs = try c.decodeIfPresent(Set<String>.self, forKey: .ownedCosmeticIDs) ?? []
        stats = try c.decodeIfPresent(HouseStats.self, forKey: .stats) ?? HouseStats()
        // Older or newer files are read as far as they go; the version written back is ours.
        schemaVersion = EconomyArchive.currentSchemaVersion
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(ledger, forKey: .ledger)
        try c.encode(rng, forKey: .rng)
        try c.encode(capsulePity, forKey: .capsulePity)
        try c.encodeIfPresent(lastOpenDayKey, forKey: .lastOpenDayKey)
        try c.encodeIfPresent(freePullDayKey, forKey: .freePullDayKey)
        try c.encode(freePullsUsedToday, forKey: .freePullsUsedToday)
        try c.encode(freeCapsuleCredits, forKey: .freeCapsuleCredits)
        try c.encodeIfPresent(lastWheelWeekKey, forKey: .lastWheelWeekKey)
        try c.encode(freeScratchCredits, forKey: .freeScratchCredits)
        try c.encode(freeScratchDayKeys, forKey: .freeScratchDayKeys)
        try c.encode(openWagers, forKey: .openWagers)
        try c.encode(wagerHistory, forKey: .wagerHistory)
        try c.encode(scratchCards, forKey: .scratchCards)
        try c.encode(pendingReveals, forKey: .pendingReveals)
        // Sorted so the backup bytes are stable.
        try c.encode(ownedCosmeticIDs.sorted(), forKey: .ownedCosmeticIDs)
        try c.encode(stats, forKey: .stats)
    }

    /// Stable JSON for the backup.
    public func encodedJSON() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> EconomyArchive {
        try JSONDecoder().decode(EconomyArchive.self, from: data)
    }
}
