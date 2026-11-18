import Foundation

// The House (v1.1 §6): every tunable lives here. The app ships `App/Resources/Economy.json`,
// generated from `EconomyConfig.default` (see `EconomyConfig.encodedJSON()`); a missing or
// invalid file falls back to the embedded default. Play money only, no cash value (§6.1).

/// Rarity of a capsule-eligible cosmetic (§5.4, §6.4). Ordered Common < Rare < Epic < Legendary.
public enum CapsuleRarity: String, Codable, Sendable, CaseIterable, Comparable {
    case common, rare, epic, legendary

    public var rank: Int {
        switch self {
        case .common: return 0
        case .rare: return 1
        case .epic: return 2
        case .legendary: return 3
        }
    }

    public static func < (lhs: CapsuleRarity, rhs: CapsuleRarity) -> Bool { lhs.rank < rhs.rank }
}

/// Slot reel symbols (§6.5), drawn as vector glyphs by the app.
public enum SlotSymbol: String, Codable, Sendable, CaseIterable {
    case drop, banger, swab, flame, diamond
}

/// Scratch-off symbols (§6.6). Each symbol is one prize tier.
public enum ScratchSymbol: String, Codable, Sendable, CaseIterable {
    case diamond, jar, banger, dabber, flame, drop
}

public struct EconomyConfig: Codable, Sendable, Equatable {
    public var schemaVersion: Int
    public var wallet: Wallet
    public var earn: Earn
    public var wager: Wager
    public var capsule: Capsule
    public var wheel: Wheel
    public var slots: Slots
    public var scratch: Scratch

    public init(schemaVersion: Int, wallet: Wallet, earn: Earn, wager: Wager, capsule: Capsule,
                wheel: Wheel, slots: Slots, scratch: Scratch) {
        self.schemaVersion = schemaVersion
        self.wallet = wallet
        self.earn = earn
        self.wager = wager
        self.capsule = capsule
        self.wheel = wheel
        self.slots = slots
        self.scratch = scratch
    }

    // MARK: Sections

    public struct Wallet: Codable, Sendable, Equatable {
        /// Balance of a brand-new wallet.
        public var startBalance: Int
        /// At the first open of a local day, a balance under this is topped up to it.
        public var stipendFloor: Int
    }

    /// §6.2 earn table. Technique and cadence only; nothing here is keyed to use (§7).
    public struct Earn: Codable, Sendable, Equatable {
        /// Technique pay = floor(average counted Rip Score ÷ divisor), capped at `techniqueMax`.
        public var techniqueDivisor: Int
        public var techniqueMax: Int
        public var win: Int
        public var draw: Int
        public var loss: Int
        /// Ghost matches pay this fraction of the result pay (floored), mirroring §5.1 XP.
        public var ghostResultFactor: Double
        /// Only the first N matches of a local day pay match Terps.
        public var paidMatchesPerDay: Int
        public var dailyChallenge: Int
        /// Daily bonus = min(step × (streak − 1), max), where `streak` counts today.
        public var dailyStreakStep: Int
        public var dailyStreakMax: Int
        public var weeklyQuest: Int
        public var careTask: Int
        public var levelUp: Int
        /// Every Nth level also grants one free capsule pull.
        public var levelCapsuleEvery: Int
        public var rankUp: Int
    }

    /// §6.3 wagers and prop bets.
    public struct Wager: Codable, Sendable, Equatable {
        public var stakeTiers: [Int]
        /// A stake may be at most this fraction of the balance (main + prop together).
        public var maxStakeFraction: Double
        /// Wagered matches per local day, double or nothing included.
        public var wagersPerDay: Int
        /// Weight of the Elo prior in `p = (pElo × w + wins) ÷ (w + matches)`.
        public var priorWeight: Double
        public var chillShift: Double
        public var realShift: Double
        public var legendaryShift: Double
        /// Decimal payout = clamp(margin ÷ p, minPayout, maxPayout).
        public var margin: Double
        public var minPayout: Double
        public var maxPayout: Double
        public var overUnderPayout: Double
        public var overUnderDefaultLine: Double
        public var overUnderWindow: Int
        public var cleanSheetPayout: Double
        /// Sweep pays clamp(margin ÷ p², sweepMin, sweepMax).
        public var sweepMin: Double
        public var sweepMax: Double

        public func shift(for difficulty: BotDifficulty) -> Double {
            switch difficulty {
            case .chill: return chillShift
            case .real: return realShift
            case .legendary: return legendaryShift
            }
        }
    }

    /// §6.4 capsule machine.
    public struct Capsule: Codable, Sendable, Equatable {
        public var price: Int
        public var freePullsPerDay: Int
        /// Integer weights out of their sum (default 60/28/10/2 of 100).
        public var commonWeight: Int
        public var rareWeight: Int
        public var epicWeight: Int
        public var legendaryWeight: Int
        /// An Epic or better is guaranteed within every N pulls.
        public var epicPity: Int
        /// A Legendary is guaranteed within every N pulls.
        public var legendaryPity: Int
        public var duplicateCommon: Int
        public var duplicateRare: Int
        public var duplicateEpic: Int
        public var duplicateLegendary: Int

        public func weight(_ r: CapsuleRarity) -> Int {
            switch r {
            case .common: return commonWeight
            case .rare: return rareWeight
            case .epic: return epicWeight
            case .legendary: return legendaryWeight
            }
        }

        public func duplicateValue(_ r: CapsuleRarity) -> Int {
            switch r {
            case .common: return duplicateCommon
            case .rare: return duplicateRare
            case .epic: return duplicateEpic
            case .legendary: return duplicateLegendary
            }
        }
    }

    public struct WheelSegment: Codable, Sendable, Equatable {
        /// Terps paid; ignored when `capsule` is true.
        public var terps: Int
        public var capsule: Bool
        public var weight: Int

        public init(terps: Int, capsule: Bool = false, weight: Int = 1) {
            self.terps = terps
            self.capsule = capsule
            self.weight = weight
        }
    }

    /// §6.4 weekly wheel: one free spin per ISO week.
    public struct Wheel: Codable, Sendable, Equatable {
        public var segments: [WheelSegment]
    }

    public struct SlotPay: Codable, Sendable, Equatable {
        public var symbol: SlotSymbol
        public var multiplier: Int
    }

    public struct ScatterPay: Codable, Sendable, Equatable {
        /// Exact number of scatter symbols on the line (not three of a kind).
        public var count: Int
        public var multiplier: Int
    }

    /// §6.5 Terp Slots. Pays are integer multiples of the bet, so the return is identical at
    /// every bet size.
    public struct Slots: Codable, Sendable, Equatable {
        public var bets: [Int]
        /// One strip per reel; a spin picks one stop per reel uniformly, and that stop is
        /// exactly what the reel shows.
        public var reels: [[SlotSymbol]]
        public var threeOfAKind: [SlotPay]
        public var scatterSymbol: SlotSymbol
        public var scatterPays: [ScatterPay]
        public var targetReturn: Double
    }

    public struct ScratchPrize: Codable, Sendable, Equatable {
        public var symbol: ScratchSymbol
        public var prize: Int
        public var weight: Int
    }

    /// §6.6 scratch-offs.
    public struct Scratch: Codable, Sendable, Equatable {
        public var price: Int
        public var prizes: [ScratchPrize]
        /// All prize weights plus this make up the card total (default 1000).
        public var loseWeight: Int
        public var targetReturn: Double
    }

    // MARK: Default

    public static let `default`: EconomyConfig = {
        let d = SlotSymbol.drop, b = SlotSymbol.banger, s = SlotSymbol.swab
        let f = SlotSymbol.flame, x = SlotSymbol.diamond
        // 20 stops: drop 7, banger 5, swab 4, flame 3, diamond 1.
        let strip: [SlotSymbol] = [d, b, s, d, f, b, d, s, x, d, b, f, d, s, b, d, f, s, b, d]
        let segments: [WheelSegment] = [
            WheelSegment(terps: 10), WheelSegment(terps: 25), WheelSegment(terps: 15),
            WheelSegment(terps: 50), WheelSegment(terps: 20), WheelSegment(terps: 0, capsule: true),
            WheelSegment(terps: 30), WheelSegment(terps: 100),
        ]
        return EconomyConfig(
            schemaVersion: 1,
            wallet: Wallet(startBalance: 200, stipendFloor: 50),
            earn: Earn(techniqueDivisor: 4, techniqueMax: 25, win: 15, draw: 5, loss: 0,
                       ghostResultFactor: 0.5, paidMatchesPerDay: 3,
                       dailyChallenge: 25, dailyStreakStep: 5, dailyStreakMax: 25,
                       weeklyQuest: 40, careTask: 10, levelUp: 50, levelCapsuleEvery: 5, rankUp: 100),
            wager: Wager(stakeTiers: [10, 25, 50, 100], maxStakeFraction: 0.25, wagersPerDay: 3,
                         priorWeight: 8, chillShift: -200, realShift: 0, legendaryShift: 200,
                         margin: 0.95, minPayout: 1.05, maxPayout: 6.0,
                         overUnderPayout: 1.9, overUnderDefaultLine: 60, overUnderWindow: 10,
                         cleanSheetPayout: 2.5, sweepMin: 1.5, sweepMax: 10),
            capsule: Capsule(price: 100, freePullsPerDay: 1,
                             commonWeight: 60, rareWeight: 28, epicWeight: 10, legendaryWeight: 2,
                             epicPity: 10, legendaryPity: 40,
                             duplicateCommon: 10, duplicateRare: 25, duplicateEpic: 60, duplicateLegendary: 150),
            wheel: Wheel(segments: segments),
            slots: Slots(bets: [5, 10, 25], reels: [strip, strip, strip],
                         threeOfAKind: [SlotPay(symbol: .drop, multiplier: 5),
                                        SlotPay(symbol: .banger, multiplier: 10),
                                        SlotPay(symbol: .swab, multiplier: 15),
                                        SlotPay(symbol: .flame, multiplier: 22),
                                        SlotPay(symbol: .diamond, multiplier: 100)],
                         scatterSymbol: .diamond,
                         scatterPays: [ScatterPay(count: 2, multiplier: 10), ScatterPay(count: 1, multiplier: 2)],
                         targetReturn: 0.92),
            scratch: Scratch(price: 20,
                             prizes: [ScratchPrize(symbol: .diamond, prize: 500, weight: 7),
                                      ScratchPrize(symbol: .jar, prize: 200, weight: 17),
                                      ScratchPrize(symbol: .banger, prize: 100, weight: 31),
                                      ScratchPrize(symbol: .dabber, prize: 50, weight: 80),
                                      ScratchPrize(symbol: .flame, prize: 40, weight: 80),
                                      ScratchPrize(symbol: .drop, prize: 20, weight: 40)],
                             loseWeight: 745, targetReturn: 0.90))
    }()

    // MARK: JSON

    /// Stable, pretty JSON (sorted keys) for `App/Resources/Economy.json`.
    public func encodedJSON() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> EconomyConfig {
        try JSONDecoder().decode(EconomyConfig.self, from: data)
    }

    /// Decode `data`, falling back to the embedded default if it is missing, unreadable or invalid.
    public static func load(_ data: Data?) -> EconomyConfig {
        guard let data, let c = try? decode(data), c.validationErrors().isEmpty else { return .default }
        return c
    }

    /// Human-readable problems; empty means usable.
    public func validationErrors() -> [String] {
        var errs: [String] = []
        if wallet.startBalance < 0 || wallet.stipendFloor < 0 { errs.append("wallet values must be ≥ 0") }
        if earn.techniqueDivisor <= 0 { errs.append("earn.techniqueDivisor must be > 0") }
        if wager.stakeTiers.isEmpty || wager.stakeTiers.contains(where: { $0 <= 0 }) { errs.append("wager.stakeTiers must be positive") }
        if !(wager.minPayout >= 1 && wager.maxPayout >= wager.minPayout) { errs.append("wager payout bounds invalid") }
        if CapsuleRarity.allCases.map({ capsule.weight($0) }).reduce(0, +) <= 0 { errs.append("capsule weights must sum > 0") }
        if capsule.epicPity < 1 || capsule.legendaryPity < 1 { errs.append("capsule pity must be ≥ 1") }
        if wheel.segments.isEmpty || wheel.segments.map(\.weight).reduce(0, +) <= 0 { errs.append("wheel needs weighted segments") }
        if slots.reels.count != 3 || slots.reels.contains(where: { $0.isEmpty }) { errs.append("slots needs three non-empty reels") }
        if slots.bets.isEmpty || slots.bets.contains(where: { $0 <= 0 }) { errs.append("slots bets must be positive") }
        if scratch.prizes.count < 3 || Set(scratch.prizes.map(\.symbol)).count != scratch.prizes.count {
            errs.append("scratch needs ≥ 3 distinct prize symbols")
        }
        if scratch.prizes.count * 2 < 9 { errs.append("scratch needs enough symbols for a losing 3×3 card") }
        if scratch.prizes.map(\.weight).reduce(0, +) + scratch.loseWeight <= 0 { errs.append("scratch weights must sum > 0") }
        return errs
    }
}
