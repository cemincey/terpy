import Foundation

/// One level's reward. Cosmetics come from the catalog; `coins` and `capsules` are fields left for the
/// N5 economy (0 until that milestone fills them).
public struct LevelReward: Sendable, Equatable {
    public var level: Int
    public var cosmeticIDs: [String]
    public var coins: Int
    public var capsules: Int
    /// A named title, every 5 levels (also a `title` cosmetic).
    public var titleName: String?
}

/// `xpToReach(n) = 100 · n^1.5` rounded to the nearest 50, capped at level 50 (§5.1).
/// A new player is level 0 and reaches level 1 at 100 XP.
public enum LevelCurve {
    public static let maxLevel = 50

    /// Named titles, one every 5 levels (original cannabis-garden names, shown in the 1v1 lobby).
    public static let titles: [(level: Int, name: String)] = [
        (5, "Seedling"), (10, "Sprout"), (15, "Green Thumb"), (20, "Trimmer"), (25, "Cultivar"),
        (30, "Terp Nerd"), (35, "Resin Reader"), (40, "Hash Historian"), (45, "Master Grower"), (50, "Garden Legend")
    ]

    /// Total XP needed to reach level `n` (0 for n ≤ 0; level 50 is the cap).
    public static func xpToReach(_ n: Int) -> Int {
        guard n > 0 else { return 0 }
        let level = Double(Swift.min(n, maxLevel))
        let raw = 100 * level * level.squareRoot()
        return Int((raw / 50).rounded(.toNearestOrAwayFromZero)) * 50
    }

    /// The level a total XP amount sits at (0…50).
    public static func level(forXP xp: Int) -> Int {
        var level = 0
        while level < maxLevel && xp >= xpToReach(level + 1) { level += 1 }
        return level
    }

    /// 0…1 progress through the current level (1 at the cap).
    public static func progress(forXP xp: Int) -> Double {
        let level = level(forXP: xp)
        guard level < maxLevel else { return 1 }
        let lo = xpToReach(level)
        let hi = xpToReach(level + 1)
        return Double(xp - lo) / Double(Swift.max(1, hi - lo))
    }

    public static func xpToNextLevel(forXP xp: Int) -> Int? {
        let level = level(forXP: xp)
        return level < maxLevel ? xpToReach(level + 1) - xp : nil
    }

    /// The title the owner has reached at `level` (the highest one at or below it); nil below level 5.
    public static func titleName(forLevel level: Int) -> String? {
        titles.last { $0.level <= level }?.name
    }

    /// The reward table, one row per level 1…50.
    public static func rewardTable(catalog: CosmeticCatalog = .builtIn) -> [LevelReward] {
        (1...maxLevel).map { reward(forLevel: $0, catalog: catalog) }
    }

    public static func reward(forLevel level: Int, catalog: CosmeticCatalog = .builtIn) -> LevelReward {
        LevelReward(level: level, cosmeticIDs: catalog.items(grantedAtLevel: level).map(\.id),
                    coins: 0, capsules: 0, titleName: titles.first { $0.level == level }?.name)
    }
}
