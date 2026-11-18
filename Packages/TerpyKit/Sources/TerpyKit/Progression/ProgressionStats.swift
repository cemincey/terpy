import Foundation

/// Cumulative facts the sticker predicates read. Updated incrementally as events arrive, so stickers
/// never replay the whole history. Nothing here counts dabs, cycles, heat time, session length or
/// consecutive days of use (§7 guardrail): only wins against distinct bots, technique milestones, care and
/// cadence achievements.
public struct ProgressionStats: Codable, Sendable, Equatable {
    /// Bots beaten in a trophy-eligible way (rated, all rounds counted).
    public var beatenBotIDs: Set<String> = []
    /// Counted rounds in a row (across matches) with consistency ≥ 18.
    public var consistencyRun = 0
    public var dailiesCompleted = 0
    public var questsCompleted = 0
    /// Weeks in which all three quests were completed.
    public var boardsCleared = 0
    public var cleansPaid = 0
    /// Paid cleans in a row; a late clean resets it, an early or unpaid-in-window one leaves it alone.
    public var onTimeCleanRun = 0
    public var partsSwappedPaid: Set<String> = []
    public var inspectionsLogged = 0
    public var themesTried: Set<String> = []
    public init() {}

    private enum CodingKeys: String, CodingKey {
        case beatenBotIDs, consistencyRun, dailiesCompleted, questsCompleted, boardsCleared
        case cleansPaid, onTimeCleanRun, partsSwappedPaid, inspectionsLogged, themesTried
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        beatenBotIDs = try c.decodeIfPresent(Set<String>.self, forKey: .beatenBotIDs) ?? []
        consistencyRun = try c.decodeIfPresent(Int.self, forKey: .consistencyRun) ?? 0
        dailiesCompleted = try c.decodeIfPresent(Int.self, forKey: .dailiesCompleted) ?? 0
        questsCompleted = try c.decodeIfPresent(Int.self, forKey: .questsCompleted) ?? 0
        boardsCleared = try c.decodeIfPresent(Int.self, forKey: .boardsCleared) ?? 0
        cleansPaid = try c.decodeIfPresent(Int.self, forKey: .cleansPaid) ?? 0
        onTimeCleanRun = try c.decodeIfPresent(Int.self, forKey: .onTimeCleanRun) ?? 0
        partsSwappedPaid = try c.decodeIfPresent(Set<String>.self, forKey: .partsSwappedPaid) ?? []
        inspectionsLogged = try c.decodeIfPresent(Int.self, forKey: .inspectionsLogged) ?? 0
        themesTried = try c.decodeIfPresent(Set<String>.self, forKey: .themesTried) ?? []
    }

    /// Fold a finished match in (call after quest evaluation, which needs the pre-match `beatenBotIDs`).
    mutating func absorb(_ m: MatchSummary) {
        if m.countsAsBeat, let id = m.botID { beatenBotIDs.insert(id) }
        for r in m.rounds where r.counted {
            consistencyRun = r.consistency >= StickerThresholds.clockworkConsistency ? consistencyRun + 1 : 0
        }
    }

    mutating func absorb(_ e: CareEvent, outcome: CareOutcome, wasLate: Bool) {
        switch e.kind {
        case .clean:
            if outcome.paid { cleansPaid += 1; onTimeCleanRun += 1 } else if wasLate { onTimeCleanRun = 0 }
        case .partSwap:
            if outcome.paid, let p = e.partID { partsSwappedPaid.insert(p) }
        case .inspection:
            inspectionsLogged += 1
        case .qtipRoutine, .other:
            break
        }
    }
}

/// Something that happened, for incremental sticker evaluation.
public enum ProgressionEvent: Sendable, Equatable {
    case match(MatchSummary)
    case care(CareEvent, CareOutcome)
    case dailyCompleted(dayKey: String)
    case questCompleted(id: String)
    case boardCleared(weekKey: String)
    case freezeSpent
    case levelUp(Int)
    /// Cosmetics were added or equipped.
    case collectionChanged
    case themeTried(String)
}
