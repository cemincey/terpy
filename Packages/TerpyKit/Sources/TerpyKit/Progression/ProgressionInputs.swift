import Foundation

// Plain input structs for Progression (§5). The app (or a test) builds these from a finished
// FaceoffMatch and from Care log entries; the logic never reads the clock or the device.

/// One player round of a finished match, as Progression sees it.
public struct RoundSummary: Codable, Sendable, Equatable {
    public var round: Int
    /// The player's Rip Score for the round, 0–100.
    public var score: Double
    /// Component points (timing 0–25, smoothness 0–25, consistency 0–20, temperature 0–20, efficiency 0–10).
    public var timing: Double
    public var smoothness: Double
    public var consistency: Double
    public var temperatureAdherence: Double
    public var efficiency: Double
    /// Ease-off (hard pull) warnings during the round.
    public var easeOffWarnings: Int
    /// Passed the quality gate. Only counted rounds feed XP, quests and stickers.
    public var counted: Bool
    public var winner: RoundWinner
    /// The round ran on a Flavor-band profile (low target temperature).
    public var isFlavorBand: Bool

    public init(round: Int, score: Double, timing: Double = 0, smoothness: Double = 0, consistency: Double = 0,
                temperatureAdherence: Double = 0, efficiency: Double = 0, easeOffWarnings: Int = 0,
                counted: Bool = true, winner: RoundWinner = .player, isFlavorBand: Bool = false) {
        self.round = round
        self.score = Swift.min(Swift.max(score, 0), 100)
        self.timing = timing
        self.smoothness = smoothness
        self.consistency = consistency
        self.temperatureAdherence = temperatureAdherence
        self.efficiency = efficiency
        self.easeOffWarnings = Swift.max(0, easeOffWarnings)
        self.counted = counted
        self.winner = winner
        self.isFlavorBand = isFlavorBand
    }

    public init(record: FaceoffRoundRecord, isFlavorBand: Bool = false) {
        self.init(round: record.round, score: record.playerScore,
                  timing: record.player.timing, smoothness: record.player.smoothness,
                  consistency: record.player.consistency,
                  temperatureAdherence: record.player.temperatureAdherence,
                  efficiency: record.player.efficiency,
                  easeOffWarnings: record.player.hardPullCount,
                  counted: record.playerCounted, winner: record.winner, isFlavorBand: isFlavorBand)
    }

    public var wonRound: Bool { winner == .player }
}

/// A finished Faceoff match (any mode). Solo heat cycles have no summary and earn nothing.
public struct MatchSummary: Codable, Sendable, Equatable {
    public var id: String
    public var endedAt: Date
    public var mode: FaceoffMode
    /// nil for a Ghost race (your own past session).
    public var botID: String?
    public var botTier: Int?
    public var botRating: Double?
    public var playerRatingBefore: Double
    public var difficulty: BotDifficulty
    public var result: MatchOutcome
    public var rounds: [RoundSummary]
    /// The Daily Challenge's date key when this match was a Daily.
    public var dailyKey: String?
    public var isFinalBoss: Bool
    /// Rated mode, against a bot, every player round passed the quality gate (same rule as FaceoffProgress).
    public var ratedEligible: Bool

    public init(id: String = UUID().uuidString, endedAt: Date, mode: FaceoffMode, botID: String? = nil,
                botTier: Int? = nil, botRating: Double? = nil, playerRatingBefore: Double = 1000,
                difficulty: BotDifficulty = .real, result: MatchOutcome, rounds: [RoundSummary],
                dailyKey: String? = nil, isFinalBoss: Bool = false, ratedEligible: Bool? = nil) {
        self.id = id
        self.endedAt = endedAt
        self.mode = mode
        self.botID = botID
        self.botTier = botTier
        self.botRating = botRating
        self.playerRatingBefore = playerRatingBefore
        self.difficulty = difficulty
        self.result = result
        self.rounds = rounds
        self.dailyKey = dailyKey
        self.isFinalBoss = isFinalBoss
        self.ratedEligible = ratedEligible
            ?? (mode.isRated && botID != nil && !rounds.isEmpty && rounds.allSatisfy(\.counted))
    }

    /// Builds a summary from a finished `FaceoffMatch`; nil while the match is still running.
    /// `flavorBandRounds` lists the 1-based rounds that ran on a Flavor-band profile.
    public init?(match: FaceoffMatch, id: String = UUID().uuidString, endedAt: Date,
                 playerRatingBefore: Double, flavorBandRounds: Set<Int> = []) {
        guard let outcome = match.outcome else { return nil }
        let rounds: [RoundSummary] = match.rounds.map {
            RoundSummary(record: $0, isFlavorBand: flavorBandRounds.contains($0.round))
        }
        self.init(id: id, endedAt: endedAt, mode: match.config.mode, botID: match.persona?.id,
                  botTier: match.persona?.tier, botRating: match.persona?.rating,
                  playerRatingBefore: playerRatingBefore, difficulty: match.config.difficulty,
                  result: outcome, rounds: rounds, dailyKey: match.config.dailyKey,
                  isFinalBoss: match.persona?.isFinalBoss ?? false, ratedEligible: match.isRatedEligible)
    }

    public var isGhost: Bool { mode == .ghost }
    public var countedRounds: [RoundSummary] { rounds.filter(\.counted) }

    /// Average Rip Score of the counted rounds, nil when no round counted.
    public var techniqueAverage: Double? {
        let counted = countedRounds
        guard !counted.isEmpty else { return nil }
        return counted.map(\.score).reduce(0, +) / Double(counted.count)
    }

    /// Ease-off warnings summed over the counted rounds.
    public var easeOffWarnings: Int { countedRounds.map(\.easeOffWarnings).reduce(0, +) }

    /// A bot beaten in a way that counts for trophies (same rule as `FaceoffProgress.record`).
    public var countsAsBeat: Bool { result == .win && ratedEligible && botID != nil && !isGhost }
}

// MARK: - Care

public enum CareEventKind: String, Codable, Sendable, CaseIterable {
    /// A cleaning (cleaned, ISO soak).
    case clean
    case partSwap
    /// The Warm Q-tip routine. Runs a heat cycle, so it pays nothing.
    case qtipRoutine
    case inspection
    case other
}

/// A logged care action, with the context the pay rule needs.
public struct CareEvent: Codable, Sendable, Equatable {
    public var date: Date
    public var kind: CareEventKind
    /// The tracked part (part swaps).
    public var partID: String?
    /// The cleaning reminder's due date in force when this clean was logged (nil = no reminder running).
    public var dueDate: Date?
    /// Part swaps: the part's replacement interval in days (default 30).
    public var replacementIntervalDays: Int?

    public init(date: Date, kind: CareEventKind, partID: String? = nil, dueDate: Date? = nil,
                replacementIntervalDays: Int? = nil) {
        self.date = date
        self.kind = kind
        self.partID = partID
        self.dueDate = dueDate
        self.replacementIntervalDays = replacementIntervalDays.map { Swift.max(1, $0) }
    }

    /// Maps a Care log entry. `dueDate` is the reminder's due date at the time of logging.
    public init(entry: MaintenanceLogEntry, dueDate: Date? = nil, replacementIntervalDays: Int? = nil) {
        let kind: CareEventKind
        switch entry.action {
        case .cleaned, .isoSoak: kind = .clean
        case .qtipClean: kind = .qtipRoutine
        case .partReplaced: kind = .partSwap
        case .inspected: kind = .inspection
        case .other: kind = .other
        }
        self.init(date: entry.date, kind: kind, partID: entry.partID, dueDate: dueDate,
                  replacementIntervalDays: replacementIntervalDays)
    }
}
