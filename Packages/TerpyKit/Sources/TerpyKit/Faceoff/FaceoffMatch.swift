import Foundation

/// Faceoff modes (§7.8.1). Lock-screen Faceoff is a presentation of Quick/Ladder in the app.
public enum FaceoffMode: String, Codable, Sendable, CaseIterable {
    case quick, ladder, steadyHand, precision, daily, ghost

    /// Steady Hand and Precision are one round; everything else is best of 3.
    public var baseRounds: Int {
        switch self {
        case .steadyHand, .precision: return 1
        default: return 3
        }
    }

    /// Ghost races are practice: no rating change.
    public var isRated: Bool { self != .ghost }
}

/// Your Rules: any profile, heat-difficulty normalized. Bot's Rules: the bot's preset
/// (the app loads it into the active profile only after the owner confirms).
public enum FaceoffRules: String, Codable, Sendable {
    case yourRules, botsRules
}

/// Your own best session, raced round by round.
public struct GhostRecord: Codable, Sendable, Equatable {
    public var label: String
    /// Round n uses `breakdowns[(n − 1) % count]`.
    public var breakdowns: [RipBreakdown]

    public init(label: String, breakdowns: [RipBreakdown]) {
        self.label = label
        self.breakdowns = breakdowns
    }
}

public enum FaceoffOpponent: Codable, Sendable, Equatable {
    case bot(id: String)
    case ghost(GhostRecord)
}

public struct FaceoffMatchConfig: Codable, Sendable, Equatable {
    public var mode: FaceoffMode
    public var opponent: FaceoffOpponent
    public var difficulty: BotDifficulty
    public var rules: FaceoffRules
    /// Off by default (§7.8.4).
    public var keepItClose: Bool
    /// Endurance-style rules: best of 5 (Back Again applies here).
    public var enduranceRules: Bool
    public var seed: UInt64
    /// Local hour at match start (After Hours). `nil` = unknown.
    public var localHour: Int?
    /// Set for a Daily Challenge (`"YYYY-MM-DD"`).
    public var dailyKey: String?

    public init(mode: FaceoffMode, opponent: FaceoffOpponent, difficulty: BotDifficulty = .real,
                rules: FaceoffRules = .botsRules, keepItClose: Bool = false, enduranceRules: Bool = false,
                seed: UInt64, localHour: Int? = nil, dailyKey: String? = nil) {
        self.mode = mode
        self.opponent = opponent
        self.difficulty = difficulty
        self.rules = rules
        self.keepItClose = keepItClose
        self.enduranceRules = enduranceRules
        self.seed = seed
        self.localHour = localHour
        self.dailyKey = dailyKey
    }
}

public enum RoundWinner: String, Codable, Sendable {
    case player, opponent, draw
}

public enum MatchOutcome: String, Codable, Sendable {
    case win, loss, draw

    /// Elo actual score for the player.
    public var eloScore: Double {
        switch self {
        case .win: return 1
        case .draw: return 0.5
        case .loss: return 0
        }
    }
}

/// What the opponent posts for a round (shown as the "score to beat").
public struct OpponentRound: Codable, Sendable, Equatable {
    public var round: Int
    public var breakdown: RipBreakdown
    /// `nil` for a ghost.
    public var bot: BotRoundResult?
}

public struct FaceoffRoundRecord: Codable, Sendable, Equatable {
    public var round: Int
    public var player: RipBreakdown
    public var playerScore: Double
    public var opponent: RipBreakdown
    public var opponentScore: Double
    public var winner: RoundWinner
    public var botEvents: [BotEventTag]
    /// Back Again retook this round.
    public var retaken: Bool
    /// Player's cycle passed the §7.3 quality gate.
    public var playerCounted: Bool
}

public enum FaceoffMatchError: Error, Equatable {
    case unknownBot(String)
    case emptyGhost
    case matchFinished
}

/// Round/match state machine. Bot rounds are seeded per round from the match seed, so the
/// same config and the same player scores replay identically.
public struct FaceoffMatch: Codable, Sendable, Equatable {
    public let config: FaceoffMatchConfig
    public let persona: BotPersona?
    public let scoring: ScoringConfig
    public let tuning: BotTuning
    public private(set) var rounds: [FaceoffRoundRecord] = []
    public private(set) var pending: OpponentRound?
    public private(set) var retakesLeft: Int

    public init(config: FaceoffMatchConfig, roster: PersonaRoster = .builtIn,
                scoring: ScoringConfig = .default, tuning: BotTuning = BotTuning()) throws {
        self.config = config
        self.scoring = scoring
        self.tuning = tuning
        switch config.opponent {
        case .bot(let id):
            guard let p = roster.persona(id: id) else { throw FaceoffMatchError.unknownBot(id) }
            persona = p
            let canRetake = config.enduranceRules && p.signature.kind == .backAgain
            retakesLeft = canRetake ? Int(p.signature.param("retakes", default: 1)) : 0
        case .ghost(let g):
            guard !g.breakdowns.isEmpty else { throw FaceoffMatchError.emptyGhost }
            persona = nil
            retakesLeft = 0
        }
    }

    public var maxRounds: Int {
        config.mode.baseRounds == 1 ? 1 : (config.enduranceRules ? 5 : 3)
    }
    public var winsNeeded: Int { maxRounds / 2 + 1 }
    public var playerWins: Int { rounds.filter { $0.winner == .player }.count }
    public var opponentWins: Int { rounds.filter { $0.winner == .opponent }.count }
    public var currentRound: Int { rounds.count + 1 }

    public var isFinished: Bool {
        playerWins >= winsNeeded || opponentWins >= winsNeeded || rounds.count >= maxRounds
    }

    /// `nil` until the match is finished.
    public var outcome: MatchOutcome? {
        guard isFinished else { return nil }
        if playerWins > opponentWins { return .win }
        if opponentWins > playerWins { return .loss }
        return .draw
    }

    /// Rated: a rated mode against a bot, with every player round passing the quality gate.
    public var isRatedEligible: Bool {
        guard config.mode.isRated, persona != nil, !rounds.isEmpty else { return false }
        return rounds.allSatisfy(\.playerCounted)
    }

    public var normalizeHeat: Bool { config.rules == .yourRules }

    /// The opponent's result for the current round (idempotent until the round is submitted).
    @discardableResult
    public mutating func prepareRound() throws -> OpponentRound {
        guard !isFinished else { throw FaceoffMatchError.matchFinished }
        if let p = pending { return p }
        let p = sampleOpponent(round: currentRound, salt: 0)
        pending = p
        return p
    }

    /// Submit the player's round. Returns the resolved round.
    @discardableResult
    public mutating func submitPlayerRound(_ player: RipBreakdown, counted: Bool = true) throws -> FaceoffRoundRecord {
        var opp = try prepareRound()
        let playerScore = player.modeScore(config.mode, config: scoring)
        var winner = decide(player, playerScore, opp.breakdown)
        var retaken = false
        if winner == .player, retakesLeft > 0 {
            let again = sampleOpponent(round: currentRound, salt: 1000)
            if again.breakdown.modeScore(config.mode, config: scoring)
                > opp.breakdown.modeScore(config.mode, config: scoring) {
                opp = again
            }
            retakesLeft -= 1
            retaken = true
            winner = decide(player, playerScore, opp.breakdown)
        }
        let record = FaceoffRoundRecord(
            round: currentRound, player: player, playerScore: playerScore,
            opponent: opp.breakdown, opponentScore: opp.breakdown.modeScore(config.mode, config: scoring),
            winner: winner, botEvents: opp.bot?.events ?? [], retaken: retaken, playerCounted: counted)
        rounds.append(record)
        pending = nil
        return record
    }

    /// A deterministic banter line for a moment (varies by round and match seed).
    public func banter(_ moment: BanterMoment) -> String? {
        guard let persona else { return nil }
        var rng = FaceoffRandom(seed: FaceoffRandom.derive(config.seed,
                                                           FaceoffRandom.hash(moment.rawValue) &+ UInt64(rounds.count)))
        return rng.pick(persona.banter.lines(moment))
    }

    /// Banter for the current situation after a round (leading / trailing), or the match end.
    public func reactionBanter() -> String? {
        if let outcome {
            switch outcome {
            case .win: return banter(.loss)      // the player won → the bot lost
            case .loss: return banter(.win)
            case .draw: return banter(.trailing)
            }
        }
        if opponentWins > playerWins { return banter(.leading) }
        if playerWins > opponentWins { return banter(.trailing) }
        return rounds.isEmpty ? banter(.intro) : banter(.leading)
    }

    // MARK: Internals

    private func decide(_ player: RipBreakdown, _ playerScore: Double, _ opp: RipBreakdown) -> RoundWinner {
        let oppScore = opp.modeScore(config.mode, config: scoring)
        if abs(playerScore - oppScore) >= scoring.tieEpsilon {
            return playerScore > oppScore ? .player : .opponent
        }
        let ps = player.fractions.smoothness, os = opp.fractions.smoothness
        if abs(ps - os) > 1e-9 { return ps > os ? .player : .opponent }
        return .draw
    }

    private func sampleOpponent(round: Int, salt: UInt64) -> OpponentRound {
        switch config.opponent {
        case .ghost(let g):
            return OpponentRound(round: round, breakdown: g.breakdowns[(round - 1) % g.breakdowns.count], bot: nil)
        case .bot:
            guard let persona else { return OpponentRound(round: round, breakdown: .zero, bot: nil) }
            let last = rounds.last?.winner
            let ctx = BotRoundContext(
                roundNumber: round, maxRounds: maxRounds, botWins: opponentWins, playerWins: playerWins,
                lastRoundBotWon: last == nil || last == .draw ? nil : last == .opponent,
                playerAverageScore: rounds.isEmpty ? nil : FaceoffStats.mean(rounds.map(\.playerScore)),
                localHour: config.localHour,
                bestSmoothnessSoFar: rounds.map(\.opponent.fractions.smoothness).max(),
                normalizeHeat: normalizeHeat)
            var rng = FaceoffRandom(seed: FaceoffRandom.derive(config.seed, UInt64(round) &+ salt))
            let result = BotEngine(config: scoring, tuning: tuning)
                .sampleRound(persona: persona, difficulty: config.difficulty, context: ctx,
                             keepItClose: config.keepItClose, rng: &rng)
            return OpponentRound(round: round, breakdown: result.breakdown, bot: result)
        }
    }
}

// MARK: - Daily Challenge

public enum DailyVariant: String, Codable, Sendable, CaseIterable {
    case bestOfThree, steadyHand, precision

    public var mode: FaceoffMode {
        switch self {
        case .bestOfThree: return .daily
        case .steadyHand: return .steadyHand
        case .precision: return .precision
        }
    }
}

/// One seeded bot and rule set per day — the same for that date every time (§7.8.1).
public struct DailyChallenge: Codable, Sendable, Equatable {
    public var dateKey: String
    public var botID: String
    public var difficulty: BotDifficulty
    public var rules: FaceoffRules
    public var variant: DailyVariant
    public var seed: UInt64

    /// The Final Boss never appears; it has to be earned on the Ladder.
    public static func make(year: Int, month: Int, day: Int, roster: PersonaRoster = .builtIn) -> DailyChallenge {
        let key = String(format: "%04d-%02d-%02d", year, month, day)
        let seed = FaceoffRandom.hash("terpy-daily-" + key)
        var rng = FaceoffRandom(seed: seed)
        let pool = roster.personas.filter { !$0.isFinalBoss }.map(\.id)
        let bot = rng.pick(pool) ?? roster.personas.first?.id ?? ""
        let difficulty = rng.pick([BotDifficulty.chill, .real, .real, .legendary]) ?? .real
        let rules = rng.pick([FaceoffRules.botsRules, .yourRules]) ?? .botsRules
        let variant = rng.pick([DailyVariant.bestOfThree, .bestOfThree, .steadyHand, .precision]) ?? .bestOfThree
        return DailyChallenge(dateKey: key, botID: bot, difficulty: difficulty, rules: rules,
                              variant: variant, seed: rng.next())
    }

    public func matchConfig(localHour: Int? = nil) -> FaceoffMatchConfig {
        FaceoffMatchConfig(mode: variant.mode, opponent: .bot(id: botID), difficulty: difficulty,
                           rules: rules, seed: seed, localHour: localHour, dailyKey: dateKey)
    }
}
