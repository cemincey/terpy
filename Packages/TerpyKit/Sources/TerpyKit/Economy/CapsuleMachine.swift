import Foundation

/// A cosmetic as the capsule machine sees it. The catalog itself (§5.4) is built by
/// Progression; anything with an id, a rarity and an eligibility flag can be pulled.
public protocol CapsuleItemProviding: Sendable {
    var id: String { get }
    var capsuleRarity: CapsuleRarity { get }
    var capsuleEligible: Bool { get }
}

public struct CapsuleCatalogItem: CapsuleItemProviding, Codable, Sendable, Hashable {
    public let id: String
    public let capsuleRarity: CapsuleRarity
    public let capsuleEligible: Bool

    public init(id: String, rarity: CapsuleRarity, capsuleEligible: Bool = true) {
        self.id = id
        self.capsuleRarity = rarity
        self.capsuleEligible = capsuleEligible
    }

    public init(_ item: some CapsuleItemProviding) {
        self.init(id: item.id, rarity: item.capsuleRarity, capsuleEligible: item.capsuleEligible)
    }
}

/// Pulls since the last Epic-or-better and since the last Legendary (shown on the Odds sheet).
public struct CapsulePity: Codable, Sendable, Equatable {
    public private(set) var sinceEpicOrBetter: Int = 0
    public private(set) var sinceLegendary: Int = 0

    public init(sinceEpicOrBetter: Int = 0, sinceLegendary: Int = 0) {
        self.sinceEpicOrBetter = sinceEpicOrBetter
        self.sinceLegendary = sinceLegendary
    }

    mutating func record(_ r: CapsuleRarity) {
        switch r {
        case .legendary:
            sinceEpicOrBetter = 0
            sinceLegendary = 0
        case .epic:
            sinceEpicOrBetter = 0
            sinceLegendary += 1
        case .common, .rare:
            sinceEpicOrBetter += 1
            sinceLegendary += 1
        }
    }
}

public struct CapsuleOutcome: Codable, Sendable, Equatable {
    public let rarity: CapsuleRarity
    /// The item drawn; `nil` when the catalog has no eligible item of this rarity.
    public let itemID: String?
    /// True only when every eligible item is already owned, so the pull pays Terps instead.
    public let isDuplicate: Bool
    /// Terps paid for a duplicate (0 for a new item).
    public let duplicateTerps: Int
    /// The pity rule forced this rarity.
    public let pityTriggered: Bool
}

/// Rarity roll with pity, then a uniform item pick inside that rarity (§6.4). Pure: the caller
/// passes the RNG and the pity counters.
public enum CapsuleMachine {
    /// Base rarity from the weights (no pity).
    public static func rollRarity(_ config: EconomyConfig.Capsule, rng: inout FaceoffRandom) -> CapsuleRarity {
        let total = CapsuleRarity.allCases.map { config.weight($0) }.reduce(0, +)
        var r = rng.index(Swift.max(total, 1))
        for rarity in CapsuleRarity.allCases {
            let w = config.weight(rarity)
            if r < w { return rarity }
            r -= w
        }
        return .common
    }

    /// Rarity for the next pull, honouring both pity counters.
    public static func rollRarity(_ config: EconomyConfig.Capsule, pity: CapsulePity,
                                  rng: inout FaceoffRandom) -> (rarity: CapsuleRarity, pity: Bool) {
        if pity.sinceLegendary + 1 >= config.legendaryPity {
            // Consume a roll anyway so the stream advances the same way every pull.
            _ = rng.next()
            return (.legendary, true)
        }
        let rolled = rollRarity(config, rng: &rng)
        if rolled < .epic, pity.sinceEpicOrBetter + 1 >= config.epicPity {
            let e = config.epicWeight, l = config.legendaryWeight
            let pick = rng.index(Swift.max(e + l, 1))
            return (pick < l ? .legendary : .epic, true)
        }
        return (rolled, false)
    }

    /// One complete pull. Updates `pity`; never touches money (the House does that).
    ///
    /// Duplicates are not awarded. The rarity roll still follows the weights and pity, but the
    /// item is picked from the unowned items of that rarity. If the rarity is complete the
    /// capsule delivers the nearest rarity that still has a new item; only when every eligible
    /// item is owned does it convert to Terps.
    public static func pull(catalog: [CapsuleCatalogItem], owned: Set<String>, config: EconomyConfig.Capsule,
                            pity: inout CapsulePity, rng: inout FaceoffRandom) -> CapsuleOutcome {
        let (rarity, forced) = rollRarity(config, pity: pity, rng: &rng)
        pity.record(rarity)
        let eligible = catalog.filter(\.capsuleEligible)
        let unowned = eligible.filter { !owned.contains($0.id) }
        guard !unowned.isEmpty else {
            return CapsuleOutcome(rarity: rarity, itemID: nil, isDuplicate: true,
                                  duplicateTerps: config.duplicateValue(rarity), pityTriggered: forced)
        }
        let delivered = deliveryRarity(preferred: rarity, unowned: unowned)
        let pool = unowned.filter { $0.capsuleRarity == delivered }
            .sorted { $0.id < $1.id }
        guard let item = rng.pick(pool) else {
            return CapsuleOutcome(rarity: delivered, itemID: nil, isDuplicate: true,
                                  duplicateTerps: config.duplicateValue(delivered), pityTriggered: forced)
        }
        return CapsuleOutcome(rarity: delivered, itemID: item.id, isDuplicate: false,
                              duplicateTerps: 0, pityTriggered: forced)
    }

    /// The rolled rarity if it still has a new item, otherwise the nearest rarity that does.
    /// Ties go to the better rarity, so a completed tier never feels like a downgrade.
    private static func deliveryRarity(preferred: CapsuleRarity,
                                       unowned: [CapsuleCatalogItem]) -> CapsuleRarity {
        let available = CapsuleRarity.allCases.filter { r in
            unowned.contains { $0.capsuleRarity == r }
        }
        if available.contains(preferred) { return preferred }
        return available.min { a, b in
            let da = Swift.abs(a.rank - preferred.rank)
            let db = Swift.abs(b.rank - preferred.rank)
            if da != db { return da < db }
            return a.rank > b.rank
        } ?? preferred
    }
}

public struct WheelOutcome: Codable, Sendable, Equatable {
    public let segmentIndex: Int
    public let terps: Int
    public let capsule: CapsuleOutcome?
}

/// The weekly wheel (§6.4): one free spin per ISO week; segments are visible and weighted.
public enum PrizeWheel {
    public static func spinIndex(_ config: EconomyConfig.Wheel, rng: inout FaceoffRandom) -> Int {
        let total = config.segments.map(\.weight).reduce(0, +)
        var r = rng.index(Swift.max(total, 1))
        for (i, s) in config.segments.enumerated() {
            if r < s.weight { return i }
            r -= s.weight
        }
        return 0
    }

    /// Expected Terps per spin, counting the capsule segment as 0.
    public static func expectedTerps(_ config: EconomyConfig.Wheel) -> Double {
        let total = Double(config.segments.map(\.weight).reduce(0, +))
        guard total > 0 else { return 0 }
        return config.segments.reduce(0.0) { $0 + ($1.capsule ? 0 : Double($1.terps * $1.weight)) } / total
    }
}
