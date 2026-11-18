import XCTest
@testable import TerpyKit

/// §5.2: Daily streak with freezes and pause, ISO-week quest seeding and evaluation.
final class ProgressionStreakQuestTests: XCTestCase {
    let cal = PG.cal

    func done(_ s: inout StreakState, _ y: Int, _ m: Int, _ d: Int, breaks: [ToleranceBreak] = []) {
        DailyStreak.complete(&s, day: PG.key(y, m, d), breaks: breaks, calendar: cal)
    }

    // MARK: Streak

    func testConsecutiveDaysBuildTheStreak() {
        var s = StreakState()
        done(&s, 2026, 11, 16)
        done(&s, 2026, 11, 17)
        done(&s, 2026, 11, 18)
        XCTAssertEqual(s.current, 3)
        XCTAssertEqual(s.best, 3)
        XCTAssertFalse(DailyStreak.complete(&s, day: PG.key(2026, 11, 18), breaks: [], calendar: cal))   // same day twice
        XCTAssertEqual(s.current, 3)
    }

    func testFreezesAreSpentAutomaticallyOnMissedDays() {
        var s = StreakState()
        done(&s, 2026, 11, 16)   // Monday
        done(&s, 2026, 11, 17)
        XCTAssertEqual(s.freezes, 2)
        done(&s, 2026, 11, 20)   // missed Wed and Thu: both frozen
        XCTAssertEqual(s.current, 3)
        XCTAssertEqual(s.freezes, 0)
        XCTAssertEqual(s.frozenDays, [PG.key(2026, 11, 18), PG.key(2026, 11, 19)])
        // Weekend missed with no freezes left: the streak resets.
        done(&s, 2026, 11, 23)
        XCTAssertEqual(s.current, 1)
        XCTAssertEqual(s.best, 3)
    }

    func testFreezesRefillEveryMonday() {
        var s = StreakState()
        done(&s, 2026, 11, 13)   // Friday, week 46
        // Saturday and Sunday missed use both freezes; Monday's miss draws from the refilled pair.
        done(&s, 2026, 11, 17)   // Tuesday, week 47
        XCTAssertEqual(s.current, 2)   // Fri, then Sat/Sun/Mon frozen... but Fri->Tue is 3 misses: Sat, Sun, Mon
        XCTAssertEqual(s.freezes, 1)   // 2 (week 46) spent on Sat+Sun, refilled to 2 on Monday, 1 spent
        XCTAssertEqual(s.freezeWeekKey, "2026-W47")
    }

    func testRefillToTwoNotAccumulate() {
        var s = StreakState()
        done(&s, 2026, 11, 16)
        DailyStreak.settle(&s, today: PG.key(2026, 11, 23), breaks: [], calendar: cal)   // a Monday later
        XCTAssertLessThanOrEqual(s.freezes, DailyStreak.freezesPerWeek)
    }

    func testStreakIsPausedNotLostDuringToleranceBreak() {
        var s = StreakState()
        done(&s, 2026, 11, 16)
        let running = ToleranceBreak(startedAt: PG.d(2026, 11, 17, 8), plannedDays: 14)
        DailyStreak.settle(&s, today: PG.key(2026, 11, 24), breaks: [running], calendar: cal)
        XCTAssertEqual(s.current, 1)
        XCTAssertEqual(s.freezes, 2)   // nothing spent while paused
        let status = DailyStreak.status(s, today: PG.key(2026, 11, 24), breaks: [running], calendar: cal)
        XCTAssertTrue(status.isPaused)
        XCTAssertEqual(status.current, 1)
        // Break ends on the 24th; the streak resumes: completing on the 25th continues it.
        let ended = ToleranceBreak(startedAt: PG.d(2026, 11, 17, 8), plannedDays: 14, endedAt: PG.d(2026, 11, 24, 20))
        done(&s, 2026, 11, 25, breaks: [ended])
        XCTAssertEqual(s.current, 2)
    }

    func testAfterABreakEndsMissedDaysCostFreezesAgain() {
        var s = StreakState()
        done(&s, 2026, 11, 16)
        let ended = ToleranceBreak(startedAt: PG.d(2026, 11, 17), endedAt: PG.d(2026, 11, 18))
        DailyStreak.settle(&s, today: PG.key(2026, 11, 22), breaks: [ended], calendar: cal)   // 19, 20, 21 missed after the break
        XCTAssertEqual(s.freezes, 0)       // two spent
        XCTAssertEqual(s.current, 0)       // third missed day broke it
    }

    func testStatusDoesNotMutate() {
        var s = StreakState()
        done(&s, 2026, 11, 16)
        let copy = s
        _ = DailyStreak.status(s, today: PG.key(2026, 11, 30), breaks: [], calendar: cal)
        XCTAssertEqual(s, copy)
    }

    func testFreezeSpentEarnsFrostSaverThroughTheArchive() {
        var a = ProgressionArchive()
        let ctx = PG.context()
        a.applyMatch(PG.match(PG.d(2026, 11, 16), mode: .daily, scores: [70], dailyKey: PG.key(2026, 11, 16)), context: ctx)
        let r = a.refresh(context: ctx, now: PG.d(2026, 11, 18))   // Tuesday missed: frozen on settle
        XCTAssertEqual(r.freezesSpent, 1)
        XCTAssertTrue(a.earnedStickerIDs.contains("frost-saver"))
    }

    // MARK: ISO weeks and quest seeding

    func testISOWeekKeys() {
        XCTAssertEqual(DayKey.weekKey(PG.d(2026, 11, 18), calendar: cal), "2026-W47")
        XCTAssertEqual(DayKey.weekKey(PG.d(2026, 1, 1), calendar: cal), "2026-W01")
        XCTAssertEqual(DayKey.weekKey(PG.d(2025, 12, 29), calendar: cal), "2026-W01")   // Monday of ISO week 1
        XCTAssertEqual(DayKey.weekKey(PG.d(2027, 1, 3), calendar: cal), "2026-W53")
        XCTAssertEqual(DayKey.weekKey(PG.d(2026, 11, 22, 23), calendar: cal), "2026-W47")   // Sunday
        XCTAssertEqual(DayKey.weekKey(PG.d(2026, 11, 23, 0), calendar: cal), "2026-W48")    // Monday
        // A Sunday-start calendar must not change the ISO key.
        var us = Calendar(identifier: .gregorian)
        us.timeZone = PG.tz
        us.firstWeekday = 1
        XCTAssertEqual(DayKey.weekKey(PG.d(2026, 11, 22), calendar: us), "2026-W47")
    }

    func testQuestsAreSeededByWeekAndStableOnReinstall() {
        let a = WeeklyQuests.templates(forWeekKey: "2026-W47").map(\.id)
        let b = WeeklyQuests.templates(forWeekKey: "2026-W47").map(\.id)
        XCTAssertEqual(a, b)
        // "Reinstall": a brand new archive rotates to the same board for the same week.
        var x = ProgressionArchive()
        var y = ProgressionArchive()
        x.refresh(context: PG.context(), now: PG.d(2026, 11, 18))
        y.refresh(context: PG.context(), now: PG.d(2026, 11, 20))
        XCTAssertEqual(x.quests.quests.map(\.id), y.quests.quests.map(\.id))
        XCTAssertEqual(x.quests.weekKey, "2026-W47")
        // Different weeks give different boards (over a year, many distinct ones).
        let boards = Set((1...52).map { WeeklyQuests.templates(forWeekKey: "2026-W" + CareCalendar.pad($0, 2)).map(\.id) })
        XCTAssertGreaterThan(boards.count, 20)
    }

    func testEveryWeeksBoardIsThreeDistinctTechniqueOrCareQuestsCompletableInOneOrTwoMatches() {
        for w in 1...53 {
            let t = WeeklyQuests.templates(forWeekKey: "2026-W" + CareCalendar.pad(w, 2))
            XCTAssertEqual(t.count, WeeklyQuests.perWeek)
            XCTAssertEqual(Set(t.map(\.id)).count, 3)
            XCTAssertGreaterThanOrEqual(t.filter { $0.category == .technique }.count, 2)
            XCTAssertTrue(t.allSatisfy { $0.target >= 1 && $0.target <= 2 })
        }
    }

    func testBoardRotatesOnANewISOWeek() {
        var a = ProgressionArchive()
        let ctx = PG.context()
        a.refresh(context: ctx, now: PG.d(2026, 11, 22))
        let w47 = a.quests.weekKey
        a.refresh(context: ctx, now: PG.d(2026, 11, 23))
        XCTAssertNotEqual(a.quests.weekKey, w47)
        XCTAssertEqual(a.quests.weekKey, "2026-W48")
    }

    func board(_ ids: [String], week: String = "2026-W47") -> QuestBoard {
        let states: [QuestState] = ids.map { id in
            let t = WeeklyQuests.template(id)!
            return QuestState(id: id, title: t.title, category: t.category, progress: 0, target: t.target, completed: false)
        }
        return QuestBoard(weekKey: week, quests: states)
    }

    func testQuestCompletionPaysOneTwentyAndClearsTheBoard() {
        var a = ProgressionArchive()
        let ctx = PG.context()
        a.refresh(context: ctx, now: PG.d(2026, 11, 18))
        a.quests = board(["new-bot", "round-85", "swap-on-schedule"])
        // Beat a never-beaten bot with an 88 round.
        let r1 = a.applyMatch(PG.match(PG.d(2026, 11, 18), scores: [88]), context: ctx)
        XCTAssertEqual(Set(r1.completedQuests), ["new-bot", "round-85"])
        XCTAssertEqual(PG.amount(r1, .weeklyQuest), 240)
        XCTAssertFalse(r1.boardCleared)
        let r2 = a.applyCare(CareEvent(date: PG.d(2026, 11, 18), kind: .partSwap, partID: "atomizer"), context: ctx)
        XCTAssertEqual(r2.completedQuests, ["swap-on-schedule"])
        XCTAssertTrue(r2.boardCleared)
        XCTAssertEqual(a.stats.boardsCleared, 1)
        XCTAssertTrue(a.earnedStickerIDs.contains("quest-board-cleared"))
        // Completed quests do not pay twice.
        let r3 = a.applyMatch(PG.match(PG.d(2026, 11, 18), scores: [90]), context: ctx)
        XCTAssertEqual(PG.amount(r3, .weeklyQuest), 0)
    }

    func testRepeatedMatchIDPaysNothingTwice() throws {
        var a = ProgressionArchive()
        let ctx = PG.context()
        a.refresh(context: ctx, now: PG.d(2026, 11, 18))
        let m = PG.match(PG.d(2026, 11, 18), scores: [88])
        let first = a.applyMatch(m, context: ctx)
        XCTAssertGreaterThan(first.xpGained, 0)
        let xp = a.xp
        let counted = a.dayLedger.matchesCounted
        let again = a.applyMatch(m, context: ctx)
        XCTAssertEqual(again, ProgressionResult())
        XCTAssertEqual(a.xp, xp)
        XCTAssertEqual(a.dayLedger.matchesCounted, counted)
        // Survives a save and load, and old archives without the field decode empty.
        let back = try ProgressionArchive.decode(from: a.encoded())
        XCTAssertEqual(back.appliedMatchIDs, [m.id])
        let old = try ProgressionArchive.decode(from: Data("{\"xp\":5}".utf8))
        XCTAssertEqual(old.appliedMatchIDs, [])
    }

    func testAppliedMatchIDsAreBounded() {
        var a = ProgressionArchive()
        let ctx = PG.context()
        a.refresh(context: ctx, now: PG.d(2026, 11, 18))
        var m = PG.match(PG.d(2026, 11, 18), scores: [80])
        for i in 0..<(ProgressionArchive.appliedMatchIDLimit + 10) {
            m.id = "m\(i)"
            a.applyMatch(m, context: ctx)
        }
        XCTAssertEqual(a.appliedMatchIDs.count, ProgressionArchive.appliedMatchIDLimit)
        XCTAssertEqual(a.appliedMatchIDs.last, "m\(ProgressionArchive.appliedMatchIDLimit + 9)")
    }

    func testNeverBeatenBotUsesThePreMatchBeatenSet() {
        var a = ProgressionArchive()
        let ctx = PG.context()
        a.refresh(context: ctx, now: PG.d(2026, 11, 18))
        a.quests = board(["new-bot"])
        a.applyMatch(PG.match(PG.d(2026, 11, 18), scores: [70], result: .loss), context: ctx)
        XCTAssertFalse(a.quests.quests[0].completed)
        a.applyMatch(PG.match(PG.d(2026, 11, 18), scores: [70], result: .win), context: ctx)
        XCTAssertTrue(a.quests.quests[0].completed)
    }

    func testSteadyHandQuestNeedsAWonSmoothRound() {
        var a = ProgressionArchive()
        let ctx = PG.context()
        a.refresh(context: ctx, now: PG.d(2026, 11, 18))
        a.quests = board(["steady-hand-smooth"])
        let weak: [RoundSummary] = [RoundSummary(round: 1, score: 70, smoothness: 19)]
        a.applyMatch(PG.match(PG.d(2026, 11, 18), mode: .steadyHand, rounds: weak), context: ctx)
        XCTAssertFalse(a.quests.quests[0].completed)
        let good: [RoundSummary] = [RoundSummary(round: 1, score: 70, smoothness: 21)]
        a.applyMatch(PG.match(PG.d(2026, 11, 18), mode: .steadyHand, rounds: good), context: ctx)
        XCTAssertTrue(a.quests.quests[0].completed)
    }

    func testTwoRoundQuestsProgressAcrossMatchesAndCap() {
        var a = ProgressionArchive()
        let ctx = PG.context()
        a.refresh(context: ctx, now: PG.d(2026, 11, 18))
        a.quests = board(["two-quiet-rounds"])
        let one: [RoundSummary] = [RoundSummary(round: 1, score: 70, easeOffWarnings: 0)]
        a.applyMatch(PG.match(PG.d(2026, 11, 18), rounds: one), context: ctx)
        XCTAssertEqual(a.quests.quests[0].progress, 1)
        a.applyMatch(PG.match(PG.d(2026, 11, 18), rounds: one), context: ctx)
        XCTAssertTrue(a.quests.quests[0].completed)
        XCTAssertEqual(a.quests.quests[0].progress, 2)
    }

    func testCleanOnScheduleQuestNeedsAPaidClean() {
        var a = ProgressionArchive()
        let ctx = PG.context()
        a.refresh(context: ctx, now: PG.d(2026, 11, 18))
        a.quests = board(["clean-on-schedule"])
        a.applyCare(CareEvent(date: PG.d(2026, 11, 18), kind: .clean, dueDate: nil), context: ctx)
        XCTAssertFalse(a.quests.quests[0].completed)
        a.applyCare(CareEvent(date: PG.d(2026, 11, 18), kind: .clean, dueDate: PG.d(2026, 11, 17)), context: ctx)
        XCTAssertTrue(a.quests.quests[0].completed)
    }
}
