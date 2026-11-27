import Foundation

// Cosmetics catalog (§5.4). The embedded Swift defaults below are the source of truth;
// `App/Resources/Cosmetics.json` is generated from them (see ProgressionResourceTests).
// Nothing here changes scoring, device behaviour or limits.

public enum CosmeticKind: String, Codable, Sendable, CaseIterable {
    case accentColor, dialSkin, lightingLook, appIcon, winEffect, title
}

public enum CosmeticRarity: String, Codable, Sendable, CaseIterable, Comparable {
    case common = "Common", rare = "Rare", epic = "Epic", legendary = "Legendary"

    var order: Int {
        switch self {
        case .common: return 0
        case .rare: return 1
        case .epic: return 2
        case .legendary: return 3
        }
    }
    public static func < (a: CosmeticRarity, b: CosmeticRarity) -> Bool { a.order < b.order }
}

/// How a cosmetic is obtained. Level 0 means "owned from the start".
public enum CosmeticSource: Sendable, Equatable, Hashable, Codable {
    case level(Int)
    case botTrophy(String)
    case sticker(String)
    case capsule

    private enum CodingKeys: String, CodingKey { case type, level, ref }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "level": self = .level(try c.decode(Int.self, forKey: .level))
        case "botTrophy": self = .botTrophy(try c.decode(String.self, forKey: .ref))
        case "sticker": self = .sticker(try c.decode(String.self, forKey: .ref))
        case "capsule": self = .capsule
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown source \(other)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .level(let n):
            try c.encode("level", forKey: .type)
            try c.encode(n, forKey: .level)
        case .botTrophy(let id):
            try c.encode("botTrophy", forKey: .type)
            try c.encode(id, forKey: .ref)
        case .sticker(let id):
            try c.encode("sticker", forKey: .type)
            try c.encode(id, forKey: .ref)
        case .capsule:
            try c.encode("capsule", forKey: .type)
        }
    }
}

public struct Cosmetic: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: CosmeticKind
    public var name: String
    public var rarity: CosmeticRarity
    public var obtainedBy: CosmeticSource
    /// May drop from the capsule machine (N5). Bot trophies, level titles and starters never do.
    public var capsuleEligible: Bool
    /// What the app applies: accent hex, DialSkin token, lighting preset id, app icon id, win-effect token
    /// or the title text.
    public var value: String
    /// Collection set this item counts toward (a "full set" sticker needs every member).
    public var setID: String?
}

public struct CosmeticSet: Sendable, Equatable {
    public var id: String
    public var name: String
    public var memberIDs: [String]
}

/// The whole catalog with lookups.
public struct CosmeticCatalog: Codable, Sendable, Equatable {
    public var version: Int
    public var items: [Cosmetic]

    public init(version: Int = 1, items: [Cosmetic]) {
        self.version = version
        self.items = items
    }

    public func item(_ id: String) -> Cosmetic? { items.first { $0.id == id } }
    public func items(ofKind kind: CosmeticKind) -> [Cosmetic] { items.filter { $0.kind == kind } }
    public func items(grantedAtLevel level: Int) -> [Cosmetic] { items.filter { $0.obtainedBy == .level(level) } }
    public func items(forTrophy botID: String) -> [Cosmetic] { items.filter { $0.obtainedBy == .botTrophy(botID) } }
    public func items(forSticker stickerID: String) -> [Cosmetic] { items.filter { $0.obtainedBy == .sticker(stickerID) } }
    public var starters: [Cosmetic] { items(grantedAtLevel: 0) }
    public var capsulePool: [Cosmetic] { items.filter(\.capsuleEligible) }

    public var sets: [CosmeticSet] {
        var order: [String] = []
        var members: [String: [String]] = [:]
        for it in items {
            guard let s = it.setID else { continue }
            if members[s] == nil { order.append(s); members[s] = [] }
            members[s]?.append(it.id)
        }
        return order.map { CosmeticSet(id: $0, name: Self.setName($0), memberIDs: members[$0] ?? []) }
    }

    static func setName(_ id: String) -> String {
        switch id {
        case "set.tier-1": return "Tier 1 Collection"
        case "set.tier-2": return "Tier 2 Collection"
        case "set.tier-3": return "Tier 3 Collection"
        case "set.tier-4": return "Tier 4 Collection"
        case "set.tier-5": return "Final Boss Collection"
        case "set.dials": return "Dial Collection"
        default: return id
        }
    }

    public func completeSets(owned: Set<String>) -> [CosmeticSet] {
        sets.filter { !$0.memberIDs.isEmpty && $0.memberIDs.allSatisfy(owned.contains) }
    }

    /// The cosmetic that a Faceoff unlock item resolves to, so every `FaceoffProgress` unlock is usable.
    /// Opponent unlocks are ladder state, not cosmetics (nil).
    public func cosmeticID(for unlock: FaceoffUnlockItem) -> String? {
        switch unlock {
        case .lightingPreset(let id):
            return items.first { $0.kind == .lightingLook && $0.value == id }?.id
        case .accentColor(let hex):
            return items.first { $0.kind == .accentColor && $0.value.uppercased() == hex.uppercased() }?.id
        case .appIcon(let id):
            return items.first { $0.kind == .appIcon && $0.value == id }?.id
        case .opponent:
            return nil
        }
    }

    public func jsonData() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(self)
    }

    public static let builtIn: CosmeticCatalog = CosmeticCatalog(items: CosmeticDefaults.items(roster: .builtIn))
}

// MARK: - Embedded defaults

enum CosmeticDefaults {
    static func make(_ id: String, _ kind: CosmeticKind, _ name: String, _ rarity: CosmeticRarity,
                     _ source: CosmeticSource, _ value: String, capsule: Bool = false,
                     set: String? = nil) -> Cosmetic {
        Cosmetic(id: id, kind: kind, name: name, rarity: rarity, obtainedBy: source,
                 capsuleEligible: capsule, value: value, setID: set)
    }

    static func tierRarity(_ tier: Int) -> CosmeticRarity {
        switch tier {
        case 1, 2: return .common
        case 3: return .rare
        case 4: return .epic
        default: return .legendary
        }
    }

    static func items(roster: PersonaRoster) -> [Cosmetic] {
        var out: [Cosmetic] = []

        // Bot trophies: the exact items `FaceoffProgress.unlockTable` grants. Values come from the roster so
        // they can never drift from the Faceoff unlock table.
        for p in roster.personas {
            let rarity = tierRarity(p.tier)
            let set = "set.tier-\(p.tier)"
            let base = p.title.hasPrefix("The ") ? String(p.title.dropFirst(4)) : p.title
            out.append(make(p.unlock.lightingPresetID, .lightingLook, base + " Lights", rarity,
                            .botTrophy(p.id), p.unlock.lightingPresetID, set: set))
            out.append(make("accent." + p.id, .accentColor, base + " Accent", rarity,
                            .botTrophy(p.id), p.unlock.accentColorHex, set: set))
            if let icon = p.unlock.appIconID {
                out.append(make("icon." + icon, .appIcon, base + " Icon", rarity,
                                .botTrophy(p.id), icon, set: set))
            }
        }

        // Level titles: one every 5 levels, shown under the owner's name in the 1v1 lobby.
        for (level, name) in LevelCurve.titles {
            let rarity: CosmeticRarity
            switch level {
            case ..<15: rarity = .common
            case ..<30: rarity = .rare
            case ..<45: rarity = .epic
            default: rarity = .legendary
            }
            out.append(make("title." + slug(name), .title, name, rarity, .level(level), name))
        }
        out.append(make("title.featherweight", .title, "Featherweight", .rare, .sticker("feather"), "Featherweight"))
        out.append(make("title.metronome", .title, "Metronome", .rare, .sticker("clockwork"), "Metronome"))

        // Dial skins (arc style only; geometry and readability unchanged).
        out.append(make("dial.solid", .dialSkin, "Solid", .common, .level(0), "solid", set: "set.dials"))
        out.append(make("dial.segmented", .dialSkin, "Segmented", .common, .level(2), "segmented", set: "set.dials"))
        out.append(make("dial.dotted", .dialSkin, "Dotted", .common, .level(4), "dotted", set: "set.dials"))
        out.append(make("dial.comet-tail", .dialSkin, "Comet Tail", .rare, .level(8), "cometTail", set: "set.dials"))
        out.append(make("dial.tapered", .dialSkin, "Tapered", .epic, .level(22), "tapered", set: "set.dials"))
        out.append(make("dial.ticked", .dialSkin, "Ticked", .rare, .sticker("clockwork"), "ticked", set: "set.dials"))
        out.append(make("dial.dashed", .dialSkin, "Dashed", .common, .capsule, "dashed", capsule: true, set: "set.dials"))
        out.append(make("dial.braided", .dialSkin, "Braided", .epic, .capsule, "braided", capsule: true, set: "set.dials"))

        // Win effects (replace the theme's celebration effect).
        out.append(make("effect.leaf-burst", .winEffect, "Leaf Burst", .common, .level(3), "leafBurst"))
        out.append(make("effect.smoke-ring", .winEffect, "Smoke Ring", .common, .level(7), "smokeRing"))
        out.append(make("effect.sparkle", .winEffect, "Sparkle", .rare, .level(12), "sparkle"))
        out.append(make("effect.ember-rain", .winEffect, "Ember Rain", .rare, .level(17), "emberRain"))
        out.append(make("effect.aurora-wash", .winEffect, "Aurora Wash", .epic, .level(28), "auroraWash"))
        out.append(make("effect.pollen-drift", .winEffect, "Pollen Drift", .rare, .sticker("feather"), "pollenDrift"))
        out.append(make("effect.bubble-pop", .winEffect, "Bubble Pop", .common, .capsule, "bubblePop", capsule: true))
        out.append(make("effect.prism-flash", .winEffect, "Prism Flash", .epic, .capsule, "prismFlash", capsule: true))
        out.append(make("effect.golden-bloom", .winEffect, "Golden Bloom", .legendary, .capsule, "goldenBloom", capsule: true))

        // Accent colours (the theme engine derives accentText and onAccent from these).
        out.append(make("accent.fresh-leaf", .accentColor, "Fresh Leaf", .common, .level(1), "#58A65C"))
        out.append(make("accent.sky-hit", .accentColor, "Sky Hit", .common, .level(6), "#4FA3D9"))
        out.append(make("accent.lime-zest", .accentColor, "Lime Zest", .common, .level(9), "#A7C957"))
        out.append(make("accent.rose-hash", .accentColor, "Rose Hash", .rare, .level(11), "#D4728C"))
        out.append(make("accent.amber-resin", .accentColor, "Amber Resin", .rare, .level(14), "#D98E04"))
        out.append(make("accent.ice-water", .accentColor, "Ice Water", .rare, .level(19), "#7FD6E0"))
        out.append(make("accent.purple-haze", .accentColor, "Purple Haze", .epic, .level(24), "#8E5BD6"))
        out.append(make("accent.ember", .accentColor, "Ember", .epic, .level(32), "#E4572E"))
        out.append(make("accent.starlit-violet", .accentColor, "Starlit Violet", .legendary, .level(46), "#B388FF"))
        out.append(make("accent.perfect-teal", .accentColor, "Perfect Teal", .epic, .sticker("perfect-round"), "#2EC4B6"))
        out.append(make("accent.ash-grey", .accentColor, "Ash Grey", .common, .capsule, "#9AA0A6", capsule: true))
        out.append(make("accent.magma", .accentColor, "Magma", .rare, .capsule, "#FF5E3A", capsule: true))

        // Lighting looks beyond the bot ones (the Lights tab lists them under "Unlocked").
        out.append(make("look.golden-hour", .lightingLook, "Golden Hour", .rare, .level(16), "look.golden-hour"))
        out.append(make("look.deep-forest", .lightingLook, "Deep Forest", .rare, .level(21), "look.deep-forest"))
        out.append(make("look.northern-lights", .lightingLook, "Northern Lights", .epic, .level(36), "look.northern-lights"))
        out.append(make("look.clear-glass", .lightingLook, "Clear Glass", .common, .sticker("fresh-glass"), "look.clear-glass"))
        out.append(make("look.ember-glow", .lightingLook, "Ember Glow", .rare, .capsule, "look.ember-glow", capsule: true))
        out.append(make("look.starfield", .lightingLook, "Starfield", .legendary, .capsule, "look.starfield", capsule: true))

        // App icons beyond the Final Boss's "lungs-of-steel" (assets are drawn in the app milestone).
        out.append(make("icon.kief", .appIcon, "Kief", .rare, .level(26), "kief"))
        out.append(make("icon.gold-leaf", .appIcon, "Gold Leaf", .epic, .level(42), "gold-leaf"))
        out.append(make("icon.resin-drop", .appIcon, "Resin Drop", .epic, .capsule, "resin-drop", capsule: true))

        // R4: theme accessories are free starters, never earned by consumption or capsule wagers.
        out.append(make("dial.instrument", .dialSkin, "Ruled Instrument", .common, .level(0), "instrument"))
        out.append(make("effect.dither-dissolve", .winEffect, "Dither Dissolve", .common, .level(0), "dissolve"))
        out.append(make("icon.alchemy", .appIcon, "Alchemy", .common, .level(0), "alchemy"))
        return out
    }

    static func slug(_ s: String) -> String {
        String(s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" })
    }
}

// MARK: - Owned / equipped

public struct OwnedCosmetic: Codable, Sendable, Equatable {
    public var id: String
    /// Local day the item was obtained (`yyyy-MM-dd`); empty for starters.
    public var obtainedOn: String
}

/// What the owner has switched on, by cosmetic id. nil = the theme default.
public struct EquippedCosmetics: Codable, Sendable, Equatable {
    public var accentColor: String?
    public var dialSkin: String?
    public var lightingLook: String?
    public var appIcon: String?
    public var winEffect: String?
    public var title: String?
    public init() {}

    public func id(for kind: CosmeticKind) -> String? {
        switch kind {
        case .accentColor: return accentColor
        case .dialSkin: return dialSkin
        case .lightingLook: return lightingLook
        case .appIcon: return appIcon
        case .winEffect: return winEffect
        case .title: return title
        }
    }

    public mutating func set(_ id: String?, for kind: CosmeticKind) {
        switch kind {
        case .accentColor: accentColor = id
        case .dialSkin: dialSkin = id
        case .lightingLook: lightingLook = id
        case .appIcon: appIcon = id
        case .winEffect: winEffect = id
        case .title: title = id
        }
    }

    public var all: [String] { CosmeticKind.allCases.compactMap { id(for: $0) } }

    private enum CodingKeys: String, CodingKey { case accentColor, dialSkin, lightingLook, appIcon, winEffect, title }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        accentColor = try c.decodeIfPresent(String.self, forKey: .accentColor)
        dialSkin = try c.decodeIfPresent(String.self, forKey: .dialSkin)
        lightingLook = try c.decodeIfPresent(String.self, forKey: .lightingLook)
        appIcon = try c.decodeIfPresent(String.self, forKey: .appIcon)
        winEffect = try c.decodeIfPresent(String.self, forKey: .winEffect)
        title = try c.decodeIfPresent(String.self, forKey: .title)
    }
}
