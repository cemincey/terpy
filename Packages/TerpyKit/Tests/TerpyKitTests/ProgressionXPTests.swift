import XCTest
@testable import TerpyKit

/// §5.1: what earns XP, the daily three-match limit, the care rule and the level curve.
final class ProgressionXPTests: XCTestCase {
    let ctx = PG.context()

    // MARK: Match XP

    func testTechniqueIsRoundedAverageAndResultIsFlat() {
        var a = PG.fresh()
        let r = a.applyMatch(PG.match(PG.d(2026, 11, 18), scores: [70, 80, 91], result: .win), context: ctx)
        XCTAssertEqual(PG.amount(r, .matchTechnique), 80)   // (70+80+91)/3 = 80.33
        XCTAssertEqual(PG.amount(r, .matchResult), 60)
        XCTAssertEqual(a.xp, 140)
        XCTAssertEqual(a.level, 1)
    }

    func testOneRoundAndBestOfThreeWithSameAveragePayTheSame() {
        var one = PG.fresh()
        var three = PG.fresh()
        let r1 = one.applyMatch(PG.match(PG.d(2026, 11, 18), mode: .steadyHand, scores: [80]), context: ctx)
        let r3 = three.applyMatch(PG.match(PG.d(2026, 11, 18), mode: .quick, scores: [70, 80, 90]), context: ctx)
        XCTAssertEqual(r1.xpGained, r3.xpGained)
        XCTAssertEqual(PG.amount(r1, .matchTechnique), PG.amount(r3, .matchTechnique))
    }

    func testResultXPValuesAndGhostHalf() {
        XCTAssertEqual([MatchOutcome.win, .draw, .loss].map { XPRules.resultXP($0, ghost: false) }, [60, 25, 10])
        XCTAssertEqual([MatchOutcome.win, .draw, .loss].map { XPRules.resultXP($0, ghost: true) }, [30, 13, 5])
        var a = PG.fresh()
        let r = a.applyMatch(PG.match(PG.d(2026, 11, 18), mode: .ghost, bot: nil, scores: [60], result: .win), context: ctx)
        XCTAssertEqual(PG.amount(r, .matchResult), 30)
    }

    func testMatchWithNoCountedRoundPaysNoTechnique() {
        var a = PG.fresh()
        let rounds: [RoundSummary] = [RoundSummary(round: 1, score: 90, counted: false)]
        let r = a.applyMatch(PG.match(PG.d(2026, 11, 18), result: .loss, rounds: rounds), context: ctx)
        XCTAssertEqual(PG.amount(r, .matchTechnique), 0)
        XCTAssertEqual(PG.amount(r, .matchResult), 10)
    }

    func testFourthMatchOfTheDayPaysNothingAndSaysSo() {
        var a = PG.fresh()
        for h in 9...11 {
            let r = a.applyMatch(PG.match(PG.d(2026, 11, 18, h), scores: [75]), context: ctx)
            XCTAssertTrue(r.matchPaid)
            XCTAssertNil(r.matchLimitNote)
        }
        let xpBefore = a.xp
        let fourth = a.applyMatch(PG.match(PG.d(2026, 11, 18, 14), scores: [99]), context: ctx)
        XCTAssertFalse(fourth.matchPaid)
        XCTAssertEqual(fourth.xpGained, 0)
        XCTAssertEqual(a.xp, xpBefore)
        XCTAssertNotNil(fourth.matchLimitNote)
        // Tomorrow it pays again.
        let next = a.applyMatch(PG.match(PG.d(2026, 11, 19, 9), scores: [75]), context: ctx)
        XCTAssertTrue(next.matchPaid)
        XCTAssertGreaterThan(next.xpGained, 0)
    }

    func testDailyAndQuestsAreOutsideTheMatchLimit() {
        var a = ProgressionArchive()
        for h in 9...11 { a.applyMatch(PG.match(PG.d(2026, 11, 18, h), scores: [75]), context: ctx) }
        let daily = a.applyMatch(PG.match(PG.d(2026, 11, 18, 15), mode: .daily, scores: [80],
                                          dailyKey: PG.key(2026, 11, 18)), context: ctx)
        XCTAssertFalse(daily.matchPaid)
        XCTAssertTrue(daily.dailyCompleted)
        XCTAssertEqual(daily.xpGained, 80 + 120 * daily.completedQuests.count)
        XCTAssertEqual(PG.amount(daily, .dailyChallenge), 80)
    }

    func testPersonalBestsPayFortyMaxThreePerDayAndFirstScoreIsBaseline() {
        var a = PG.fresh()
        let day = PG.d(2026, 11, 18)
        let first = a.applyMatch(PG.match(day, scores: [60]), context: ctx)
        XCTAssertEqual(first.personalBests, 0)            // baseline only
        let second = a.applyMatch(PG.match(day, scores: [65]), context: ctx)
        XCTAssertEqual(second.personalBests, 1)
        XCTAssertEqual(PG.amount(second, .personalBest), 40)
        // Several rounds beating the old best in one match still pay once.
        let third = a.applyMatch(PG.match(day, scores: [70, 75, 80, 85]), context: ctx)
        XCTAssertEqual(third.personalBests, 1)
        XCTAssertEqual(a.dayLedger.personalBestsPaid, 2)
        XCTAssertEqual(a.personalBest, 85)
        // Next day the allowance is back: three paid matches, three personal bests, never more than three.
        for (i, s) in [86.0, 87.0, 88.0].enumerated() {
            let r = a.applyMatch(PG.match(PG.d(2026, 11, 19, 9 + i), scores: [s]), context: ctx)
            XCTAssertEqual(r.personalBests, 1)
        }
        XCTAssertEqual(a.dayLedger.personalBestsPaid, XPRules.maxPersonalBestsPerDay)
        let capped = a.applyMatch(PG.match(PG.d(2026, 11, 19, 15), scores: [99]), context: ctx)
        XCTAssertEqual(capped.personalBests, 0)
    }

    func testPersonalBestNotPaidOnUnpaidMatchButBestStillUpdates() {
        var a = PG.fresh()
        let day = PG.d(2026, 11, 18)
        for _ in 0..<3 { a.applyMatch(PG.match(day, scores: [50]), context: ctx) }
        let fourth = a.applyMatch(PG.match(day, scores: [95]), context: ctx)
        XCTAssertEqual(fourth.personalBests, 0)
        XCTAssertEqual(a.personalBest, 95)
    }

    func testUncountedRoundsNeverMakeAPersonalBest() {
        var a = PG.fresh()
        a.applyMatch(PG.match(PG.d(2026, 11, 18), scores: [60]), context: ctx)
        let rounds: [RoundSummary] = [RoundSummary(round: 1, score: 99, counted: false)]
        let r = a.applyMatch(PG.match(PG.d(2026, 11, 18), rounds: rounds), context: ctx)
        XCTAssertEqual(r.personalBests, 0)
        XCTAssertEqual(a.personalBest, 60)
    }

    func testSoloOrIdleRefreshPaysNothing() {
        var a = PG.fresh()
        let r = a.refresh(context: ctx, now: PG.d(2026, 11, 18))
        XCTAssertEqual(r.xpGained, 0)
        XCTAssertEqual(a.xp, 0)
    }

    // MARK: Guardrail: no consumption, mode or time-of-day signal

    func testPayDoesNotDependOnTimeOfDayOrMode() {
        var morning = PG.fresh()
        var night = PG.fresh()
        let m = morning.applyMatch(PG.match(PG.d(2026, 11, 18, 6), mode: .quick, scores: [72]), context: ctx)
        let n = night.applyMatch(PG.match(PG.d(2026, 11, 18, 3), mode: .ladder, scores: [72]), context: ctx)
        XCTAssertEqual(m.xpGained, n.xpGained)
    }

    // MARK: Care rule

    func testCleanPaysOnlyInsideDueWindow() {
        let due = PG.d(2026, 11, 10)
        var a = PG.fresh()
        let early = a.applyCare(CareEvent(date: PG.d(2026, 11, 9), kind: .clean, dueDate: due), context: ctx)
        XCTAssertEqual(early.careOutcome?.reason, .beforeDueWindow)
        XCTAssertEqual(early.xpGained, 0)
        let late = a.applyCare(CareEvent(date: PG.d(2026, 11, 14), kind: .clean, dueDate: due), context: ctx)
        XCTAssertEqual(late.careOutcome?.reason, .afterDueWindow)
        XCTAssertEqual(late.xpGained, 0)
        let none = a.applyCare(CareEvent(date: PG.d(2026, 11, 12), kind: .clean, dueDate: nil), context: ctx)
        XCTAssertEqual(none.careOutcome?.reason, .noDueDate)
        let ok = a.applyCare(CareEvent(date: PG.d(2026, 11, 13, 23), kind: .clean, dueDate: due), context: ctx)
        XCTAssertEqual(ok.careOutcome?.reason, .paid)   // due date + 3 days is still inside
        XCTAssertEqual(ok.xpGained, 30)
        XCTAssertEqual(a.xp, 30)
    }

    func testAtMostOnePaidCleanPerSevenDaysWhateverTheInterval() {
        var a = PG.fresh()
        let first = a.applyCare(CareEvent(date: PG.d(2026, 11, 12), kind: .clean, dueDate: PG.d(2026, 11, 11)), context: ctx)
        XCTAssertEqual(first.xpGained, 30)
        // A dab-count reminder fires again 3 days later: in its window, but inside the 7-day cooldown.
        let second = a.applyCare(CareEvent(date: PG.d(2026, 11, 15), kind: .clean, dueDate: PG.d(2026, 11, 14)), context: ctx)
        XCTAssertEqual(second.careOutcome?.reason, .weeklyCap)
        XCTAssertEqual(second.xpGained, 0)
        // Exactly 7 days after the paid one it pays again.
        let third = a.applyCare(CareEvent(date: PG.d(2026, 11, 19), kind: .clean, dueDate: PG.d(2026, 11, 18)), context: ctx)
        XCTAssertEqual(third.xpGained, 30)
    }

    func testPartSwapPaysOncePerPartPerReplacementInterval() {
        var a = PG.fresh()
        func swap(_ date: Date, _ part: String) -> ProgressionResult {
            a.applyCare(CareEvent(date: date, kind: .partSwap, partID: part, replacementIntervalDays: 30), context: ctx)
        }
        XCTAssertEqual(swap(PG.d(2026, 11, 1), "atomizer").xpGained, 30)
        XCTAssertEqual(swap(PG.d(2026, 11, 20), "atomizer").careOutcome?.reason, .partAlreadyPaid)
        XCTAssertEqual(swap(PG.d(2026, 11, 20), "chamber").xpGained, 30)      // a different part
        XCTAssertEqual(swap(PG.d(2026, 12, 2), "atomizer").xpGained, 30)      // 31 days later
    }

    func testQtipRoutineAndInspectionsPayNothing() {
        var a = PG.fresh()
        let q = a.applyCare(CareEvent(date: PG.d(2026, 11, 18), kind: .qtipRoutine, dueDate: PG.d(2026, 11, 18)), context: ctx)
        XCTAssertEqual(q.xpGained, 0)
        XCTAssertEqual(q.careOutcome?.reason, .qtipNoPay)
        let i = a.applyCare(CareEvent(date: PG.d(2026, 11, 18), kind: .inspection), context: ctx)
        XCTAssertEqual(i.xpGained, 0)
        // Q-tip does not use up the weekly clean allowance either.
        let clean = a.applyCare(CareEvent(date: PG.d(2026, 11, 18), kind: .clean, dueDate: PG.d(2026, 11, 17)), context: ctx)
        XCTAssertEqual(clean.xpGained, 30)
    }

    func testCareEventMapsFromMaintenanceLog() {
        let entry = MaintenanceLogEntry(date: PG.d(2026, 11, 18), action: .qtipClean, dabCount: 10)
        XCTAssertEqual(CareEvent(entry: entry).kind, .qtipRoutine)
        XCTAssertEqual(CareEvent(entry: MaintenanceLogEntry(date: PG.d(2026, 11, 18), action: .isoSoak, dabCount: 1)).kind, .clean)
        XCTAssertEqual(CareEvent(entry: MaintenanceLogEntry(date: PG.d(2026, 11, 18), action: .partReplaced, partID: "x", dabCount: 1)).kind, .partSwap)
    }

    // MARK: Daily Challenge

    func testDailyCompletesOncePerLocalDayAndReplayPaysNothingMore() {
        var a = PG.fresh()
        let day = PG.key(2026, 11, 18)
        let first = a.applyMatch(PG.match(PG.d(2026, 11, 18, 9), mode: .daily, scores: [70], dailyKey: day), context: ctx)
        XCTAssertTrue(first.dailyCompleted)
        XCTAssertEqual(PG.amount(first, .dailyChallenge), 80)
        XCTAssertTrue(a.daily.isCompleted(day))
        XCTAssertEqual(a.streak.current, 1)
        let replay = a.applyMatch(PG.match(PG.d(2026, 11, 18, 10), mode: .daily, scores: [70], dailyKey: day), context: ctx)
        XCTAssertFalse(replay.dailyCompleted)
        XCTAssertTrue(replay.dailyReplay)
        XCTAssertEqual(PG.amount(replay, .dailyChallenge), 0)
        XCTAssertEqual(a.streak.current, 1)
    }

    func testDailyFromAnotherDayDoesNotComplete() {
        var a = PG.fresh()
        let r = a.applyMatch(PG.match(PG.d(2026, 11, 18), mode: .daily, scores: [70], dailyKey: PG.key(2026, 11, 17)), context: ctx)
        XCTAssertFalse(r.dailyCompleted)
        XCTAssertEqual(a.streak.current, 0)
    }

    // MARK: Levels

    func testLevelCurveValues() {
        XCTAssertEqual(LevelCurve.xpToReach(0), 0)
        let expected: [Int: Int] = [1: 100, 2: 300, 3: 500, 4: 800, 5: 1100, 9: 2700, 10: 3150, 16: 6400, 25: 12500, 50: 35350]
        for (n, xp) in expected { XCTAssertEqual(LevelCurve.xpToReach(n), xp, "level \(n)") }
        XCTAssertEqual(LevelCurve.xpToReach(51), LevelCurve.xpToReach(50))   // capped
        for n in 1..<50 { XCTAssertLessThan(LevelCurve.xpToReach(n), LevelCurve.xpToReach(n + 1)) }
        XCTAssertTrue((1...50).allSatisfy { LevelCurve.xpToReach($0) % 50 == 0 })
    }

    func testLevelFromXPAndProgress() {
        XCTAssertEqual(LevelCurve.level(forXP: 0), 0)
        XCTAssertEqual(LevelCurve.level(forXP: 99), 0)
        XCTAssertEqual(LevelCurve.level(forXP: 100), 1)
        XCTAssertEqual(LevelCurve.level(forXP: 299), 1)
        XCTAssertEqual(LevelCurve.level(forXP: 300), 2)
        XCTAssertEqual(LevelCurve.level(forXP: 1_000_000), 50)
        XCTAssertEqual(LevelCurve.xpToNextLevel(forXP: 150), 150)
        XCTAssertNil(LevelCurve.xpToNextLevel(forXP: 40_000))
        XCTAssertEqual(LevelCurve.progress(forXP: 200), 0.5, accuracy: 1e-9)
    }

    func testRewardTableHasTitlesEveryFiveLevelsAndRealCosmetics() {
        let table = LevelCurve.rewardTable()
        XCTAssertEqual(table.count, 50)
        for row in table {
            XCTAssertEqual(row.titleName != nil, row.level % 5 == 0, "level \(row.level)")
            for id in row.cosmeticIDs { XCTAssertNotNil(CosmeticCatalog.builtIn.item(id), id) }
            XCTAssertEqual(row.coins, 0)       // left for the N5 economy
            XCTAssertEqual(row.capsules, 0)
        }
        XCTAssertEqual(LevelCurve.titleName(forLevel: 4), nil)
        XCTAssertEqual(LevelCurve.titleName(forLevel: 12), "Sprout")
        XCTAssertEqual(LevelCurve.titleName(forLevel: 50), "Garden Legend")
    }

    func testLevelUpGrantsRewardCosmeticsAndTitle() {
        var a = PG.fresh()
        a.applyMatch(PG.match(PG.d(2026, 11, 18), scores: [80]), context: ctx)   // 140 XP: level 1
        XCTAssertTrue(a.isOwned("accent.fresh-leaf"))
        XCTAssertEqual(a.lobbyTitle(), nil)
        // Reach level 5 directly with a care-free bump through the engine's own path.
        let r = a.applyQuestXPForTest(1_000)
        XCTAssertEqual(a.level, 5)
        XCTAssertTrue(r.levelsGained.contains(5))
        XCTAssertTrue(a.isOwned("title.seedling"))
        XCTAssertEqual(a.lobbyTitle(), "Seedling")
    }
}

extension ProgressionArchive {
    /// Test-only: push XP through the same finish path as a real award.
    mutating func applyQuestXPForTest(_ amount: Int) -> ProgressionResult {
        // A care clean pays 30; use repeated distinct parts to reach the amount without touching internals.
        var total = ProgressionResult()
        let ctx = PG.context()
        var i = 0
        while total.xpGained < amount {
            let r = applyCare(CareEvent(date: PG.d(2026, 11, 18), kind: .partSwap, partID: "p\(i)"), context: ctx)
            total.awards += r.awards
            total.levelsGained += r.levelsGained
            total.levelRewards += r.levelRewards
            i += 1
        }
        return total
    }
}
