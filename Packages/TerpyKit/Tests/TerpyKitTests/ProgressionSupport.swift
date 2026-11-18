import XCTest
@testable import TerpyKit

/// Shared fixtures for the Progression tests (§5). UTC, ISO weeks (Monday start).
enum PG {
    static let tz = TimeZone(identifier: "UTC")!
    static let cal = CareCalendar.gregorian(timeZone: tz)

    static func d(_ y: Int, _ m: Int, _ day: Int, _ hour: Int = 12) -> Date {
        var c = DateComponents()
        c.year = y
        c.month = m
        c.day = day
        c.hour = hour
        return cal.date(from: c)!
    }

    static func key(_ y: Int, _ m: Int, _ day: Int) -> String { DayKey.key(d(y, m, day), calendar: cal) }

    static func context(breaks: [ToleranceBreak] = []) -> ProgressionContext {
        ProgressionContext(calendar: cal, breaks: breaks, clock: ManualClock(), clockOrigin: d(2026, 11, 18))
    }

    /// An archive whose quest board never rotates and is empty, so XP assertions see only the rule under test.
    static func fresh() -> ProgressionArchive {
        var a = ProgressionArchive()
        a.quests = QuestBoard(weekKey: "9999-W99", quests: [], cleared: false)
        return a
    }

    static func tier(_ bot: String?) -> Int? {
        guard let bot else { return nil }
        return PersonaRoster.builtIn.personas.first { $0.id == bot }?.tier
    }

    static func rating(_ bot: String?) -> Double? {
        guard let bot else { return nil }
        return PersonaRoster.builtIn.personas.first { $0.id == bot }?.rating
    }

    /// A finished match with one round per score. `rounds` overrides the generated rounds when given.
    static func match(_ date: Date, mode: FaceoffMode = .quick, bot: String? = "martha-stewart",
                      scores: [Double] = [80], result: MatchOutcome = .win, dailyKey: String? = nil,
                      playerRating: Double = 1000, rounds custom: [RoundSummary]? = nil) -> MatchSummary {
        let winner: RoundWinner = result == .win ? .player : (result == .loss ? .opponent : .draw)
        let rounds: [RoundSummary] = custom ?? scores.enumerated().map { i, s in
            RoundSummary(round: i + 1, score: s, winner: winner)
        }
        return MatchSummary(endedAt: date, mode: mode, botID: bot, botTier: tier(bot), botRating: rating(bot),
                            playerRatingBefore: playerRating, result: result, rounds: rounds, dailyKey: dailyKey,
                            isFinalBoss: bot == "chief-keef")
    }

    static func amount(_ r: ProgressionResult, _ source: XPSource) -> Int {
        r.awards.filter { $0.source == source }.map(\.amount).reduce(0, +)
    }
}
