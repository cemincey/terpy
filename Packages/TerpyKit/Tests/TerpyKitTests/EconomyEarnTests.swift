import XCTest
@testable import TerpyKit

final class EconomyEarnTests: XCTestCase {
    func testTechniqueIsFloorOfAverageOverFourCappedAt25() {
        XCTAssertEqual(EconomyEarn.technique(averageCountedRipScore: 83.9), 20)
        XCTAssertEqual(EconomyEarn.technique(averageCountedRipScore: 100), 25)
        XCTAssertEqual(EconomyEarn.technique(averageCountedRipScore: 3.99), 0)
        XCTAssertEqual(EconomyEarn.technique(averageCountedRipScore: nil), 0, "no counted round pays 0")
        XCTAssertEqual(EconomyEarn.technique(averageCountedRipScore: .nan), 0)
        XCTAssertEqual(EconomyEarn.technique(averageCountedRipScore: 140), 25)
    }

    func testResultPayAndGhostHalf() {
        XCTAssertEqual(EconomyEarn.result(.win, isGhost: false), 15)
        XCTAssertEqual(EconomyEarn.result(.draw, isGhost: false), 5)
        XCTAssertEqual(EconomyEarn.result(.loss, isGhost: false), 0)
        XCTAssertEqual(EconomyEarn.result(.win, isGhost: true), 7)
    }

    func testOneRoundAndBestOfThreeWithTheSameAveragePayTheSame() {
        // A one-round match at 72 and a best of three at 60/72/84 (average 72).
        let one = EconomyEarn.match(MatchEarnInput(matchID: "one", averageCountedRipScore: 72, result: .win, matchNumberToday: 1))
        let bo3Average = [60.0, 72, 84].reduce(0, +) / 3
        let three = EconomyEarn.match(MatchEarnInput(matchID: "bo3", averageCountedRipScore: bo3Average, result: .win, matchNumberToday: 2))
        XCTAssertEqual(one.map(\.terps), three.map(\.terps))
        XCTAssertEqual(one.map(\.terps).reduce(0, +), 18 + 15)
    }

    func testOnlyTheFirstThreeMatchesOfADayPay() {
        for n in 1...3 {
            XCTAssertFalse(EconomyEarn.match(MatchEarnInput(matchID: "m\(n)", averageCountedRipScore: 80, result: .win, matchNumberToday: n)).isEmpty)
        }
        XCTAssertTrue(EconomyEarn.match(MatchEarnInput(matchID: "m4", averageCountedRipScore: 80, result: .win, matchNumberToday: 4)).isEmpty,
                      "the fourth match of a day pays 0")
        XCTAssertTrue(EconomyEarn.match(MatchEarnInput(matchID: "m0", averageCountedRipScore: 80, result: .win, matchNumberToday: 0)).isEmpty)
    }

    func testDailyStreakBonusIsCapped() {
        XCTAssertEqual(EconomyEarn.dailyChallenge(dayKey: "d", streak: 1).terps, 25)
        XCTAssertEqual(EconomyEarn.dailyChallenge(dayKey: "d", streak: 3).terps, 35)
        XCTAssertEqual(EconomyEarn.dailyChallenge(dayKey: "d", streak: 6).terps, 50)
        XCTAssertEqual(EconomyEarn.dailyChallenge(dayKey: "d", streak: 400).terps, 50)
        XCTAssertEqual(EconomyEarn.dailyChallenge(dayKey: "d", streak: 0).terps, 25)
    }

    func testFixedEarns() {
        XCTAssertEqual(EconomyEarn.weeklyQuest(questID: "q", weekKey: "2026-W47").terps, 40)
        XCTAssertNil(EconomyEarn.careTask(taskReference: "clean-1", careTaskPaid: false))
        XCTAssertEqual(EconomyEarn.careTask(taskReference: "clean-1", careTaskPaid: true)?.terps, 10)
        XCTAssertEqual(EconomyEarn.levelUp(to: 4).capsules, 0)
        XCTAssertEqual(EconomyEarn.levelUp(to: 5).capsules, 1)
        XCTAssertEqual(EconomyEarn.levelUp(to: 5).terps, 50)
        XCTAssertEqual(EconomyEarn.rankUp(to: "hash").terps, 100)
    }

    func testCreditingIsIdempotentAndCapsuleGrantsOnce() {
        var (h, _) = makeHouse()
        let line = EconomyEarn.levelUp(to: 10)
        XCTAssertTrue(h.credit(line).isPosted)
        XCTAssertFalse(h.credit(line).isPosted)
        XCTAssertEqual(h.balance, 250)
        XCTAssertEqual(h.archive.freeCapsuleCredits, 1)

        let match = EconomyEarn.match(MatchEarnInput(matchID: "x", averageCountedRipScore: 90, result: .draw, matchNumberToday: 1))
        h.credit(match)
        h.credit(match)
        XCTAssertEqual(h.balance, 250 + 22 + 5)
        XCTAssertTrue(h.ledger.isConsistent)
    }

    func testCompletedDailyPaysOnceAndGrantsOneFreeScratchCard() throws {
        var (h, _) = makeHouse()
        h.dailyCompleted(streak: 2)
        h.dailyCompleted(streak: 2)
        XCTAssertEqual(h.balance, 230)
        XCTAssertEqual(h.freeScratchCredits, 1)
        let card = try h.buyScratchCard(free: true)
        XCTAssertTrue(card.card.wasFree)
        XCTAssertEqual(h.freeScratchCredits, 0)
        XCTAssertEqual(h.balance, 230 + card.card.prize, "a free card costs nothing")
        XCTAssertThrowsError(try h.buyScratchCard(free: true))
    }

    func testNothingPaysForUse() {
        // §7: no ledger kind is keyed to cycles, dabs, heat time or temperature.
        let banned = ["cycle", "dab", "heat", "temp", "session", "minute"]
        for kind in LedgerKind.allCases {
            for word in banned { XCTAssertFalse(kind.rawValue.lowercased().contains(word), "\(kind) looks like a use reward") }
        }
    }
}
