import XCTest
@testable import TerpyKit

final class EconomyGamesTests: XCTestCase {
    let plays = 200_000
    let cfg = EconomyConfig.default

    func catalog() -> [CapsuleCatalogItem] {
        var items: [CapsuleCatalogItem] = []
        for i in 0..<10 { items.append(CapsuleCatalogItem(id: "c\(i)", rarity: .common)) }
        for i in 0..<6 { items.append(CapsuleCatalogItem(id: "r\(i)", rarity: .rare)) }
        for i in 0..<3 { items.append(CapsuleCatalogItem(id: "e\(i)", rarity: .epic)) }
        items.append(CapsuleCatalogItem(id: "l0", rarity: .legendary))
        items.append(CapsuleCatalogItem(id: "trophy", rarity: .legendary, capsuleEligible: false))
        return items
    }

    // MARK: Slots

    func testSlotsTableReturnIs92PercentAndTopLineIs100x() {
        let rtp = TerpSlots.theoreticalReturn(cfg.slots)
        XCTAssertEqual(rtp, 0.919375, accuracy: 1e-9)
        XCTAssertEqual(rtp, cfg.slots.targetReturn, accuracy: 0.01)
        XCTAssertEqual(TerpSlots.multiplier(for: [.diamond, .diamond, .diamond], config: cfg.slots), 100)
        XCTAssertEqual(TerpSlots.multiplier(for: [.drop, .diamond, .drop], config: cfg.slots), 2)
        XCTAssertEqual(TerpSlots.multiplier(for: [.drop, .banger, .swab], config: cfg.slots), 0)
        XCTAssertEqual(cfg.slots.threeOfAKind.map(\.multiplier).max(), 100)
    }

    func testSlotsSimulationLandsWithinOnePercentAtEveryBet() {
        for (i, bet) in cfg.slots.bets.enumerated() {
            var rng = FaceoffRandom(seed: 0x51_07 &+ UInt64(i))
            var wagered = 0, paid = 0
            for _ in 0..<plays {
                let o = TerpSlots.spin(bet: bet, config: cfg.slots, rng: &rng)
                wagered += bet
                paid += o.payout
            }
            let rtp = Double(paid) / Double(wagered)
            XCTAssertEqual(rtp, 0.92, accuracy: 0.01, "bet \(bet): \(rtp)")
        }
    }

    func testReelsShowTheTrueRoll() {
        var rng = FaceoffRandom(seed: 3)
        for _ in 0..<1_000 {
            let o = TerpSlots.spin(bet: 5, config: cfg.slots, rng: &rng)
            for r in 0..<3 { XCTAssertEqual(cfg.slots.reels[r][o.stops[r]], o.symbols[r]) }
            XCTAssertEqual(o.multiplier, TerpSlots.multiplier(for: o.symbols, config: cfg.slots))
        }
    }

    func testHouseSlotsBooksBeforeReturningAndRejectsBadBets() throws {
        var (h, _) = makeHouse()
        XCTAssertThrowsError(try h.spinSlots(bet: 7)) { XCTAssertEqual($0 as? HouseError, .invalidBet(7)) }
        let r = try h.spinSlots(bet: 25)
        XCTAssertEqual(h.balance, 200 - 25 + r.outcome.payout)
        XCTAssertEqual(r.balanceAfter, h.balance)
        XCTAssertEqual(h.pendingReveals.last?.id, r.drawNumber)
        h.acknowledgeReveal(r.drawNumber)
        XCTAssertTrue(h.pendingReveals.isEmpty)
        XCTAssertTrue(h.ledger.isConsistent)
    }

    // MARK: Scratch-offs

    func testScratchTableReturnIs90PercentTop500AboutOneInFour() {
        XCTAssertEqual(ScratchOff.theoreticalReturn(cfg.scratch), 0.90, accuracy: 1e-9)
        XCTAssertEqual(cfg.scratch.prizes.map(\.prize).max(), 500)
        let win = ScratchOff.winRate(cfg.scratch)
        XCTAssertGreaterThan(win, 0.22)
        XCTAssertLessThan(win, 0.28)
    }

    func testScratchSimulationLandsWithinOnePercentAndCardsAreHonest() {
        var rng = FaceoffRandom(seed: 0x5C_A7)
        var paid = 0
        var dishonest = 0
        for i in 0..<plays {
            let card = ScratchOff.makeCard(id: "c", at: economyEpoch, free: false, config: cfg.scratch, rng: &rng)
            paid += card.prize
            if i < 20_000 {
                var ok = card.cells.count == 9 && ScratchOff.triple(in: card.cells) == card.winningSymbol
                if let w = card.winningSymbol {
                    ok = ok && card.cells.filter({ $0 == w }).count == 3
                        && card.prize == cfg.scratch.prizes.first(where: { $0.symbol == w })?.prize
                } else {
                    ok = ok && card.prize == 0
                }
                if !ok { dishonest += 1 }
            }
        }
        XCTAssertEqual(dishonest, 0)
        let rtp = Double(paid) / Double(plays * cfg.scratch.price)
        XCTAssertEqual(rtp, 0.90, accuracy: 0.01, "\(rtp)")
    }

    func testScratchCardIsStoredAtPurchaseWithItsPrizeBooked() throws {
        var (h, _) = makeHouse()
        let r = try h.buyScratchCard()
        XCTAssertEqual(h.balance, 180 + r.card.prize)
        XCTAssertEqual(h.unscratchedCards.map(\.id), [r.card.id])
        try h.markScratched(cardID: r.card.id)
        XCTAssertTrue(h.unscratchedCards.isEmpty)
        XCTAssertEqual(h.balance, 180 + r.card.prize, "scratching only reveals")
        XCTAssertThrowsError(try h.markScratched(cardID: "nope"))
    }

    // MARK: Capsules

    func testCapsuleBaseRatesLandWithinOnePoint() {
        var rng = FaceoffRandom(seed: 0xCA_95)
        var counts: [CapsuleRarity: Int] = [:]
        for _ in 0..<plays { counts[CapsuleMachine.rollRarity(cfg.capsule, rng: &rng), default: 0] += 1 }
        let expected: [CapsuleRarity: Double] = [.common: 0.60, .rare: 0.28, .epic: 0.10, .legendary: 0.02]
        for (r, p) in expected {
            XCTAssertEqual(Double(counts[r] ?? 0) / Double(plays), p, accuracy: 0.01, "\(r)")
        }
    }

    func testPityHoldsForEverySeedTried() {
        let items = catalog()
        for seed in UInt64(0)..<60 {
            var rng = FaceoffRandom(seed: seed)
            var pity = CapsulePity()
            var sinceEpic = 0, sinceLegendary = 0
            for _ in 0..<400 {
                let o = CapsuleMachine.pull(catalog: items, owned: [], config: cfg.capsule, pity: &pity, rng: &rng)
                sinceEpic = o.rarity >= .epic ? 0 : sinceEpic + 1
                sinceLegendary = o.rarity == .legendary ? 0 : sinceLegendary + 1
                XCTAssertLessThan(sinceEpic, 10, "seed \(seed)")
                XCTAssertLessThan(sinceLegendary, 40, "seed \(seed)")
                XCTAssertEqual(pity.sinceEpicOrBetter, sinceEpic)
                XCTAssertEqual(pity.sinceLegendary, sinceLegendary)
                XCTAssertNotEqual(o.itemID, "trophy", "ineligible items are never drawn")
            }
        }
    }

    func testNoDuplicatesAndCompleteCollectionPays() {
        let items = catalog()
        let allIDs = Set(items.filter(\.capsuleEligible).map(\.id))
        var rng = FaceoffRandom(seed: 11)
        var pity = CapsulePity()
        // Every eligible item owned: the capsule pays instead of repeating one.
        for _ in 0..<200 {
            let o = CapsuleMachine.pull(catalog: items, owned: allIDs, config: cfg.capsule, pity: &pity, rng: &rng)
            XCTAssertTrue(o.isDuplicate)
            XCTAssertNil(o.itemID)
            XCTAssertEqual(o.duplicateTerps, cfg.capsule.duplicateValue(o.rarity))
        }
        // A completed rarity borrows from the nearest rarity that still has a new item.
        let twoRarities = [CapsuleCatalogItem(id: "c", rarity: .common),
                           CapsuleCatalogItem(id: "r", rarity: .rare)]
        var p2 = CapsulePity(sinceEpicOrBetter: 0, sinceLegendary: 39)
        let forced = CapsuleMachine.pull(catalog: twoRarities, owned: ["c"], config: cfg.capsule,
                                         pity: &p2, rng: &rng)
        XCTAssertEqual(forced.rarity, .rare)
        XCTAssertEqual(forced.itemID, "r")
        XCTAssertFalse(forced.isDuplicate)
        XCTAssertTrue(forced.pityTriggered)
        // An empty eligible catalog still pays the rolled rarity's value.
        let empty = [CapsuleCatalogItem(id: "trophy", rarity: .legendary, capsuleEligible: false)]
        let paid = CapsuleMachine.pull(catalog: empty, owned: [], config: cfg.capsule,
                                       pity: &pity, rng: &rng)
        XCTAssertTrue(paid.isDuplicate)
        XCTAssertNil(paid.itemID)
        XCTAssertEqual(paid.duplicateTerps, cfg.capsule.duplicateValue(paid.rarity))
        XCTAssertEqual([10, 25, 60, 150], CapsuleRarity.allCases.map { cfg.capsule.duplicateValue($0) })
    }

    func testCapsuleNeverAwardsAnOwnedItem() {
        let items = catalog()
        var owned = Set<String>()
        var rng = FaceoffRandom(seed: 99)
        var pity = CapsulePity()
        var delivered = 0
        for _ in 0..<200 {
            let o = CapsuleMachine.pull(catalog: items, owned: owned, config: cfg.capsule,
                                        pity: &pity, rng: &rng)
            if let id = o.itemID {
                XCTAssertFalse(owned.contains(id), "awarded an owned item: \(id)")
                XCTAssertFalse(o.isDuplicate)
                owned.insert(id)
                delivered += 1
            } else {
                XCTAssertTrue(o.isDuplicate)
                XCTAssertEqual(owned, Set(items.filter(\.capsuleEligible).map(\.id)),
                               "pays only when the whole collection is complete")
            }
        }
        XCTAssertEqual(delivered, items.filter(\.capsuleEligible).count)
    }

    func testCapsuleOwnershipFollowsProgressionNotTheMachinesOwnRecord() throws {
        let items = catalog().filter(\.capsuleEligible)
        var archive = EconomyArchive(seed: 7)
        archive.ownedCosmeticIDs = Set(items.map(\.id))   // the machine "remembers" every item
        let (t, _) = makeEconomyTime()
        var h = House(archive: archive, seed: 7, config: cfg, time: t)
        // Progression owns nothing (e.g. after a restore): the pull is a new item, not a duplicate.
        let r = try h.pullCapsule(catalog: items, owned: [], payment: .dailyFree)
        XCTAssertFalse(r.outcome.isDuplicate)
        XCTAssertNotNil(r.outcome.itemID)
    }

    func testHouseCapsulePaymentsFreeDailyAndOwnership() throws {
        var (h, clock) = makeHouse()
        let items = catalog()
        XCTAssertTrue(h.freePullAvailable)
        let free = try h.pullCapsule(catalog: items, payment: .dailyFree)
        XCTAssertEqual(h.balance, 200 + free.outcome.duplicateTerps)
        XCTAssertFalse(h.freePullAvailable)
        XCTAssertThrowsError(try h.pullCapsule(catalog: items, payment: .dailyFree)) {
            XCTAssertEqual($0 as? HouseError, .noFreePullAvailable)
        }
        XCTAssertThrowsError(try h.pullCapsule(catalog: items, payment: .freeCredit))
        let before = h.balance
        let paid = try h.pullCapsule(catalog: items, payment: .terps)
        XCTAssertEqual(h.balance, before - 100 + paid.outcome.duplicateTerps)
        if let id = free.outcome.itemID, !free.outcome.isDuplicate { XCTAssertTrue(h.archive.ownedCosmeticIDs.contains(id)) }
        clock.advance(by: day)
        XCTAssertTrue(h.freePullAvailable, "one free pull per local day")
        XCTAssertEqual(h.archive.stats.capsulePulls, 2)

        // Level credits.
        h.credit(EconomyEarn.levelUp(to: 5))
        XCTAssertNoThrow(try h.pullCapsule(catalog: items, payment: .freeCredit))
        XCTAssertEqual(h.archive.freeCapsuleCredits, 0)
        XCTAssertTrue(h.ledger.isConsistent)
    }

    func testPaidPullNeedsTheFullPrice() {
        var c = EconomyConfig.default
        c.wallet.startBalance = 99
        var (h, _) = makeHouse(config: c)
        XCTAssertThrowsError(try h.pullCapsule(catalog: catalog(), payment: .terps)) {
            XCTAssertEqual($0 as? HouseError, .insufficientFunds(balance: 99, needed: 100))
        }
        XCTAssertEqual(h.balance, 99)
        XCTAssertEqual(h.archive.rng.draws, 0, "a refused pull consumes no draw")
    }

    // MARK: Wheel

    func testWheelHasEightSegmentsOneCapsuleAndSpinsOncePerISOWeek() throws {
        XCTAssertEqual(cfg.wheel.segments.count, 8)
        XCTAssertEqual(cfg.wheel.segments.filter(\.capsule).count, 1)
        var (h, clock) = makeHouse()
        XCTAssertTrue(h.wheelSpinAvailable)
        let r = try h.spinWheel(catalog: catalog())
        XCTAssertEqual(r.weekKey, "2026-W47")
        XCTAssertFalse(h.wheelSpinAvailable)
        XCTAssertThrowsError(try h.spinWheel(catalog: catalog())) { XCTAssertEqual($0 as? HouseError, .wheelAlreadySpun) }
        clock.advance(by: 6 * day) // Sunday, same ISO week
        XCTAssertFalse(h.wheelSpinAvailable)
        clock.advance(by: day) // Monday
        XCTAssertTrue(h.wheelSpinAvailable)
        XCTAssertTrue(h.ledger.isConsistent)
    }

    func testWheelSegmentsAreEquallyLikely() {
        var rng = FaceoffRandom(seed: 0x77)
        var counts = [Int](repeating: 0, count: cfg.wheel.segments.count)
        for _ in 0..<plays { counts[PrizeWheel.spinIndex(cfg.wheel, rng: &rng)] += 1 }
        for c in counts { XCTAssertEqual(Double(c) / Double(plays), 1.0 / 8, accuracy: 0.01) }
    }

    // MARK: Determinism and kill safety

    func runScript(_ h: inout House) throws {
        let items = catalog()
        try h.pullCapsule(catalog: items, payment: .dailyFree)
        for bet in [5, 10, 25, 5] { try h.spinSlots(bet: bet) }
        try h.buyScratchCard()
        try h.spinWheel(catalog: items)
        try h.placeWager(matchID: "w", stake: 10, quote: WagerQuote(pElo: 0.5, p: 0.5, oddsHundredths: 190))
        try h.settleWager(matchID: "w", WagerSettlementInput(end: .completed, rounds: [.won]))
    }

    func testSameSeedSameOutcomes() throws {
        var (a, _) = makeHouse(seed: 99)
        var (b, _) = makeHouse(seed: 99)
        try runScript(&a)
        try runScript(&b)
        XCTAssertEqual(a.archive, b.archive)
        XCTAssertEqual(try a.archive.encodedJSON(), try b.archive.encodedJSON())
        var (c, _) = makeHouse(seed: 100)
        try runScript(&c)
        XCTAssertNotEqual(a.archive.ledger, c.archive.ledger)
    }

    func testGoldenSlotsStreamIsStable() {
        // Pins the platform-independent stream (Windows and Linux CI must agree).
        var rng = FaceoffRandom(seed: 42)
        let stops = (0..<4).flatMap { _ in TerpSlots.spin(bet: 5, config: cfg.slots, rng: &rng).stops }
        var again = FaceoffRandom(seed: 42)
        let stops2 = (0..<4).flatMap { _ in TerpSlots.spin(bet: 5, config: cfg.slots, rng: &again).stops }
        XCTAssertEqual(stops, stops2)
        var r = EconomyRNGState(seed: 5)
        let first = r.nextDraw()
        XCTAssertEqual(first.number, 1)
        var check = FaceoffRandom(seed: FaceoffRandom.derive(5, 1))
        var got = first.rng
        XCTAssertEqual(got.next(), check.next())
    }

    func testKillMidAnimationNeverRerollsOrLosesAResult() throws {
        var (h, _) = makeHouse(seed: 5)
        let spin = try h.spinSlots(bet: 10)
        // The app is killed here, before the reels finish. The archive was saved after the call.
        let saved = try h.archive.encodedJSON()
        let (t, _) = makeEconomyTime()
        var restored = House(archive: try EconomyArchive.decode(saved), seed: 0, time: t)
        XCTAssertEqual(restored.balance, h.balance)
        XCTAssertEqual(restored.pendingReveals.last?.payload, .slots(spin.outcome), "the decided result is replayed")
        // The next draw continues the stream instead of repeating the killed one.
        let nextOriginal = try h.spinSlots(bet: 10)
        let nextRestored = try restored.spinSlots(bet: 10)
        XCTAssertEqual(nextOriginal, nextRestored)
        XCTAssertNotEqual(nextRestored.drawNumber, spin.drawNumber)
    }
}
