import Foundation

public enum HouseError: Error, Sendable, Equatable {
    case insufficientFunds(balance: Int, needed: Int)
    /// Ghost matches and Keep-it-close matches can't be wagered on (§6.3).
    case wageringUnavailable
    case dailyWagerLimitReached
    case stakeNotATier(Int)
    case stakeOverLimit(stake: Int, limit: Int)
    case wagerAlreadyPlaced
    case noOpenWager
    case doubleOrNothingUnavailable
    case invalidBet(Int)
    case noFreePullAvailable
    case wheelAlreadySpun
    case noFreeScratchCard
    case unknownCard
}

public enum CapsulePayment: String, Codable, Sendable {
    /// The one free pull of the local day.
    case dailyFree
    /// A free pull from a level reward.
    case freeCredit
    /// 100 Terps.
    case terps
}

public struct CapsulePullResult: Sendable, Equatable {
    public let drawNumber: UInt64
    public let payment: CapsulePayment
    public let outcome: CapsuleOutcome
    public let balanceAfter: Int
}

public struct WheelSpinResult: Sendable, Equatable {
    public let drawNumber: UInt64
    public let weekKey: String
    public let outcome: WheelOutcome
    public let balanceAfter: Int
}

public struct SlotsSpinResult: Sendable, Equatable {
    public let drawNumber: UInt64
    public let outcome: SlotsOutcome
    public let balanceAfter: Int
}

public struct ScratchPurchaseResult: Sendable, Equatable {
    public let drawNumber: UInt64
    public let card: ScratchCard
    public let balanceAfter: Int
}

/// The House engine (§6): wallet, wagers, prop bets, capsule machine, weekly wheel, slots and
/// scratch-offs over one append-only ledger. A value type: the app keeps one in a @MainActor
/// store and persists `archive` after every call. Every game call debits, rolls and books the
/// result before returning, so the animation only ever shows a decided outcome (§6.1 rule 5).
/// Nothing here starts heat, reads the device, or pays for use (§7).
public struct House: Sendable {
    public private(set) var archive: EconomyArchive
    public let config: EconomyConfig
    public let time: EconomyTime

    /// Restore from `archive`, or start a new wallet (start balance) seeded with `seed`.
    public init(archive: EconomyArchive? = nil, seed: UInt64, config: EconomyConfig = .default, time: EconomyTime) {
        self.config = config
        self.time = time
        if let archive {
            self.archive = archive
        } else {
            var a = EconomyArchive(seed: seed)
            if config.wallet.startBalance > 0 {
                a.ledger.post(.start, amount: config.wallet.startBalance, reference: "start", at: time.now)
            }
            self.archive = a
        }
    }

    public var balance: Int { archive.ledger.balance }
    public var ledger: EconomyLedger { archive.ledger }

    // MARK: Wallet

    /// Call at every app open. At the first open of a local day, tops a balance under the
    /// floor up to it (§6.2). Returns the stipend entry when one was paid.
    @discardableResult
    public mutating func appOpened() -> LedgerEntry? {
        let today = time.dayKey()
        guard archive.lastOpenDayKey != today else { return nil }
        archive.lastOpenDayKey = today
        let floor = config.wallet.stipendFloor
        guard balance < floor else { return nil }
        return archive.ledger.post(.stipend, amount: floor - balance, reference: "stipend:\(today)", at: time.now).entry
    }

    /// Post an earn line (idempotent by its reference). Capsule grants are added only when the
    /// line is new.
    @discardableResult
    public mutating func credit(_ line: EarnLine) -> LedgerPostResult {
        let r = archive.ledger.post(line.kind, amount: Swift.max(0, line.terps), reference: line.reference, at: time.now)
        if r.isPosted { archive.freeCapsuleCredits += Swift.max(0, line.capsules) }
        return r
    }

    @discardableResult
    public mutating func credit(_ lines: [EarnLine]) -> [LedgerPostResult] { lines.map { credit($0) } }

    /// A completed Daily: its Terps plus one free scratch card (once per local day).
    @discardableResult
    public mutating func dailyCompleted(streak: Int, dayKey: String? = nil) -> LedgerPostResult {
        let day = dayKey ?? time.dayKey()
        let r = credit(EconomyEarn.dailyChallenge(dayKey: day, streak: streak, config: config.earn))
        if !archive.freeScratchDayKeys.contains(day) {
            archive.freeScratchDayKeys.append(day)
            if archive.freeScratchDayKeys.count > 60 { archive.freeScratchDayKeys.removeFirst(archive.freeScratchDayKeys.count - 60) }
            archive.freeScratchCredits += 1
        }
        return r
    }

    // MARK: Wagers (§6.3)

    public func wagersPlaced(onDay dayKey: String) -> Int {
        archive.openWagers.filter { $0.dayKey == dayKey }.count
            + archive.wagerHistory.filter { $0.wager.dayKey == dayKey }.count
    }

    public var wagersRemainingToday: Int {
        Swift.max(0, config.wager.wagersPerDay - wagersPlaced(onDay: time.dayKey()))
    }

    public var allowedStakes: [Int] { WagerOdds.allowedStakes(balance: balance, config: config.wager) }

    public func openWager(matchID: String) -> HouseWager? { archive.openWagers.first { $0.matchID == matchID } }

    public func wagerRecord(matchID: String) -> WagerRecord? { archive.wagerHistory.last { $0.wager.matchID == matchID } }

    private func hasWager(_ matchID: String) -> Bool {
        openWager(matchID: matchID) != nil || wagerRecord(matchID: matchID) != nil
    }

    /// Place a wager (and optional prop bet) before a match. Debits the stakes now.
    @discardableResult
    public mutating func placeWager(matchID: String, stake: Int, quote: WagerQuote, prop: PropBetRequest? = nil,
                                    context: WagerMatchContext = WagerMatchContext()) throws -> HouseWager {
        let w = config.wager
        guard !context.isGhost, !context.keepItClose else { throw HouseError.wageringUnavailable }
        guard !hasWager(matchID) else { throw HouseError.wagerAlreadyPlaced }
        guard wagersRemainingToday > 0 else { throw HouseError.dailyWagerLimitReached }
        guard w.stakeTiers.contains(stake) else { throw HouseError.stakeNotATier(stake) }
        if let prop, !w.stakeTiers.contains(prop.stake) { throw HouseError.stakeNotATier(prop.stake) }
        let total = stake + (prop?.stake ?? 0)
        let limit = WagerOdds.maxStake(balance: balance, config: w)
        guard total <= limit else { throw HouseError.stakeOverLimit(stake: total, limit: limit) }
        guard total <= balance else { throw HouseError.insufficientFunds(balance: balance, needed: total) }

        let propBet: PropBet? = prop.map { req in
            switch req.kind {
            case .over, .under:
                return PropBet(kind: req.kind, stake: req.stake, oddsHundredths: WagerOdds.hundredths(w.overUnderPayout),
                               line: WagerOdds.overUnderLine(recentCountedScores: req.recentCountedScores, config: w))
            case .cleanSheet:
                return PropBet(kind: req.kind, stake: req.stake, oddsHundredths: WagerOdds.hundredths(w.cleanSheetPayout), line: nil)
            case .sweep:
                return PropBet(kind: req.kind, stake: req.stake, oddsHundredths: WagerOdds.sweepHundredths(p: quote.p, config: w), line: nil)
            }
        }
        let wager = HouseWager(matchID: matchID, placedAt: time.now, dayKey: time.dayKey(), stake: stake, quote: quote,
                               isDoubleOrNothing: false, prop: propBet)
        try book(wager)
        return wager
    }

    /// Stake for "Rematch, double or nothing" after `previousMatchID`, or `nil` when it is not
    /// offered: the previous wager must be a settled win that was not itself a double or
    /// nothing and not already restaked, and a wager must be left today.
    public func doubleOrNothingStake(after previousMatchID: String) -> Int? {
        guard let rec = wagerRecord(matchID: previousMatchID), rec.settlement.result == .won,
              !rec.wager.isDoubleOrNothing, !rec.doubledOrNothing, wagersRemainingToday > 0 else { return nil }
        let stake = rec.settlement.credited
        return stake > 0 && stake <= balance ? stake : nil
    }

    /// Stake exactly the previous winnings on the rematch, exempt from tiers and the 25 % rule.
    /// Counts toward the daily wager limit, so a chain is never longer than two.
    @discardableResult
    public mutating func placeDoubleOrNothing(after previousMatchID: String, matchID: String, quote: WagerQuote,
                                              context: WagerMatchContext = WagerMatchContext()) throws -> HouseWager {
        guard !context.isGhost, !context.keepItClose else { throw HouseError.wageringUnavailable }
        guard !hasWager(matchID) else { throw HouseError.wagerAlreadyPlaced }
        guard wagersRemainingToday > 0 else { throw HouseError.dailyWagerLimitReached }
        guard let stake = doubleOrNothingStake(after: previousMatchID),
              let idx = archive.wagerHistory.lastIndex(where: { $0.wager.matchID == previousMatchID }) else {
            throw HouseError.doubleOrNothingUnavailable
        }
        let wager = HouseWager(matchID: matchID, placedAt: time.now, dayKey: time.dayKey(), stake: stake, quote: quote,
                               isDoubleOrNothing: true, prop: nil)
        try book(wager)
        archive.wagerHistory[idx].doubledOrNothing = true
        return wager
    }

    private mutating func book(_ wager: HouseWager) throws {
        var ledger = archive.ledger
        let total = wager.stake + (wager.prop?.stake ?? 0)
        guard total <= ledger.balance else { throw HouseError.insufficientFunds(balance: ledger.balance, needed: total) }
        ledger.post(.wagerStake, amount: -wager.stake, reference: "wager:\(wager.matchID):stake", at: wager.placedAt)
        if let prop = wager.prop {
            ledger.post(.propStake, amount: -prop.stake, reference: "wager:\(wager.matchID):prop", at: wager.placedAt)
        }
        archive.ledger = ledger
        archive.openWagers.append(wager)
        archive.stats.totalWagered += total
        archive.stats.wagersPlaced += 1
    }

    /// Settle the match's wager as played. Idempotent: settling the same match again returns
    /// the first settlement and pays nothing more.
    @discardableResult
    public mutating func settleWager(matchID: String, _ input: WagerSettlementInput) throws -> WagerSettlement {
        if let rec = wagerRecord(matchID: matchID) { return rec.settlement }
        guard let i = archive.openWagers.firstIndex(where: { $0.matchID == matchID }) else { throw HouseError.noOpenWager }
        let wager = archive.openWagers[i]
        let now = time.now
        let s = WagerSettlementRules.settle(wager, input, at: now)
        let mainKind: LedgerKind
        switch s.result {
        case .won: mainKind = .wagerWin
        case .drawn, .refunded: mainKind = .wagerRefund
        case .lost: mainKind = .wagerLoss
        }
        archive.ledger.post(mainKind, amount: s.credited, reference: "wager:\(matchID):settle", at: now)
        if let pr = s.propResult {
            let k: LedgerKind
            switch pr {
            case .won: k = .propWin
            case .push, .refunded: k = .propRefund
            case .lost: k = .propLoss
            }
            archive.ledger.post(k, amount: s.propCredited, reference: "wager:\(matchID):propSettle", at: now)
        }
        if s.result == .won { archive.stats.noteWin(s.credited) }
        if s.propResult == .won { archive.stats.noteWin(s.propCredited) }
        archive.openWagers.remove(at: i)
        archive.wagerHistory.append(WagerRecord(wager: wager, settlement: s, doubledOrNothing: false))
        if archive.wagerHistory.count > EconomyArchive.historyCap {
            archive.wagerHistory.removeFirst(archive.wagerHistory.count - EconomyArchive.historyCap)
        }
        return s
    }

    // MARK: Capsule machine (§6.4)

    public var freePullAvailable: Bool { freePullsLeftToday > 0 }

    public var freePullsLeftToday: Int {
        let used = archive.freePullDayKey == time.dayKey() ? archive.freePullsUsedToday : 0
        return Swift.max(0, config.capsule.freePullsPerDay - used)
    }

    public var capsulePity: CapsulePity { archive.capsulePity }

    /// Pull once. `owned` is the owner's collection (unioned with ids won here).
    @discardableResult
    public mutating func pullCapsule(catalog: [CapsuleCatalogItem], owned: Set<String> = [],
                                     payment: CapsulePayment) throws -> CapsulePullResult {
        switch payment {
        case .dailyFree: guard freePullAvailable else { throw HouseError.noFreePullAvailable }
        case .freeCredit: guard archive.freeCapsuleCredits > 0 else { throw HouseError.noFreePullAvailable }
        case .terps:
            guard balance >= config.capsule.price else {
                throw HouseError.insufficientFunds(balance: balance, needed: config.capsule.price)
            }
        }
        let now = time.now
        let draw = archive.rng.nextDraw()
        let n = draw.number
        var rng = draw.rng
        switch payment {
        case .dailyFree:
            let today = time.dayKey()
            if archive.freePullDayKey != today {
                archive.freePullDayKey = today
                archive.freePullsUsedToday = 0
            }
            archive.freePullsUsedToday += 1
        case .freeCredit:
            archive.freeCapsuleCredits -= 1
        case .terps:
            archive.ledger.post(.capsulePull, amount: -config.capsule.price, reference: "capsule:\(n):pay", at: now)
        }
        let outcome = resolveCapsule(catalog: catalog, owned: owned, reference: "capsule:\(n):dup", rng: &rng, at: now)
        archive.stats.capsulePulls += 1
        addReveal(HouseReveal(id: n, time: now, payload: .capsule(outcome)))
        return CapsulePullResult(drawNumber: n, payment: payment, outcome: outcome, balanceAfter: balance)
    }

    /// `owned` is the Progression collection alone: the machine's own `ownedCosmeticIDs` is only a record of
    /// what it handed out, so an item lost in a restore can be won again.
    private mutating func resolveCapsule(catalog: [CapsuleCatalogItem], owned: Set<String>, reference: String,
                                         rng: inout FaceoffRandom, at now: Date) -> CapsuleOutcome {
        var pity = archive.capsulePity
        let outcome = CapsuleMachine.pull(catalog: catalog, owned: owned,
                                          config: config.capsule, pity: &pity, rng: &rng)
        archive.capsulePity = pity
        if outcome.isDuplicate {
            archive.ledger.post(.capsuleDuplicate, amount: outcome.duplicateTerps, reference: reference, at: now)
        } else if let id = outcome.itemID {
            archive.ownedCosmeticIDs.insert(id)
        }
        return outcome
    }

    // MARK: Weekly wheel (§6.4)

    public var wheelSpinAvailable: Bool { archive.lastWheelWeekKey != time.weekKey() }

    @discardableResult
    public mutating func spinWheel(catalog: [CapsuleCatalogItem], owned: Set<String> = []) throws -> WheelSpinResult {
        let week = time.weekKey()
        guard archive.lastWheelWeekKey != week else { throw HouseError.wheelAlreadySpun }
        let now = time.now
        let draw = archive.rng.nextDraw()
        let n = draw.number
        var rng = draw.rng
        archive.lastWheelWeekKey = week
        let idx = PrizeWheel.spinIndex(config.wheel, rng: &rng)
        let seg = config.wheel.segments[idx]
        var capsule: CapsuleOutcome?
        var terps = 0
        if seg.capsule {
            capsule = resolveCapsule(catalog: catalog, owned: owned, reference: "wheel:\(week):dup", rng: &rng, at: now)
            archive.stats.capsulePulls += 1
        } else if seg.terps > 0 {
            terps = seg.terps
            archive.ledger.post(.wheelPrize, amount: terps, reference: "wheel:\(week):prize", at: now)
        }
        archive.stats.wheelSpins += 1
        let outcome = WheelOutcome(segmentIndex: idx, terps: terps, capsule: capsule)
        addReveal(HouseReveal(id: n, time: now, payload: .wheel(outcome)))
        return WheelSpinResult(drawNumber: n, weekKey: week, outcome: outcome, balanceAfter: balance)
    }

    // MARK: Terp Slots (§6.5)

    @discardableResult
    public mutating func spinSlots(bet: Int) throws -> SlotsSpinResult {
        guard config.slots.bets.contains(bet) else { throw HouseError.invalidBet(bet) }
        guard balance >= bet else { throw HouseError.insufficientFunds(balance: balance, needed: bet) }
        let now = time.now
        let draw = archive.rng.nextDraw()
        let n = draw.number
        var rng = draw.rng
        let outcome = TerpSlots.spin(bet: bet, config: config.slots, rng: &rng)
        archive.ledger.post(.slotsBet, amount: -bet, reference: "slots:\(n):bet", at: now)
        if outcome.payout > 0 {
            archive.ledger.post(.slotsWin, amount: outcome.payout, reference: "slots:\(n):win", at: now)
            archive.stats.noteWin(outcome.payout)
        }
        archive.stats.slotsSpins += 1
        addReveal(HouseReveal(id: n, time: now, payload: .slots(outcome)))
        return SlotsSpinResult(drawNumber: n, outcome: outcome, balanceAfter: balance)
    }

    // MARK: Scratch-offs (§6.6)

    public var freeScratchCredits: Int { archive.freeScratchCredits }

    public var unscratchedCards: [ScratchCard] { archive.scratchCards.filter { !$0.revealed } }

    /// Buy (or use a free card for) one card. The whole card is generated, stored and its prize
    /// booked now; scratching only reveals it.
    @discardableResult
    public mutating func buyScratchCard(free: Bool = false) throws -> ScratchPurchaseResult {
        let price = config.scratch.price
        if free {
            guard archive.freeScratchCredits > 0 else { throw HouseError.noFreeScratchCard }
        } else {
            guard balance >= price else { throw HouseError.insufficientFunds(balance: balance, needed: price) }
        }
        let now = time.now
        let draw = archive.rng.nextDraw()
        let n = draw.number
        var rng = draw.rng
        let card = ScratchOff.makeCard(id: "card-\(n)", at: now, free: free, config: config.scratch, rng: &rng)
        if free {
            archive.freeScratchCredits -= 1
        } else {
            archive.ledger.post(.scratchBuy, amount: -price, reference: "scratch:\(card.id):buy", at: now)
        }
        if card.prize > 0 {
            archive.ledger.post(.scratchWin, amount: card.prize, reference: "scratch:\(card.id):win", at: now)
            archive.stats.noteWin(card.prize)
        }
        archive.stats.scratchCards += 1
        archive.scratchCards.append(card)
        trimScratchCards()
        return ScratchPurchaseResult(drawNumber: n, card: card, balanceAfter: balance)
    }

    public mutating func markScratched(cardID: String) throws {
        guard let i = archive.scratchCards.firstIndex(where: { $0.id == cardID }) else { throw HouseError.unknownCard }
        archive.scratchCards[i].revealed = true
        trimScratchCards()
    }

    private mutating func trimScratchCards() {
        let revealed = archive.scratchCards.filter(\.revealed)
        let excess = revealed.count - EconomyArchive.keptRevealedCards
        guard excess > 0 else { return }
        let drop = Set(revealed.prefix(excess).map(\.id))
        archive.scratchCards.removeAll { drop.contains($0.id) }
    }

    // MARK: Reveals

    public var pendingReveals: [HouseReveal] { archive.pendingReveals }

    public mutating func acknowledgeReveal(_ id: UInt64) {
        archive.pendingReveals.removeAll { $0.id == id }
    }

    private mutating func addReveal(_ r: HouseReveal) {
        archive.pendingReveals.append(r)
        if archive.pendingReveals.count > EconomyArchive.revealCap {
            archive.pendingReveals.removeFirst(archive.pendingReveals.count - EconomyArchive.revealCap)
        }
    }
}
