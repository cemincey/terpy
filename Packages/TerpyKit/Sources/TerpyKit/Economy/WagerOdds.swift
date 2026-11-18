import Foundation

/// A priced wager (§6.3). Odds are held in hundredths so payouts are exact integers on every
/// platform: a win pays `stake × oddsHundredths / 100` (floored), stake included.
public struct WagerQuote: Codable, Sendable, Equatable {
    public let pElo: Double
    public let p: Double
    public let oddsHundredths: Int

    public var odds: Double { Double(oddsHundredths) / 100 }

    /// Total returned on a win ("Stake 50 → win pays 95").
    public func payout(stake: Int) -> Int { WagerOdds.payout(stake: stake, oddsHundredths: oddsHundredths) }
}

/// Win probability and payout maths for wagers and prop bets. Used for odds only, never for
/// rating (FaceoffElo stays untouched).
public enum WagerOdds {
    /// Elo expectation with the bot's rating shifted by difficulty (Chill −200, Real 0, Legendary +200).
    public static func pElo(playerRating: Double, botRating: Double, difficulty: BotDifficulty,
                            config: EconomyConfig.Wager = EconomyConfig.default.wager) -> Double {
        FaceoffElo.expected(player: playerRating, opponent: botRating + config.shift(for: difficulty))
    }

    /// The owner's record against that bot at that difficulty; `nil` with no matches.
    public static func pRecord(wins: Int, matches: Int) -> Double? {
        matches > 0 ? Double(Swift.max(0, Swift.min(wins, matches))) / Double(matches) : nil
    }

    /// `p = (pElo × w + wins) ÷ (w + matches)`: Elo is the prior, the record takes over.
    public static func blended(pElo: Double, wins: Int, matches: Int,
                               config: EconomyConfig.Wager = EconomyConfig.default.wager) -> Double {
        let m = Swift.max(0, matches)
        let w = Double(Swift.max(0, Swift.min(wins, m)))
        let denom = config.priorWeight + Double(m)
        guard denom > 0 else { return pElo }
        return (pElo * config.priorWeight + w) / denom
    }

    /// `clamp(margin ÷ p, min, max)` as hundredths (floored so the house never pays above it).
    public static func oddsHundredths(p: Double, config: EconomyConfig.Wager = EconomyConfig.default.wager) -> Int {
        decimalHundredths(raw: p > 0 ? config.margin / p : .infinity, min: config.minPayout, max: config.maxPayout)
    }

    /// Sweep prop: `clamp(margin ÷ p², sweepMin, sweepMax)`.
    public static func sweepHundredths(p: Double, config: EconomyConfig.Wager = EconomyConfig.default.wager) -> Int {
        decimalHundredths(raw: p > 0 ? config.margin / (p * p) : .infinity, min: config.sweepMin, max: config.sweepMax)
    }

    static func decimalHundredths(raw: Double, min lo: Double, max hi: Double) -> Int {
        let r = raw.isNaN ? hi : raw
        let clamped = Swift.min(Swift.max(r, lo), hi)
        return Int((clamped * 100 + 1e-9).rounded(.down))
    }

    public static func hundredths(_ decimal: Double) -> Int { Int((decimal * 100 + 1e-9).rounded(.down)) }

    public static func payout(stake: Int, oddsHundredths: Int) -> Int { stake * oddsHundredths / 100 }

    public static func quote(playerRating: Double, botRating: Double, difficulty: BotDifficulty,
                             wins: Int, matches: Int,
                             config: EconomyConfig.Wager = EconomyConfig.default.wager) -> WagerQuote {
        let e = pElo(playerRating: playerRating, botRating: botRating, difficulty: difficulty, config: config)
        let p = blended(pElo: e, wins: wins, matches: matches, config: config)
        return WagerQuote(pElo: e, p: p, oddsHundredths: oddsHundredths(p: p, config: config))
    }

    /// Largest stake allowed by the 25 % rule (for main + prop together).
    public static func maxStake(balance: Int, config: EconomyConfig.Wager = EconomyConfig.default.wager) -> Int {
        Int((Double(Swift.max(0, balance)) * config.maxStakeFraction + 1e-9).rounded(.down))
    }

    /// Stake tiers usable at this balance.
    public static func allowedStakes(balance: Int, config: EconomyConfig.Wager = EconomyConfig.default.wager) -> [Int] {
        let cap = maxStake(balance: balance, config: config)
        return config.stakeTiers.filter { $0 <= cap }
    }

    /// Over/under line: median of the last `window` counted round scores, or the default line
    /// until there are that many. `recentCountedScores` is oldest first.
    public static func overUnderLine(recentCountedScores: [Double],
                                     config: EconomyConfig.Wager = EconomyConfig.default.wager) -> Double {
        let n = config.overUnderWindow
        guard n > 0, recentCountedScores.count >= n else { return config.overUnderDefaultLine }
        let s = recentCountedScores.suffix(n).sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}

// MARK: - Wager records

public enum PropBetKind: String, Codable, Sendable, CaseIterable {
    case over, under, cleanSheet, sweep
}

/// What the owner picks on the pre-match card alongside the stake.
public struct PropBetRequest: Sendable, Equatable {
    public var kind: PropBetKind
    public var stake: Int
    /// Oldest first; only used by over/under.
    public var recentCountedScores: [Double]

    public init(kind: PropBetKind, stake: Int, recentCountedScores: [Double] = []) {
        self.kind = kind
        self.stake = stake
        self.recentCountedScores = recentCountedScores
    }
}

public struct PropBet: Codable, Sendable, Equatable {
    public let kind: PropBetKind
    public let stake: Int
    public let oddsHundredths: Int
    /// Over/under line; `nil` for the others.
    public let line: Double?
}

/// Where the match is played; wagers are refused for Ghost and for Keep-it-close (§6.3).
public struct WagerMatchContext: Sendable, Equatable {
    public var isGhost: Bool
    public var keepItClose: Bool

    public init(isGhost: Bool = false, keepItClose: Bool = false) {
        self.isGhost = isGhost
        self.keepItClose = keepItClose
    }
}

public struct HouseWager: Codable, Sendable, Equatable {
    public let matchID: String
    public let placedAt: Date
    public let dayKey: String
    public let stake: Int
    public let quote: WagerQuote
    public let isDoubleOrNothing: Bool
    public let prop: PropBet?

    public var potentialPayout: Int { quote.payout(stake: stake) }
}

/// One round as played, for the wager only.
public enum WagerRoundOutcome: String, Codable, Sendable {
    case won, lost, drawn
    /// Failed the quality gate: counts as a lost round for the wager (§6.3).
    case gateFailed
}

public enum WagerMatchEnd: String, Codable, Sendable {
    case completed
    /// The app abandoned the match after a link loss: stakes are returned.
    case linkLossAbandoned
    /// The owner quit: stakes are forfeit.
    case quit
}

public struct WagerSettlementInput: Sendable, Equatable {
    public var end: WagerMatchEnd
    public var rounds: [WagerRoundOutcome]
    /// Best counted round score (gate-failed rounds excluded); `nil` if none counted.
    public var bestCountedRoundScore: Double?
    public var easeOffWarnings: Int

    public init(end: WagerMatchEnd, rounds: [WagerRoundOutcome] = [], bestCountedRoundScore: Double? = nil,
                easeOffWarnings: Int = 0) {
        self.end = end
        self.rounds = rounds
        self.bestCountedRoundScore = bestCountedRoundScore
        self.easeOffWarnings = easeOffWarnings
    }

    /// The match result for the wager, as played (gate-failed rounds are lost rounds).
    public var wagerOutcome: MatchOutcome? {
        guard end == .completed, !rounds.isEmpty else { return end == .quit ? .loss : nil }
        let won = rounds.filter { $0 == .won }.count
        let lost = rounds.filter { $0 == .lost || $0 == .gateFailed }.count
        if won > lost { return .win }
        if won < lost { return .loss }
        return .draw
    }
}

public enum WagerResult: String, Codable, Sendable {
    case won, drawn, lost, refunded
}

public enum PropResult: String, Codable, Sendable {
    case won, lost, push, refunded
}

public struct WagerSettlement: Codable, Sendable, Equatable {
    public let matchID: String
    public let result: WagerResult
    /// Terps credited back for the main stake (payout, refund or 0).
    public let credited: Int
    public let propResult: PropResult?
    public let propCredited: Int
    public let settledAt: Date

    /// Net change from this wager (credits minus both stakes).
    public func net(stake: Int, propStake: Int) -> Int { credited + propCredited - stake - propStake }
}

public struct WagerRecord: Codable, Sendable, Equatable {
    public let wager: HouseWager
    public let settlement: WagerSettlement
    /// A winning, non-double-or-nothing wager whose winnings were restaked.
    public var doubledOrNothing: Bool
}

/// Pure settlement maths (no ledger), so the rules are testable on their own.
public enum WagerSettlementRules {
    public static func settle(_ wager: HouseWager, _ input: WagerSettlementInput, at time: Date) -> WagerSettlement {
        if input.end == .linkLossAbandoned {
            return WagerSettlement(matchID: wager.matchID, result: .refunded, credited: wager.stake,
                                   propResult: wager.prop == nil ? nil : .refunded,
                                   propCredited: wager.prop?.stake ?? 0, settledAt: time)
        }
        let outcome = input.wagerOutcome ?? .loss
        let result: WagerResult
        let credited: Int
        switch outcome {
        case .win: result = .won; credited = wager.potentialPayout
        case .draw: result = .drawn; credited = wager.stake
        case .loss: result = .lost; credited = 0
        }
        var propResult: PropResult?
        var propCredited = 0
        if let prop = wager.prop {
            let r = input.end == .quit ? PropResult.lost : resolveProp(prop, input)
            propResult = r
            switch r {
            case .won: propCredited = WagerOdds.payout(stake: prop.stake, oddsHundredths: prop.oddsHundredths)
            case .push, .refunded: propCredited = prop.stake
            case .lost: propCredited = 0
            }
        }
        return WagerSettlement(matchID: wager.matchID, result: result, credited: credited,
                               propResult: propResult, propCredited: propCredited, settledAt: time)
    }

    static func resolveProp(_ prop: PropBet, _ input: WagerSettlementInput) -> PropResult {
        switch prop.kind {
        case .over, .under:
            let best = input.bestCountedRoundScore ?? 0
            let line = prop.line ?? EconomyConfig.default.wager.overUnderDefaultLine
            if best == line { return .push }
            return (best > line) == (prop.kind == .over) ? .won : .lost
        case .cleanSheet:
            return input.easeOffWarnings == 0 && !input.rounds.isEmpty ? .won : .lost
        case .sweep:
            return !input.rounds.isEmpty && input.rounds.allSatisfy({ $0 == .won }) ? .won : .lost
        }
    }
}
