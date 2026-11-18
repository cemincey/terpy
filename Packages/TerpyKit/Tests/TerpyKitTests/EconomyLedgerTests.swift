import XCTest
@testable import TerpyKit

// Shared helpers for the Economy*Tests files.

/// UTC calendar, Monday weeks, so day and ISO-week boundaries are exact in tests.
let economyCalendar = CareCalendar.gregorian(timeZone: TimeZone(identifier: "UTC")!)

/// Monday 2026-11-16 10:00 UTC.
let economyEpoch: Date = economyCalendar.date(from: DateComponents(year: 2026, month: 11, day: 16, hour: 10))!

func makeEconomyTime(start: Double = 0) -> (EconomyTime, ManualClock) {
    let clock = ManualClock(start: start)
    return (EconomyTime(clock: clock, epoch: economyEpoch, calendar: economyCalendar), clock)
}

func makeHouse(seed: UInt64 = 7, config: EconomyConfig = .default) -> (House, ManualClock) {
    let (t, c) = makeEconomyTime()
    return (House(seed: seed, config: config, time: t), c)
}

let day: Double = 86_400

final class EconomyLedgerTests: XCTestCase {
    func testNewWalletStartsAt200AndIsConsistent() {
        let (h, _) = makeHouse()
        XCTAssertEqual(h.balance, 200)
        XCTAssertEqual(h.ledger.entries.count, 1)
        XCTAssertEqual(h.ledger.entries[0].kind, .start)
        XCTAssertTrue(h.ledger.isConsistent)
    }

    func testBalanceIsSumOfEntriesAndNeverNegative() {
        var l = EconomyLedger()
        let t = economyEpoch
        XCTAssertTrue(l.post(.start, amount: 30, reference: "a", at: t).isPosted)
        XCTAssertTrue(l.post(.slotsBet, amount: -25, reference: "b", at: t).isPosted)
        XCTAssertEqual(l.post(.slotsBet, amount: -6, reference: "c", at: t), .insufficientFunds(balance: 5, needed: 6))
        XCTAssertTrue(l.post(.slotsBet, amount: -5, reference: "d", at: t).isPosted)
        XCTAssertEqual(l.balance, 0)
        XCTAssertEqual(l.sumOfEntries, l.balance)
        XCTAssertEqual(l.entries.map(\.balanceAfter), [30, 5, 0])
        XCTAssertEqual(l.entries.map(\.id), [1, 2, 3])
        XCTAssertTrue(l.isConsistent)
        XCTAssertFalse(l.contains(reference: "c"))
    }

    func testPostingTheSameReferenceTwiceIsANoOp() {
        var l = EconomyLedger()
        let first = l.post(.weeklyQuest, amount: 40, reference: "q1", at: economyEpoch)
        let again = l.post(.weeklyQuest, amount: 40, reference: "q1", at: economyEpoch)
        XCTAssertTrue(first.isPosted)
        XCTAssertEqual(again, .duplicate(first.entry!))
        XCTAssertEqual(l.balance, 40)
        XCTAssertEqual(l.entries.count, 1)
    }

    func testZeroAmountEntriesAreAllowed() {
        var l = EconomyLedger()
        XCTAssertTrue(l.post(.wagerLoss, amount: 0, reference: "w", at: economyEpoch).isPosted)
        XCTAssertEqual(l.balance, 0)
    }

    func testLedgerDecodeRederivesBalanceAndRejectsOverdraft() throws {
        var l = EconomyLedger()
        l.post(.start, amount: 200, reference: "start", at: economyEpoch)
        l.post(.slotsBet, amount: -10, reference: "s", at: economyEpoch)
        let data = try JSONEncoder().encode(l)
        let back = try JSONDecoder().decode(EconomyLedger.self, from: data)
        XCTAssertEqual(back, l)
        XCTAssertEqual(back.balance, 190)
        XCTAssertTrue(back.contains(reference: "s"))

        // A hand-made file that overdraws, or repeats a reference, is refused.
        let bad = #"{"entries":[{"id":1,"time":0,"kind":"slotsBet","amount":-5,"balanceAfter":-5,"reference":"x"}]}"#
        XCTAssertThrowsError(try JSONDecoder().decode(EconomyLedger.self, from: Data(bad.utf8)))
        let dup = #"{"entries":[{"id":1,"time":0,"kind":"start","amount":5,"balanceAfter":5,"reference":"x"},{"id":2,"time":0,"kind":"start","amount":5,"balanceAfter":10,"reference":"x"}]}"#
        XCTAssertThrowsError(try JSONDecoder().decode(EconomyLedger.self, from: Data(dup.utf8)))
    }

    func testStipendTopsUpAtFirstOpenOfALocalDayOnly() throws {
        var cfg = EconomyConfig.default
        cfg.wallet.startBalance = 20
        var (h, clock) = makeHouse(config: cfg)
        let e = h.appOpened()
        XCTAssertEqual(e?.kind, .stipend)
        XCTAssertEqual(e?.amount, 30)
        XCTAssertEqual(h.balance, 50)
        XCTAssertNil(h.appOpened(), "second open the same day pays nothing")

        // Spend under the floor, then reopen later the same day: still nothing.
        try h.buyScratchCard()
        let afterCard = h.balance
        clock.advance(by: 3_600)
        XCTAssertNil(h.appOpened())
        XCTAssertEqual(h.balance, afterCard)

        // Next local day (UTC midnight passed): topped up only if under 50.
        clock.advance(by: day)
        let next = h.appOpened()
        if afterCard < 50 {
            XCTAssertEqual(next?.amount, 50 - afterCard)
            XCTAssertEqual(h.balance, 50)
        } else {
            XCTAssertNil(next)
        }
        XCTAssertTrue(h.ledger.isConsistent)
    }

    func testStipendNeverPaidWhenBalanceIsAtOrAboveFloor() {
        var (h, _) = makeHouse()
        XCTAssertNil(h.appOpened())
        XCTAssertEqual(h.balance, 200)
    }

    func testDayAndWeekKeysFollowTheInjectedClock() {
        let (t, clock) = makeEconomyTime()
        XCTAssertEqual(t.dayKey(), "2026-11-16")
        XCTAssertEqual(t.weekKey(), "2026-W47")
        clock.advance(by: 13 * 3_600) // 23:00 the same day
        XCTAssertEqual(t.dayKey(), "2026-11-16")
        clock.advance(by: 3_600) // 00:00 Tuesday
        XCTAssertEqual(t.dayKey(), "2026-11-17")
        clock.advance(by: 6 * day) // next Monday
        XCTAssertEqual(t.weekKey(), "2026-W48")
    }
}
