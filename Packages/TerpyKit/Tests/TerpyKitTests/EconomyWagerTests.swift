import XCTest
@testable import TerpyKit

final class EconomyWagerTests: XCTestCase {
    let even = WagerQuote(pElo: 0.5, p: 0.5, oddsHundredths: 190)

    // MARK: p formula and payouts

    func testPEloShiftsBotRatingByDifficulty() {
        let real = WagerOdds.pElo(playerRating: 1000, botRating: 1000, difficulty: .real)
        XCTAssertEqual(real, 0.5, accuracy: 1e-12)
        XCTAssertEqual(WagerOdds.pElo(playerRating: 1000, botRating: 1000, difficulty: .chill),
                       FaceoffElo.expected(player: 1000, opponent: 800), accuracy: 1e-12)
        XCTAssertEqual(WagerOdds.pElo(playerRating: 1000, botRating: 1000, difficulty: .legendary),
                       FaceoffElo.expected(player: 1000, opponent: 1200), accuracy: 1e-12)
    }

    func testPFormulaPriorOnlyRecordOnlyAndBlended() {
        // Prior only: no matches yet.
        XCTAssertEqual(WagerOdds.blended(pElo: 0.3, wins: 0, matches: 0), 0.3, accuracy: 1e-12)
        XCTAssertNil(WagerOdds.pRecord(wins: 0, matches: 0))
        // Record only: prior weight 0.
        var cfg = EconomyConfig.default.wager
        cfg.priorWeight = 0
        XCTAssertEqual(WagerOdds.blended(pElo: 0.3, wins: 3, matches: 4, config: cfg), 0.75, accuracy: 1e-12)
        XCTAssertEqual(WagerOdds.pRecord(wins: 3, matches: 4)!, 0.75, accuracy: 1e-12)
        // Blended: (0.5 × 8 + 6) ÷ (8 + 8) = 0.625.
        XCTAssertEqual(WagerOdds.blended(pElo: 0.5, wins: 6, matches: 8), 0.625, accuracy: 1e-12)
        // The record takes over as matches accumulate.
        let many = WagerOdds.blended(pElo: 0.5, wins: 900, matches: 1000)
        XCTAssertEqual(many, (4 + 900) / 1008.0, accuracy: 1e-12)
        XCTAssertGreaterThan(many, 0.89)
    }

    func testPayoutBoundsAndExactIntegers() {
        XCTAssertEqual(WagerOdds.oddsHundredths(p: 0.5), 190)
        XCTAssertEqual(WagerOdds.oddsHundredths(p: 0.99), 105, "clamped to 1.05")
        XCTAssertEqual(WagerOdds.oddsHundredths(p: 0.01), 600, "clamped to 6.00")
        XCTAssertEqual(WagerOdds.oddsHundredths(p: 0), 600)
        XCTAssertEqual(WagerQuote(pElo: 0.5, p: 0.5, oddsHundredths: 190).payout(stake: 50), 95, "Stake 50 → win pays 95")
        for i in 1...99 {
            let h = WagerOdds.oddsHundredths(p: Double(i) / 100)
            XCTAssertTrue((105...600).contains(h))
        }
        XCTAssertEqual(WagerOdds.sweepHundredths(p: 0.5), 380)
        XCTAssertEqual(WagerOdds.sweepHundredths(p: 0.95), 150)
        XCTAssertEqual(WagerOdds.sweepHundredths(p: 0.1), 1000)
        let q = WagerOdds.quote(playerRating: 1000, botRating: 1000, difficulty: .real, wins: 0, matches: 0)
        XCTAssertEqual(q.oddsHundredths, 190)
    }

    // MARK: Stakes

    func testStakeTiersAndQuarterOfBalance() throws {
        var (h, _) = makeHouse()
        XCTAssertEqual(h.allowedStakes, [10, 25, 50])
        XCTAssertThrowsError(try h.placeWager(matchID: "m", stake: 100, quote: even)) {
            XCTAssertEqual($0 as? HouseError, .stakeOverLimit(stake: 100, limit: 50))
        }
        XCTAssertThrowsError(try h.placeWager(matchID: "m", stake: 30, quote: even)) {
            XCTAssertEqual($0 as? HouseError, .stakeNotATier(30))
        }
        // Main + prop together must fit the 25 % rule.
        XCTAssertThrowsError(try h.placeWager(matchID: "m", stake: 50, quote: even,
                                              prop: PropBetRequest(kind: .cleanSheet, stake: 10))) {
            XCTAssertEqual($0 as? HouseError, .stakeOverLimit(stake: 60, limit: 50))
        }
        try h.placeWager(matchID: "m", stake: 25, quote: even, prop: PropBetRequest(kind: .cleanSheet, stake: 25))
        XCTAssertEqual(h.balance, 150)
        XCTAssertTrue(h.ledger.isConsistent)
    }

    func testGhostAndKeepItCloseDisableWagering() {
        var (h, _) = makeHouse()
        XCTAssertThrowsError(try h.placeWager(matchID: "g", stake: 10, quote: even, context: WagerMatchContext(isGhost: true))) {
            XCTAssertEqual($0 as? HouseError, .wageringUnavailable)
        }
        XCTAssertThrowsError(try h.placeWager(matchID: "k", stake: 10, quote: even, context: WagerMatchContext(keepItClose: true))) {
            XCTAssertEqual($0 as? HouseError, .wageringUnavailable)
        }
        XCTAssertEqual(h.balance, 200)
    }

    // MARK: Settlement

    func testWinPaysStakeTimesOddsAndSettlingTwicePaysOnce() throws {
        var (h, _) = makeHouse()
        try h.placeWager(matchID: "m1", stake: 50, quote: even)
        XCTAssertEqual(h.balance, 150)
        let input = WagerSettlementInput(end: .completed, rounds: [.won, .lost, .won])
        let s = try h.settleWager(matchID: "m1", input)
        XCTAssertEqual(s.result, .won)
        XCTAssertEqual(s.credited, 95)
        XCTAssertEqual(h.balance, 245)
        let again = try h.settleWager(matchID: "m1", input)
        XCTAssertEqual(again, s)
        XCTAssertEqual(h.balance, 245, "idempotent settlement")
        XCTAssertThrowsError(try h.placeWager(matchID: "m1", stake: 10, quote: even)) {
            XCTAssertEqual($0 as? HouseError, .wagerAlreadyPlaced)
        }
        XCTAssertTrue(h.ledger.isConsistent)
    }

    func testDrawRefundsAndLossLoses() throws {
        var (h, _) = makeHouse()
        try h.placeWager(matchID: "d", stake: 25, quote: even)
        XCTAssertEqual(try h.settleWager(matchID: "d", WagerSettlementInput(end: .completed, rounds: [.drawn])).result, .drawn)
        XCTAssertEqual(h.balance, 200)
        try h.placeWager(matchID: "l", stake: 25, quote: even)
        XCTAssertEqual(try h.settleWager(matchID: "l", WagerSettlementInput(end: .completed, rounds: [.lost])).result, .lost)
        XCTAssertEqual(h.balance, 175)
        XCTAssertNotNil(h.ledger.entry(reference: "wager:l:settle"), "a loss still books a settlement marker")
    }

    func testGateFailedRoundsCountAsLostRounds() throws {
        // One win and two gate fails: lost for the wager, whatever it means for rating.
        let input = WagerSettlementInput(end: .completed, rounds: [.won, .gateFailed, .gateFailed])
        XCTAssertEqual(input.wagerOutcome, .loss)
        XCTAssertEqual(WagerSettlementInput(end: .completed, rounds: [.won, .gateFailed]).wagerOutcome, .draw)
        XCTAssertEqual(WagerSettlementInput(end: .completed, rounds: [.gateFailed]).wagerOutcome, .loss)

        var (h, _) = makeHouse()
        try h.placeWager(matchID: "g", stake: 50, quote: even)
        XCTAssertEqual(try h.settleWager(matchID: "g", input).result, .lost)
        XCTAssertEqual(h.balance, 150)
    }

    func testLinkLossAbandonRefundsBothStakesAndQuittingForfeits() throws {
        var (h, _) = makeHouse()
        try h.placeWager(matchID: "a", stake: 25, quote: even, prop: PropBetRequest(kind: .sweep, stake: 10))
        XCTAssertEqual(h.balance, 165)
        let s = try h.settleWager(matchID: "a", WagerSettlementInput(end: .linkLossAbandoned, rounds: [.lost]))
        XCTAssertEqual(s.result, .refunded)
        XCTAssertEqual(s.propResult, .refunded)
        XCTAssertEqual(h.balance, 200)

        try h.placeWager(matchID: "q", stake: 25, quote: even, prop: PropBetRequest(kind: .cleanSheet, stake: 10))
        let quit = try h.settleWager(matchID: "q", WagerSettlementInput(end: .quit, rounds: [.won]))
        XCTAssertEqual(quit.result, .lost)
        XCTAssertEqual(quit.propResult, .lost)
        XCTAssertEqual(h.balance, 165)
    }

    // MARK: Prop bets

    func testOverUnderLineIsMedianOfLastTenOrSixty() {
        XCTAssertEqual(WagerOdds.overUnderLine(recentCountedScores: [90, 90, 90]), 60)
        let scores: [Double] = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 5]
        // Last ten: 20…100 and 5 → sorted 5,20,…,90,100 → median (50 + 60) / 2.
        XCTAssertEqual(WagerOdds.overUnderLine(recentCountedScores: scores), 55)
    }

    func testPropBetsSettle() throws {
        var (h, _) = makeHouse()
        try h.placeWager(matchID: "o", stake: 10, quote: even, prop: PropBetRequest(kind: .over, stake: 10))
        XCTAssertEqual(h.openWager(matchID: "o")?.prop?.line, 60)
        let over = try h.settleWager(matchID: "o", WagerSettlementInput(end: .completed, rounds: [.won],
                                                                         bestCountedRoundScore: 72))
        XCTAssertEqual(over.propResult, .won)
        XCTAssertEqual(over.propCredited, 19)

        try h.placeWager(matchID: "u", stake: 10, quote: even, prop: PropBetRequest(kind: .under, stake: 10))
        let push = try h.settleWager(matchID: "u", WagerSettlementInput(end: .completed, rounds: [.lost],
                                                                         bestCountedRoundScore: 60))
        XCTAssertEqual(push.propResult, .push)
        XCTAssertEqual(push.propCredited, 10)

        let cs = PropBet(kind: .cleanSheet, stake: 10, oddsHundredths: 250, line: nil)
        XCTAssertEqual(WagerSettlementRules.resolveProp(cs, WagerSettlementInput(end: .completed, rounds: [.lost], easeOffWarnings: 0)), .won)
        XCTAssertEqual(WagerSettlementRules.resolveProp(cs, WagerSettlementInput(end: .completed, rounds: [.won], easeOffWarnings: 1)), .lost)
        let sw = PropBet(kind: .sweep, stake: 10, oddsHundredths: 380, line: nil)
        XCTAssertEqual(WagerSettlementRules.resolveProp(sw, WagerSettlementInput(end: .completed, rounds: [.won, .won])), .won)
        XCTAssertEqual(WagerSettlementRules.resolveProp(sw, WagerSettlementInput(end: .completed, rounds: [.won, .gateFailed])), .lost)
        XCTAssertTrue(h.ledger.isConsistent)
    }

    // MARK: Daily limit and double or nothing

    func testThreeWageredMatchesPerLocalDayAcrossTheBoundary() throws {
        var (h, clock) = makeHouse()
        for i in 0..<3 {
            try h.placeWager(matchID: "m\(i)", stake: 10, quote: even)
            try h.settleWager(matchID: "m\(i)", WagerSettlementInput(end: .completed, rounds: [.drawn]))
        }
        XCTAssertEqual(h.wagersRemainingToday, 0)
        XCTAssertThrowsError(try h.placeWager(matchID: "m3", stake: 10, quote: even)) {
            XCTAssertEqual($0 as? HouseError, .dailyWagerLimitReached)
        }
        clock.advance(by: 13 * 3_600 + 59 * 60) // 23:59 the same day
        XCTAssertEqual(h.wagersRemainingToday, 0)
        clock.advance(by: 60) // local midnight
        XCTAssertEqual(h.wagersRemainingToday, 3)
        XCTAssertNoThrow(try h.placeWager(matchID: "m3", stake: 10, quote: even))
    }

    func testDoubleOrNothingCountsTowardTheDailyLimitAndChainsAtMostTwo() throws {
        var (h, _) = makeHouse()
        try h.placeWager(matchID: "a", stake: 50, quote: even)
        try h.settleWager(matchID: "a", WagerSettlementInput(end: .completed, rounds: [.won]))
        XCTAssertEqual(h.balance, 245)
        XCTAssertEqual(h.doubleOrNothingStake(after: "a"), 95)
        XCTAssertEqual(h.wagersRemainingToday, 2)

        // 95 is above the 25 % cap (61) and not a tier: exempt for double or nothing.
        let don = try h.placeDoubleOrNothing(after: "a", matchID: "b", quote: even)
        XCTAssertTrue(don.isDoubleOrNothing)
        XCTAssertEqual(don.stake, 95)
        XCTAssertEqual(h.balance, 150)
        XCTAssertEqual(h.wagersRemainingToday, 1, "double or nothing counts toward the daily limit")
        XCTAssertNil(h.doubleOrNothingStake(after: "a"), "only once per win")
        XCTAssertThrowsError(try h.placeDoubleOrNothing(after: "a", matchID: "c", quote: even))

        try h.settleWager(matchID: "b", WagerSettlementInput(end: .completed, rounds: [.won]))
        XCTAssertEqual(h.balance, 150 + 180)
        XCTAssertNil(h.doubleOrNothingStake(after: "b"), "a chain is never longer than two")
        XCTAssertThrowsError(try h.placeDoubleOrNothing(after: "b", matchID: "c", quote: even)) {
            XCTAssertEqual($0 as? HouseError, .doubleOrNothingUnavailable)
        }

        // A loss offers no double or nothing.
        try h.placeWager(matchID: "c", stake: 10, quote: even)
        try h.settleWager(matchID: "c", WagerSettlementInput(end: .completed, rounds: [.lost]))
        XCTAssertNil(h.doubleOrNothingStake(after: "c"))
        XCTAssertEqual(h.wagersRemainingToday, 0)
        XCTAssertTrue(h.ledger.isConsistent)
    }

    func testDoubleOrNothingIsRefusedWhenNoWagerIsLeftToday() throws {
        var (h, _) = makeHouse()
        try h.placeWager(matchID: "a", stake: 10, quote: even)
        try h.settleWager(matchID: "a", WagerSettlementInput(end: .completed, rounds: [.drawn]))
        try h.placeWager(matchID: "b", stake: 10, quote: even)
        try h.settleWager(matchID: "b", WagerSettlementInput(end: .completed, rounds: [.drawn]))
        try h.placeWager(matchID: "c", stake: 10, quote: even)
        try h.settleWager(matchID: "c", WagerSettlementInput(end: .completed, rounds: [.won]))
        XCTAssertNil(h.doubleOrNothingStake(after: "c"))
        XCTAssertThrowsError(try h.placeDoubleOrNothing(after: "c", matchID: "d", quote: even)) {
            XCTAssertEqual($0 as? HouseError, .dailyWagerLimitReached)
        }
    }

    func testWageringNeverTouchesRatingMaths() {
        // The odds path reads FaceoffElo.expected and never writes a rating.
        let before = FaceoffElo.expected(player: 1234, opponent: 1500)
        _ = WagerOdds.quote(playerRating: 1234, botRating: 1500, difficulty: .legendary, wins: 3, matches: 9)
        XCTAssertEqual(FaceoffElo.expected(player: 1234, opponent: 1500), before)
    }
}
