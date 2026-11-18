import Foundation

/// One line of Terps earned, ready to post to the ledger by its reference.
public struct EarnLine: Codable, Sendable, Equatable {
    public let kind: LedgerKind
    public let terps: Int
    /// Free capsule pulls granted alongside (level rewards only).
    public let capsules: Int
    public let reference: String

    public init(kind: LedgerKind, terps: Int, capsules: Int = 0, reference: String) {
        self.kind = kind
        self.terps = terps
        self.capsules = capsules
        self.reference = reference
    }
}

/// Plain inputs for a finished match's pay (§6.2). Built by the app from the match and the
/// day's paid-match count; nothing here reads heat time, cycle count or temperature (§7).
public struct MatchEarnInput: Sendable, Equatable {
    public var matchID: String
    /// Average Rip Score of the match's counted rounds (passed the quality gate); `nil` when
    /// no round counted.
    public var averageCountedRipScore: Double?
    public var result: MatchOutcome
    public var isGhost: Bool
    /// 1-based position of this match among today's (local day) finished matches.
    public var matchNumberToday: Int

    public init(matchID: String, averageCountedRipScore: Double?, result: MatchOutcome,
                isGhost: Bool = false, matchNumberToday: Int) {
        self.matchID = matchID
        self.averageCountedRipScore = averageCountedRipScore
        self.result = result
        self.isGhost = isGhost
        self.matchNumberToday = matchNumberToday
    }
}

/// The §6.2 earn table as pure functions. Technique and cadence only: a match pays once on its
/// average, only the first three matches of a local day pay, and solo cycles pay nothing.
public enum EconomyEarn {
    /// `floor(average ÷ 4)`, 0…25. A match with no counted round pays 0.
    public static func technique(averageCountedRipScore: Double?, config: EconomyConfig.Earn = EconomyConfig.default.earn) -> Int {
        guard let avg = averageCountedRipScore, avg.isFinite, config.techniqueDivisor > 0 else { return 0 }
        let clamped = Swift.min(Swift.max(avg, 0), 100)
        return Swift.min(Int((clamped / Double(config.techniqueDivisor)).rounded(.down)), config.techniqueMax)
    }

    public static func result(_ outcome: MatchOutcome, isGhost: Bool, config: EconomyConfig.Earn = EconomyConfig.default.earn) -> Int {
        let base: Int
        switch outcome {
        case .win: base = config.win
        case .draw: base = config.draw
        case .loss: base = config.loss
        }
        guard isGhost else { return base }
        return Int((Double(base) * config.ghostResultFactor).rounded(.down))
    }

    /// Whether this match is inside the daily paid-match limit.
    public static func isPaidMatch(matchNumberToday: Int, config: EconomyConfig.Earn = EconomyConfig.default.earn) -> Bool {
        matchNumberToday >= 1 && matchNumberToday <= config.paidMatchesPerDay
    }

    /// Lines for a finished match; empty when past the daily limit (the result screen says so).
    public static func match(_ input: MatchEarnInput, config: EconomyConfig.Earn = EconomyConfig.default.earn) -> [EarnLine] {
        guard isPaidMatch(matchNumberToday: input.matchNumberToday, config: config) else { return [] }
        var lines: [EarnLine] = []
        let t = technique(averageCountedRipScore: input.averageCountedRipScore, config: config)
        if t > 0 { lines.append(EarnLine(kind: .matchTechnique, terps: t, reference: "earn:match:\(input.matchID):technique")) }
        let r = result(input.result, isGhost: input.isGhost, config: config)
        if r > 0 { lines.append(EarnLine(kind: .matchResult, terps: r, reference: "earn:match:\(input.matchID):result")) }
        return lines
    }

    /// Daily Challenge: base + min(step × (streak − 1), max). `streak` counts today (≥ 1).
    public static func dailyChallenge(dayKey: String, streak: Int, config: EconomyConfig.Earn = EconomyConfig.default.earn) -> EarnLine {
        let bonus = Swift.min(config.dailyStreakStep * Swift.max(streak - 1, 0), config.dailyStreakMax)
        return EarnLine(kind: .dailyChallenge, terps: config.dailyChallenge + bonus, reference: "earn:daily:\(dayKey)")
    }

    public static func weeklyQuest(questID: String, weekKey: String, config: EconomyConfig.Earn = EconomyConfig.default.earn) -> EarnLine {
        EarnLine(kind: .weeklyQuest, terps: config.weeklyQuest, reference: "earn:quest:\(weekKey):\(questID)")
    }

    /// Care task on time. The care rule (due window, one paid clean per 7 days, Q-tip routine
    /// pays nothing) is decided by Progression; this only honours its verdict.
    public static func careTask(taskReference: String, careTaskPaid: Bool, config: EconomyConfig.Earn = EconomyConfig.default.earn) -> EarnLine? {
        guard careTaskPaid else { return nil }
        return EarnLine(kind: .careTask, terps: config.careTask, reference: "earn:care:\(taskReference)")
    }

    /// Level up: Terps, plus one free capsule every `levelCapsuleEvery` levels.
    public static func levelUp(to level: Int, config: EconomyConfig.Earn = EconomyConfig.default.earn) -> EarnLine {
        let capsule = config.levelCapsuleEvery > 0 && level > 0 && level % config.levelCapsuleEvery == 0
        return EarnLine(kind: .levelUp, terps: config.levelUp, capsules: capsule ? 1 : 0, reference: "earn:level:\(level)")
    }

    public static func rankUp(to rank: String, config: EconomyConfig.Earn = EconomyConfig.default.earn) -> EarnLine {
        EarnLine(kind: .rankUp, terps: config.rankUp, reference: "earn:rank:\(rank)")
    }
}
