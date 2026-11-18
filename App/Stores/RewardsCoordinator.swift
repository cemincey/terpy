import Foundation
import Observation
import TerpyKit

/// Everything one finished match, care entry or app open paid out, for the result screen and toasts.
/// Built after the outcome is already written to Progression and the ledger (§6.1 rule 5), so a screen
/// only animates what is booked. Nothing here is keyed to heat, dabs or time of use (§7).
struct RewardsSummary: Equatable, Sendable {
    enum Source: String, Sendable { case match, care, appOpen }

    /// Strictly increasing; lets a screen tell a new summary from the one it already showed.
    var serial: Int
    var source: Source
    var matchID: String?
    var xpGained = 0
    /// Terps earned (match, Daily, quests, care, level-ups, rank-up). Wager winnings are in `wager`.
    var terpsGained = 0
    var levelUps: [Int] = []
    /// One row per level reached, with the Terps and free capsules filled in (both 0 while the House is off).
    var levelRewards: [LevelReward] = []
    var newStickers: [String] = []
    var completedQuests: [String] = []
    var boardCleared = false
    var dailyCompleted = false
    var dailyReplay = false
    /// The day's three paid matches were already used: no match XP or match Terps (the screen says so).
    var limitReached = false
    var limitNote: String?
    var personalBests = 0
    /// Cosmetics that joined the collection (level rewards, trophies, stickers).
    var newCosmeticIDs: [String] = []
    /// Set when this match took the owner up a Terp Rank (+100 Terps).
    var rankUp: TerpRank?
    var capsulesGranted = 0
    var freeScratchCardGranted = false
    var careOutcome: CareOutcome?
    /// Stipend paid at app open (0 = none).
    var stipend = 0
    /// The settled wager for this match, if one was open.
    var wager: WagerRecord?
    var houseEnabled: Bool

    /// Something worth showing.
    var hasContent: Bool {
        xpGained > 0 || terpsGained > 0 || !levelUps.isEmpty || !newStickers.isEmpty || !completedQuests.isEmpty
            || dailyCompleted || !newCosmeticIDs.isEmpty || rankUp != nil || stipend > 0 || wager != nil
    }
}

/// Wires the two stores together (N4 Progression and N5 The House) at the three moments rewards happen:
/// a match ends, a care entry is logged, and the app opens.
///
/// One rule for all of it: the first three matches of a local day pay (XP and Terps), counted once in
/// `ProgressionArchive.dayLedger`; solo heat cycles pay nothing; nothing pays for use. With the House
/// master switch off, XP, stickers and level cosmetics keep working and Terps stop.
@MainActor
@Observable
final class RewardsCoordinator {
    enum AbandonReason: Sendable {
        /// The owner left the match: a wager stake is forfeit.
        case quit
        /// The app abandoned the match after a link loss: stakes return.
        case linkLoss
    }

    /// Rounds on a target at or below this ran on a Flavor-band profile (Flavor 455, Rosin 470, Low and Slow 430).
    static let flavorBandMaxF = 480.0

    private let model: AppModel
    /// The most recent payout. The result screen reads it, then calls `clearLastRewards()`.
    private(set) var lastRewards: RewardsSummary?
    @ObservationIgnored private var serial = 0

    init(model: AppModel) { self.model = model }

    private var progression: ProgressionStore { ProgressionHub.store(for: model) }
    private var economy: EconomyStore { EconomyHub.store(for: model) }

    func clearLastRewards() { lastRewards = nil }

    // MARK: Level table

    /// The level's reward row with the N5 fields filled: Terps (50) every level and one free capsule every
    /// 5th level, from `Economy.json`. Both 0 while the House is off.
    func levelReward(forLevel level: Int) -> LevelReward {
        var r = LevelCurve.reward(forLevel: level, catalog: progression.catalog)
        guard economy.houseEnabled else { return r }
        let line = EconomyEarn.levelUp(to: level, config: economy.config.earn)
        r.coins = line.terps
        r.capsules = line.capsules
        return r
    }

    /// Rows 1...50 for the reward track.
    func levelRewardTable() -> [LevelReward] {
        (1...LevelCurve.maxLevel).map { levelReward(forLevel: $0) }
    }

    // MARK: Wager helpers

    /// Ghost races and Keep-it-close matches can't be wagered on (§6.3).
    func wagerContext(for match: FaceoffMatch) -> WagerMatchContext {
        WagerMatchContext(isGhost: match.config.mode == .ghost, keepItClose: match.config.keepItClose)
    }

    // MARK: App open

    /// Call at every foreground: rolls the day, week and streak, pays the first-open-of-the-day stipend, and
    /// returns stranded wagers (a match can't resume after a relaunch). Idempotent within a local day.
    func appOpened() {
        let pr = progression.appOpened()
        let entry = economy.appOpened()
        var active: String?
        if let f = FaceoffHub.existing, f.match != nil { active = f.matchID }
        for w in economy.openWagers where w.matchID != active {
            // Killed mid-match counts as leaving (stake forfeit), unless the app had already ended it on a link loss.
            if economy.wasLinkLossAbandoned(matchID: w.matchID) {
                economy.refundWager(matchID: w.matchID)
            } else {
                economy.forfeitWager(matchID: w.matchID)
            }
        }
        var s = summary(from: pr, source: .appOpen, matchID: nil)
        s.stipend = Swift.max(0, entry?.amount ?? 0)
        publish(s, onlyIfContent: true)
    }

    // MARK: Match end

    /// A match finished (called from `FaceoffStore.finishMatch`, after rating and trophies are written and
    /// before the result screen shows). Pays XP and Terps, settles an open wager, and publishes `lastRewards`.
    /// `roundTargetsF` maps round number to that round's target temperature, for the Flavor-band quests.
    func matchFinished(_ match: FaceoffMatch, matchID: String, endedAt: Date, ratingBefore: Double,
                       rankBefore: TerpRank, rankAfter: TerpRank, roundTargetsF: [Int: Double]) {
        let flavorRounds = Set(roundTargetsF.filter { $0.value <= Self.flavorBandMaxF }.keys)
        guard let ms = MatchSummary(match: match, id: matchID, endedAt: endedAt, playerRatingBefore: ratingBefore,
                                    flavorBandRounds: flavorRounds) else { return }
        let capsulesBefore = economy.house.archive.freeCapsuleCredits
        let scratchBefore = economy.freeScratchCredits
        let pr = progression.applyMatch(ms)
        var s = summary(from: pr, source: .match, matchID: matchID)

        // Terps, under the same paid-match count Progression just used.
        let earn = economy.config.earn
        var lines: [EarnLine] = []
        if pr.matchPaid {
            let input = MatchEarnInput(matchID: matchID, averageCountedRipScore: ms.techniqueAverage,
                                       result: ms.result, isGhost: ms.isGhost,
                                       matchNumberToday: progression.archive.dayLedger.matchesCounted)
            lines += EconomyEarn.match(input, config: earn)
        }
        var posted = post(lines + questLines(pr) + levelLines(pr))

        if pr.dailyCompleted, let result = economy.dailyCompleted(streak: progression.archive.streak.current,
                                                                  dayKey: progression.dayKey),
           result.isPosted, let entry = result.entry {
            posted += entry.amount
        }
        let order = TerpRank.allCases
        // Rank-up Terps are for real matches into the real wallet, never a Demo match.
        if !model.device.isDemo, let a = order.firstIndex(of: rankBefore), let b = order.firstIndex(of: rankAfter), b > a {
            s.rankUp = rankAfter
            posted += post([EconomyEarn.rankUp(to: rankAfter.rawValue, config: earn)])
        }
        s.terpsGained = posted
        s.capsulesGranted = Swift.max(0, economy.house.archive.freeCapsuleCredits - capsulesBefore)
        s.freeScratchCardGranted = economy.freeScratchCredits > scratchBefore

        // Wager: decided and written to the ledger now, before the result screen animates anything.
        s.wager = settleWager(for: match, matchID: matchID)
        publish(s, onlyIfContent: false)
    }

    /// The owner left (`.quit`, stake forfeit) or the link was lost for good (`.linkLoss`, stake refunded).
    /// No-op when the match has no open wager.
    func matchAbandoned(matchID: String, reason: AbandonReason) {
        switch reason {
        case .quit: economy.forfeitWager(matchID: matchID)
        case .linkLoss:
            guard economy.openWager(matchID: matchID) != nil else { return }
            economy.markLinkLossAbandoned(matchID: matchID)
            economy.refundWager(matchID: matchID)
        }
    }

    // MARK: Care

    /// A care entry was logged (called from `CareStore.log`). `dueDate` is the cleaning reminder's due date in
    /// force when it was logged. Pays under the care rule only (§5.1): on time, once per 7 days for cleans,
    /// once per part per interval for swaps, nothing for the Q-tip routine or inspections.
    func careLogged(_ entry: MaintenanceLogEntry, dueDate: Date?) {
        let capsulesBefore = economy.house.archive.freeCapsuleCredits
        let event = CareEvent(entry: entry, dueDate: dueDate)
        let pr = progression.applyCare(event)
        var s = summary(from: pr, source: .care, matchID: nil)
        var lines: [EarnLine] = []
        if let care = EconomyEarn.careTask(taskReference: entry.id, careTaskPaid: pr.careOutcome?.paid ?? false,
                                           config: economy.config.earn) {
            lines.append(care)
        }
        s.terpsGained = post(lines + questLines(pr) + levelLines(pr))
        s.capsulesGranted = Swift.max(0, economy.house.archive.freeCapsuleCredits - capsulesBefore)
        publish(s, onlyIfContent: true)
    }

    // MARK: Private

    private func summary(from pr: ProgressionResult, source: RewardsSummary.Source, matchID: String?) -> RewardsSummary {
        var s = RewardsSummary(serial: 0, source: source, matchID: matchID, houseEnabled: economy.houseEnabled)
        s.xpGained = pr.xpGained
        s.levelUps = pr.levelsGained
        s.levelRewards = pr.levelsGained.map { levelReward(forLevel: $0) }
        s.newStickers = pr.newStickers
        s.completedQuests = pr.completedQuests
        s.boardCleared = pr.boardCleared
        s.dailyCompleted = pr.dailyCompleted
        s.dailyReplay = pr.dailyReplay
        s.limitReached = source == .match && !pr.matchPaid
        s.limitNote = pr.matchLimitNote
        s.personalBests = pr.personalBests
        s.newCosmeticIDs = pr.newCosmetics
        s.careOutcome = pr.careOutcome
        return s
    }

    /// Settle this match's open wager as played: a round that failed the quality gate counts as lost, a prop
    /// bet reads the best counted score and every round's ease-off warnings. nil when no wager was open.
    private func settleWager(for match: FaceoffMatch, matchID: String) -> WagerRecord? {
        guard economy.openWager(matchID: matchID) != nil else { return nil }
        let rounds: [WagerRoundOutcome] = match.rounds.map { r in
            guard r.playerCounted else { return .gateFailed }
            switch r.winner {
            case .player: return .won
            case .opponent: return .lost
            case .draw: return .drawn
            }
        }
        let best: Double? = match.rounds.filter(\.playerCounted).map(\.playerScore).max()
        let easeOff: Int = match.rounds.map { $0.player.hardPullCount }.reduce(0, +)
        let input = WagerSettlementInput(end: .completed, rounds: rounds, bestCountedRoundScore: best,
                                         easeOffWarnings: easeOff)
        _ = try? economy.settleWager(matchID: matchID, input)
        return economy.wagerRecord(matchID: matchID)
    }

    private func questLines(_ pr: ProgressionResult) -> [EarnLine] {
        let week = progression.archive.quests.weekKey
        return pr.completedQuests.map { EconomyEarn.weeklyQuest(questID: $0, weekKey: week, config: economy.config.earn) }
    }

    private func levelLines(_ pr: ProgressionResult) -> [EarnLine] {
        pr.levelsGained.map { EconomyEarn.levelUp(to: $0, config: economy.config.earn) }
    }

    /// Post lines and total the Terps that were new (a reference already in the ledger adds nothing).
    private func post(_ lines: [EarnLine]) -> Int {
        economy.credit(lines).compactMap { $0.isPosted ? $0.entry?.amount : nil }.reduce(0, +)
    }

    private func publish(_ summary: RewardsSummary, onlyIfContent: Bool) {
        guard !onlyIfContent || summary.hasContent else { return }
        var s = summary
        serial += 1
        s.serial = serial
        lastRewards = s
    }
}

/// The app's single `RewardsCoordinator` (created on first use).
@MainActor
enum RewardsHub {
    private static var shared: RewardsCoordinator?
    /// The coordinator if it has been created (doesn't create one).
    static var existing: RewardsCoordinator? { shared }

    static func coordinator(for model: AppModel) -> RewardsCoordinator {
        if let shared { return shared }
        let c = RewardsCoordinator(model: model)
        shared = c
        return c
    }
}
