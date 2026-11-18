import Foundation

public enum XPSource: String, Codable, Sendable {
    case matchTechnique, matchResult, dailyChallenge, weeklyQuest, care, personalBest
}

public struct XPAward: Codable, Sendable, Equatable {
    public var source: XPSource
    public var amount: Int
    public var detail: String
    public init(source: XPSource, amount: Int, detail: String = "") {
        self.source = source
        self.amount = amount
        self.detail = detail
    }
}

/// The XP table (§5.1). Technique, care and collection only: nothing here is keyed to how many dabs or
/// cycles ran, heat time, temperature, time of day or consecutive days of use. Match pay is on the average
/// score, once per match, for the first three matches of a local day.
public enum XPRules {
    public static let winXP = 60
    public static let drawXP = 25
    public static let lossXP = 10
    public static let dailyChallengeXP = 80
    public static let weeklyQuestXP = QuestBoard.xpPerQuest
    public static let careXP = CareRules.cleanXP
    public static let personalBestXP = 40
    public static let maxPersonalBestsPerDay = 3
    /// Only this many matches per local day pay match XP and personal-best XP.
    public static let paidMatchesPerDay = 3

    /// Result XP; a Ghost race pays half (rounded up: 30 / 13 / 5).
    public static func resultXP(_ outcome: MatchOutcome, ghost: Bool) -> Int {
        let full: Int
        switch outcome {
        case .win: full = winXP
        case .draw: full = drawXP
        case .loss: full = lossXP
        }
        return ghost ? (full + 1) / 2 : full
    }

    /// `round(average Rip Score of the counted rounds)`; 0 when no round counted. Paid once per match,
    /// so a one-round mode and a best-of-three with the same average pay the same.
    public static func techniqueXP(_ match: MatchSummary) -> Int {
        guard let avg = match.techniqueAverage else { return 0 }
        return Int(Swift.min(Swift.max(avg, 0), 100).rounded(.toNearestOrAwayFromZero))
    }

    public static let limitNote = "Today's three paid matches are done. Match XP starts again tomorrow."
}
