import Foundation
import Observation
import TerpyKit

/// Why the store refused before reaching the House engine.
enum EconomyStoreError: Error, Equatable {
    /// The House master switch (Settings, "terpy.house.enabled") is off.
    case houseOff
}

/// N5 The House: the Terps wallet, wagers, capsule machine, weekly wheel, Terp Slots and scratch-offs
/// (TerpyKit `House` over an append-only ledger). Play money only, no cash value (§6.1).
///
/// Real data is saved to `Economy.json`; Demo mode and screenshot mode run on a separate in-memory wallet
/// (same split as `CareStore`). Every game call decides the outcome and writes it to the ledger before it
/// returns, so a screen only ever animates a result that is already booked (§6.1 rule 5); a killed app
/// replays unacknowledged results from `pendingReveals` instead of rerolling.
///
/// The master switch hides the House: while it is off no Terps are earned, no stipend is paid and no
/// game or wager can start. XP, stickers and level cosmetics are Progression's and keep working.
/// This store has no screens and never touches the device.
@MainActor
@Observable
final class EconomyStore {
    static let fileName = "Economy.json"
    static let houseEnabledKey = "terpy.house.enabled"

    private let model: AppModel
    private let defaults: UserDefaults
    private var real: House
    private var demo: House
    @ObservationIgnored private var persistBlocked = false
    private(set) var saveError: String?
    let config: EconomyConfig
    /// The stipend paid at this launch's first open of the local day (for a one-time notice); the screen clears it.
    private(set) var lastStipend: LedgerEntry?

    /// The House master switch, default on. Off hides coins and games; earning and wagers stop.
    var houseEnabled: Bool {
        didSet {
            guard houseEnabled != oldValue, !model.screenshotMode else { return }
            defaults.set(houseEnabled, forKey: Self.houseEnabledKey)
        }
    }

    init(model: AppModel, defaults: UserDefaults = .standard) {
        self.model = model
        self.defaults = defaults
        let config = Self.loadConfig()
        self.config = config
        houseEnabled = defaults.object(forKey: Self.houseEnabledKey) == nil ? true : defaults.bool(forKey: Self.houseEnabledKey)
        let time = EconomyTime.system()
        demo = House(seed: UInt64.random(in: 1...UInt64.max), config: config, time: time)
        var loaded: House?
        var blocked = false
        if !model.screenshotMode, let data = RewardsFile.load(Self.fileName) {
            do {
                let archive = try EconomyArchive.decode(data)
                loaded = House(archive: archive, seed: archive.rng.seed, config: config, time: time)
            } catch {
                blocked = true
            }
        }
        real = loaded ?? House(seed: UInt64.random(in: 1...UInt64.max), config: config, time: time)
        persistBlocked = blocked
        if !model.screenshotMode, !blocked, loaded == nil { persist() }   // a brand-new wallet is saved at once
    }

    /// `App/Resources/Economy.json`, or the embedded defaults when missing or invalid.
    private static func loadConfig() -> EconomyConfig {
        let data = Bundle.main.url(forResource: "Economy", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        return EconomyConfig.load(data)
    }

    // MARK: Which state

    var isDemo: Bool { model.device.isDemo || model.screenshotMode }

    private var progression: ProgressionStore { ProgressionHub.store(for: model) }

    /// The wallet the screens read.
    var house: House { isDemo ? demo : real }

    /// The real wallet's archive, for the backup (never the demo one).
    var realArchive: EconomyArchive { real.archive }

    // MARK: Read helpers for the UI

    var balance: Int { house.balance }
    var recentLedger: [LedgerEntry] { house.ledger.recent(30) }
    func recentLedger(_ count: Int) -> [LedgerEntry] { house.ledger.recent(count) }
    var stats: HouseStats { house.archive.stats }
    var allowedStakes: [Int] { house.allowedStakes }
    var wagersRemainingToday: Int { house.wagersRemainingToday }
    var openWagers: [HouseWager] { house.archive.openWagers }
    var wagerHistory: [WagerRecord] { house.archive.wagerHistory }
    var freePullsLeftToday: Int { house.freePullsLeftToday }
    var freeCapsuleCredits: Int { house.archive.freeCapsuleCredits }
    var capsulePity: CapsulePity { house.capsulePity }
    var wheelSpinAvailable: Bool { house.wheelSpinAvailable }
    var freeScratchCredits: Int { house.freeScratchCredits }
    var unscratchedCards: [ScratchCard] { house.unscratchedCards }
    var scratchCards: [ScratchCard] { house.archive.scratchCards }
    /// Booked results whose animation hasn't been acknowledged (replay these after a relaunch).
    var pendingReveals: [HouseReveal] { house.pendingReveals }
    var canPullCapsule: Bool { houseEnabled && (house.freePullAvailable || house.archive.freeCapsuleCredits > 0 || house.balance >= config.capsule.price) }

    func openWager(matchID: String) -> HouseWager? { house.openWager(matchID: matchID) }
    func wagerRecord(matchID: String) -> WagerRecord? { house.wagerRecord(matchID: matchID) }
    func doubleOrNothingStake(after matchID: String) -> Int? { house.doubleOrNothingStake(after: matchID) }

    /// The capsule pool as the machine sees it: every capsule-eligible cosmetic in the catalog.
    var capsuleCatalog: [CapsuleCatalogItem] {
        progression.catalog.capsulePool.map {
            CapsuleCatalogItem(id: $0.id, rarity: CapsuleRarity(rawValue: $0.rarity.rawValue.lowercased()) ?? .common,
                               capsuleEligible: $0.capsuleEligible)
        }
    }

    // MARK: Mutations

    /// Run `body` on a copy of the active wallet; keep the copy only if it didn't throw. The real wallet
    /// is saved after every change.
    private func mutate<T>(_ body: (inout House) throws -> T) rethrows -> T {
        var h = house
        let result = try body(&h)
        if isDemo { demo = h } else { real = h; persist() }
        return result
    }

    private func requireHouse() throws {
        guard houseEnabled else { throw EconomyStoreError.houseOff }
    }

    /// Call at every foreground. The first open of a local day tops a balance under the floor up to it
    /// (the stipend). Nothing while the House is off. Also re-reads the time zone so a trip doesn't leave
    /// the wallet on the old local day.
    @discardableResult
    func appOpened() -> LedgerEntry? {
        guard houseEnabled else { return nil }
        let entry: LedgerEntry? = mutate { h in
            h = House(archive: h.archive, seed: h.archive.rng.seed, config: config, time: EconomyTime.system())
            return h.appOpened()
        }
        if entry != nil { lastStipend = entry }
        return entry
    }

    func clearStipendNotice() { lastStipend = nil }

    /// Post earn lines (idempotent by reference). Empty and silent while the House is off.
    @discardableResult
    func credit(_ lines: [EarnLine]) -> [LedgerPostResult] {
        guard houseEnabled, !lines.isEmpty else { return [] }
        return mutate { $0.credit(lines) }
    }

    /// A completed Daily: its Terps plus the free scratch card (once per local day).
    @discardableResult
    func dailyCompleted(streak: Int, dayKey: String) -> LedgerPostResult? {
        guard houseEnabled else { return nil }
        return mutate { $0.dailyCompleted(streak: streak, dayKey: dayKey) }
    }

    // MARK: Wagers (§6.3)

    /// The priced quote for a match against `botID`: Elo prior (rating and difficulty shift) blended with the
    /// owner's head-to-head record. nil for an unknown bot or a Ghost race (no wagers on those).
    func quote(botID: String, difficulty: BotDifficulty) -> WagerQuote? {
        let faceoff = FaceoffHub.store(for: model)
        guard let persona = faceoff.roster.persona(id: botID) else { return nil }
        let record = faceoff.progress.records[botID] ?? HeadToHead()
        return WagerOdds.quote(playerRating: faceoff.rating.rating, botRating: persona.rating, difficulty: difficulty,
                               wins: record.wins, matches: record.wins + record.losses + record.draws,
                               config: config.wager)
    }

    /// Place a wager (and optional prop bet) before a match; debits the stakes now. Ghost and Keep-it-close
    /// matches can't be wagered on (`context`).
    @discardableResult
    func placeWager(matchID: String, stake: Int, quote: WagerQuote, prop: PropBetRequest? = nil,
                    context: WagerMatchContext = WagerMatchContext()) throws -> HouseWager {
        try requireHouse()
        return try mutate { try $0.placeWager(matchID: matchID, stake: stake, quote: quote, prop: prop, context: context) }
    }

    /// "Rematch, double or nothing": stakes the previous winnings.
    @discardableResult
    func placeDoubleOrNothing(after previousMatchID: String, matchID: String, quote: WagerQuote,
                              context: WagerMatchContext = WagerMatchContext()) throws -> HouseWager {
        try requireHouse()
        return try mutate {
            try $0.placeDoubleOrNothing(after: previousMatchID, matchID: matchID, quote: quote, context: context)
        }
    }

    /// Settle the match's wager as played. Idempotent. Allowed with the House off so an open wager always
    /// resolves.
    @discardableResult
    func settleWager(matchID: String, _ input: WagerSettlementInput) throws -> WagerSettlement {
        try mutate { try $0.settleWager(matchID: matchID, input) }
    }

    /// The owner left the match: the stake is forfeit. No-op without an open wager.
    @discardableResult
    func forfeitWager(matchID: String) -> WagerSettlement? {
        guard openWager(matchID: matchID) != nil else { return nil }
        return try? settleWager(matchID: matchID, WagerSettlementInput(end: .quit))
    }

    private static let linkLossKey = "terpy.house.linkLossMatchIDs"

    /// Remember that the app itself ended this match after a link loss (the last 20 are kept).
    func markLinkLossAbandoned(matchID: String) {
        var ids = defaults.stringArray(forKey: Self.linkLossKey) ?? []
        guard !ids.contains(matchID) else { return }
        ids.append(matchID)
        defaults.set(Array(ids.suffix(20)), forKey: Self.linkLossKey)
    }

    func wasLinkLossAbandoned(matchID: String) -> Bool {
        (defaults.stringArray(forKey: Self.linkLossKey) ?? []).contains(matchID)
    }

    /// The app abandoned the match after a link loss: stakes return. (A match the app lost to a relaunch is a
    /// quit, not this: it settles through `forfeitWager` unless the link-loss marker was written.)
    @discardableResult
    func refundWager(matchID: String) -> WagerSettlement? {
        guard openWager(matchID: matchID) != nil else { return nil }
        return try? settleWager(matchID: matchID, WagerSettlementInput(end: .linkLossAbandoned))
    }

    // MARK: Capsule machine, wheel, slots, scratch-offs

    /// Pull once. A new cosmetic joins the Progression collection; a duplicate pays Terps back.
    @discardableResult
    func pullCapsule(payment: CapsulePayment) throws -> CapsulePullResult {
        try requireHouse()
        let owned = progression.ownedIDs
        let catalog = capsuleCatalog
        let result = try mutate { try $0.pullCapsule(catalog: catalog, owned: owned, payment: payment) }
        grantToCollection(result.outcome)
        return result
    }

    @discardableResult
    func spinWheel() throws -> WheelSpinResult {
        try requireHouse()
        let owned = progression.ownedIDs
        let catalog = capsuleCatalog
        let result = try mutate { try $0.spinWheel(catalog: catalog, owned: owned) }
        if let capsule = result.outcome.capsule { grantToCollection(capsule) }
        return result
    }

    @discardableResult
    func spinSlots(bet: Int) throws -> SlotsSpinResult {
        try requireHouse()
        return try mutate { try $0.spinSlots(bet: bet) }
    }

    @discardableResult
    func buyScratchCard(free: Bool = false) throws -> ScratchPurchaseResult {
        try requireHouse()
        return try mutate { try $0.buyScratchCard(free: free) }
    }

    func markScratched(cardID: String) throws {
        try mutate { try $0.markScratched(cardID: cardID) }
    }

    /// The reveal animation finished: drop the result from `pendingReveals`.
    func acknowledgeReveal(_ id: UInt64) {
        mutate { $0.acknowledgeReveal(id) }
    }

    /// A capsule's new item is owned in the Progression collection (the machine only knows its own set).
    private func grantToCollection(_ outcome: CapsuleOutcome) {
        guard !outcome.isDuplicate, let id = outcome.itemID else { return }
        progression.grantCosmetics([id])
    }

    // MARK: Backup / reset

    /// A restore wrote this archive: it becomes the real wallet (saved), and the screens follow it.
    func replaceReal(with archive: EconomyArchive) {
        real = House(archive: archive, seed: archive.rng.seed, config: config, time: EconomyTime.system())
        persistBlocked = false
        persist()
        // Cosmetics the machine handed out join the Progression collection so nothing won is lost.
        if !archive.ownedCosmeticIDs.isEmpty { progression.grantCosmetics(Array(archive.ownedCosmeticIDs)) }
    }

    /// Re-read the file after something else wrote it.
    func reload() {
        guard !model.screenshotMode else { return }
        if let data = RewardsFile.load(Self.fileName), let a = try? EconomyArchive.decode(data) {
            real = House(archive: a, seed: a.rng.seed, config: config, time: EconomyTime.system())
            persistBlocked = false
        } else if RewardsFile.load(Self.fileName) == nil {
            real = House(seed: UInt64.random(in: 1...UInt64.max), config: config, time: EconomyTime.system())
            persistBlocked = false
            persist()
        }
    }

    /// Reset app data: a fresh wallet with a new RNG seed.
    func resetAll() {
        let time = EconomyTime.system()
        demo = House(seed: UInt64.random(in: 1...UInt64.max), config: config, time: time)
        real = House(seed: UInt64.random(in: 1...UInt64.max), config: config, time: time)
        persistBlocked = false
        RewardsFile.delete(Self.fileName)
        persist()
        houseEnabled = true
        defaults.removeObject(forKey: Self.houseEnabledKey)
    }

    private func persist() {
        guard !model.screenshotMode, !persistBlocked else { return }
        do {
            try RewardsFile.save(try real.archive.encodedJSON(), name: Self.fileName)
            saveError = nil
        } catch {
            saveError = "Couldn't save the House: \(error.localizedDescription)"
        }
    }
}

/// The app's single `EconomyStore` (created on first use).
@MainActor
enum EconomyHub {
    private static var shared: EconomyStore?
    /// The store if it has been created (doesn't create one).
    static var existing: EconomyStore? { shared }

    static func store(for model: AppModel) -> EconomyStore {
        if let shared { return shared }
        let s = EconomyStore(model: model)
        shared = s
        return s
    }
}
