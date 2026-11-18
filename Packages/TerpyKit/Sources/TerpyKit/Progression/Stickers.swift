import Foundation

// Sticker book (§5.3). The embedded definitions below are the source of truth;
// `App/Resources/Stickers.json` is generated from them (see ProgressionResourceTests).
// Every predicate is a pure function of the event, the incrementally kept stats and the collection.

public enum StickerGroup: String, Codable, Sendable, CaseIterable {
    case technique, faceoff, care, cadence, collection
}

/// Component thresholds the technique stickers share with the quest templates and stats.
public enum StickerThresholds {
    /// Points out of 25.
    public static let featherSmoothness = 22.0
    /// Points out of 20.
    public static let clockworkConsistency = 18.0
    /// Full marks, with a hair of float tolerance.
    public static let fullTiming = 24.995
    public static let fullSmoothness = 24.995
    public static let lowAndSlowScore = 85.0
    public static let perfectScore = 95.0
    public static let giantKillerGap = 300.0
}

public struct StickerContext: Sendable {
    public var event: ProgressionEvent
    /// Stats already updated for `event`.
    public var stats: ProgressionStats
    public var level: Int
    public var owned: Set<String>
    public var equipped: EquippedCosmetics
    public var catalog: CosmeticCatalog
    public var roster: PersonaRoster
    /// Theme ids that must each be tried for "every theme tried".
    public var requiredThemeIDs: [String]

    public init(event: ProgressionEvent, stats: ProgressionStats, level: Int, owned: Set<String>,
                equipped: EquippedCosmetics, catalog: CosmeticCatalog = .builtIn,
                roster: PersonaRoster = .builtIn, requiredThemeIDs: [String] = StickerBook.defaultThemeIDs) {
        self.event = event
        self.stats = stats
        self.level = level
        self.owned = owned
        self.equipped = equipped
        self.catalog = catalog
        self.roster = roster
        self.requiredThemeIDs = requiredThemeIDs
    }

    var match: MatchSummary? {
        if case .match(let m) = event { return m }
        return nil
    }

    /// Any counted round of the event's match satisfies `test`.
    func anyCountedRound(_ test: (RoundSummary) -> Bool) -> Bool {
        guard let m = match else { return false }
        return m.countedRounds.contains(where: test)
    }
}

/// Codable face of a sticker (what `Stickers.json` holds).
public struct StickerInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var group: StickerGroup
    /// Shown as a silhouette until earned.
    public var hidden: Bool
    /// How to earn it (spoken for visible stickers; revealed on earning for hidden ones).
    public var howTo: String
}

public struct StickerDef: Sendable, Identifiable {
    public var info: StickerInfo
    public var rule: @Sendable (StickerContext) -> Bool
    public var id: String { info.id }
}

public struct StickerCatalog: Codable, Sendable, Equatable {
    public var version: Int
    public var stickers: [StickerInfo]
}

public enum StickerBook {
    public static let defaultThemeIDs: [String] = ["glassware", "soft-clay", "sage", "grandaddy-purp"]

    public static let all: [StickerDef] = StickerDefaults.defs
    public static func def(_ id: String) -> StickerDef? { all.first { $0.id == id } }

    public static var catalog: StickerCatalog { StickerCatalog(version: 1, stickers: all.map(\.info)) }

    public static func jsonData() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(catalog)
    }

    /// Ids of stickers not yet in `earned` whose predicate now holds, in catalog order.
    public static func evaluate(_ context: StickerContext, earned: Set<String>) -> [String] {
        all.filter { !earned.contains($0.id) && $0.rule(context) }.map(\.id)
    }
}

enum StickerDefaults {
    typealias Rule = @Sendable (StickerContext) -> Bool

    static func s(_ id: String, _ name: String, _ group: StickerGroup, _ howTo: String,
                  hidden: Bool = false, _ rule: @escaping Rule) -> StickerDef {
        StickerDef(info: StickerInfo(id: id, name: name, group: group, hidden: hidden, howTo: howTo), rule: rule)
    }

    /// A beat of a bot of every listed id.
    static func tierCleared(_ tier: Int) -> Rule {
        { ctx in
            guard ctx.match != nil else { return false }
            let ids = ctx.roster.personas(inTier: tier).map(\.id)
            return !ids.isEmpty && ids.allSatisfy(ctx.stats.beatenBotIDs.contains)
        }
    }

    static let defs: [StickerDef] = technique + faceoff + care + cadence + collection

    // MARK: Technique

    static let technique: [StickerDef] = [
        s("feather", "Feather", .technique,
          "A round with zero ease-off warnings and smoothness of 22 or more.") { ctx in
            ctx.anyCountedRound { $0.easeOffWarnings == 0 && $0.smoothness >= StickerThresholds.featherSmoothness }
        },
        s("clockwork", "Clockwork", .technique,
          "Consistency of 18 or more in three counted rounds running.") { ctx in
            ctx.match != nil && ctx.stats.consistencyRun >= 3
        },
        s("on-the-dot", "On the Dot", .technique, "Timing 25 out of 25 in a round.") { ctx in
            ctx.anyCountedRound { $0.timing >= StickerThresholds.fullTiming }
        },
        s("low-and-slow", "Low and Slow", .technique, "Score 85 or more on a Flavor-band profile.") { ctx in
            ctx.anyCountedRound { $0.isFlavorBand && $0.score >= StickerThresholds.lowAndSlowScore }
        },
        s("perfect-round", "Perfect Round", .technique, "A Rip Score of 95 or more in a round.") { ctx in
            ctx.anyCountedRound { $0.score >= StickerThresholds.perfectScore }
        },
        s("glass-smooth", "Glass Smooth", .technique, "Smoothness 25 out of 25 in a round.", hidden: true) { ctx in
            ctx.anyCountedRound { $0.smoothness >= StickerThresholds.fullSmoothness }
        },
        s("thermostat", "Thermostat", .technique, "Temperature adherence of 19 or more in a round.") { ctx in
            ctx.anyCountedRound { $0.temperatureAdherence >= 19 }
        },
        s("zero-waste", "Zero Waste", .technique, "Efficiency of 9.5 or more in a round.") { ctx in
            ctx.anyCountedRound { $0.efficiency >= 9.5 }
        },
        s("ace-match", "Ace Match", .technique, "Average 90 or more over at least two counted rounds of a match.") { ctx in
            guard let m = ctx.match, m.countedRounds.count >= 2, let avg = m.techniqueAverage else { return false }
            return avg >= 90
        },
        s("quiet-match", "Quiet Match", .technique, "Finish a match of two or more counted rounds with no ease-off warnings.") { ctx in
            guard let m = ctx.match else { return false }
            return m.countedRounds.count >= 2 && m.easeOffWarnings == 0
        }
    ]

    // MARK: Faceoff

    static let faceoff: [StickerDef] = [
        s("first-blood", "First Blood", .faceoff, "Beat a bot for the first time.") { ctx in
            ctx.match?.countsAsBeat ?? false
        },
        s("giant-killer", "Giant Killer", .faceoff, "Beat a bot rated 300 or more above you.") { ctx in
            guard let m = ctx.match, m.countsAsBeat, let r = m.botRating else { return false }
            return r - m.playerRatingBefore >= StickerThresholds.giantKillerGap
        },
        s("clean-sweep", "Clean Sweep", .faceoff, "Win a multi-round match without losing a round.") { ctx in
            guard let m = ctx.match, m.countsAsBeat, m.rounds.count >= 2 else { return false }
            return m.rounds.allSatisfy(\.wonRound)
        },
        s("comeback", "Comeback", .faceoff, "Win a match after losing round 1.") { ctx in
            guard let m = ctx.match, m.countsAsBeat, let first = m.rounds.first else { return false }
            return first.winner == .opponent
        },
        s("tier-1-cleared", "Tier 1 Cleared", .faceoff, "Beat every bot in Tier 1.", tierCleared(1)),
        s("tier-2-cleared", "Tier 2 Cleared", .faceoff, "Beat every bot in Tier 2.", tierCleared(2)),
        s("tier-3-cleared", "Tier 3 Cleared", .faceoff, "Beat every bot in Tier 3.", tierCleared(3)),
        s("tier-4-cleared", "Tier 4 Cleared", .faceoff, "Beat every bot in Tier 4.", tierCleared(4)),
        s("lungs-of-steel", "Lungs of Steel", .faceoff, "Beat the Final Boss.") { ctx in
            guard let m = ctx.match else { return false }
            return m.countsAsBeat && m.isFinalBoss
        },
        s("dead-heat", "Dead Heat", .faceoff, "Finish a match against a bot level.", hidden: true) { ctx in
            guard let m = ctx.match else { return false }
            return m.result == .draw && m.botID != nil && !m.isGhost && !m.countedRounds.isEmpty
        },
        s("ghost-buster", "Ghost Buster", .faceoff, "Beat your own ghost.") { ctx in
            guard let m = ctx.match else { return false }
            return m.isGhost && m.result == .win && !m.countedRounds.isEmpty
        },
        s("roster-run", "Roster Run", .faceoff, "Beat seven different bots.") { ctx in
            ctx.match != nil && ctx.stats.beatenBotIDs.count >= 7
        },
        s("full-roster", "Full Roster", .faceoff, "Beat every bot, Final Boss included.", hidden: true) { ctx in
            guard ctx.match != nil else { return false }
            let ids = ctx.roster.personas.map(\.id)
            return !ids.isEmpty && ids.allSatisfy(ctx.stats.beatenBotIDs.contains)
        }
    ]

    // MARK: Care (the care pay rule decides these too)

    static let care: [StickerDef] = [
        s("fresh-glass", "Fresh Glass", .care, "Log your first clean inside its due window.") { ctx in
            if case .care = ctx.event { return ctx.stats.cleansPaid >= 1 }
            return false
        },
        s("on-schedule", "On Schedule", .care, "Four cleans on time in a row.") { ctx in
            if case .care = ctx.event { return ctx.stats.onTimeCleanRun >= 4 }
            return false
        },
        s("spare-parts", "Spare Parts", .care, "Swap two different tracked parts on schedule.") { ctx in
            if case .care = ctx.event { return ctx.stats.partsSwappedPaid.count >= 2 }
            return false
        },
        s("long-haul", "Long Haul", .care, "Eight paid cleans.") { ctx in
            if case .care = ctx.event { return ctx.stats.cleansPaid >= 8 }
            return false
        },
        s("fresh-part", "Fresh Part", .care, "Swap a tracked part on schedule.") { ctx in
            if case .care = ctx.event { return ctx.stats.partsSwappedPaid.count >= 1 }
            return false
        }
    ]

    // MARK: Cadence

    static let cadence: [StickerDef] = [
        s("daily-first", "Daily Debut", .cadence, "Complete a Daily Challenge.") { ctx in
            ctx.stats.dailiesCompleted >= 1
        },
        s("daily-7", "Daily x7", .cadence, "Complete seven Daily Challenges.") { ctx in
            ctx.stats.dailiesCompleted >= 7
        },
        s("daily-30", "Daily x30", .cadence, "Complete thirty Daily Challenges.") { ctx in
            ctx.stats.dailiesCompleted >= 30
        },
        s("quest-first", "Quest Taker", .cadence, "Complete a weekly quest.") { ctx in
            ctx.stats.questsCompleted >= 1
        },
        s("quest-board-cleared", "Board Cleared", .cadence, "Complete all three weekly quests in one week.") { ctx in
            ctx.stats.boardsCleared >= 1
        },
        s("quest-weeks-4", "Four Boards", .cadence, "Clear the quest board in four different weeks.") { ctx in
            ctx.stats.boardsCleared >= 4
        },
        s("frost-saver", "Frost Saver", .cadence, "A streak freeze covered a missed day.", hidden: true) { ctx in
            if case .freezeSpent = ctx.event { return true }
            return false
        },
        s("level-10", "Level 10", .cadence, "Reach level 10.") { ctx in ctx.level >= 10 },
        s("level-25", "Level 25", .cadence, "Reach level 25.") { ctx in ctx.level >= 25 },
        s("level-50", "Level 50", .cadence, "Reach the level cap.", hidden: true) { ctx in ctx.level >= 50 }
    ]

    // MARK: Collection

    static let collection: [StickerDef] = [
        s("first-cosmetic", "First Find", .collection, "Own your first cosmetic beyond the starters.") { ctx in
            !ctx.owned.subtracting(Set(ctx.catalog.starters.map(\.id))).isEmpty
        },
        s("full-set", "Full Set", .collection, "Complete a cosmetic set.") { ctx in
            !ctx.catalog.completeSets(owned: ctx.owned).isEmpty
        },
        s("every-theme", "Every Theme", .collection, "Try every theme.") { ctx in
            !ctx.requiredThemeIDs.isEmpty && ctx.requiredThemeIDs.allSatisfy(ctx.stats.themesTried.contains)
        },
        s("collector", "Collector", .collection, "Own 25 cosmetics.") { ctx in ctx.owned.count >= 25 },
        s("curator", "Curator", .collection, "Own 50 cosmetics.") { ctx in ctx.owned.count >= 50 },
        s("rainbow", "Rainbow", .collection, "Own ten accent colours.", hidden: true) { ctx in
            ctx.owned.filter { ctx.catalog.item($0)?.kind == .accentColor }.count >= 10
        },
        s("dressed-up", "Dressed Up", .collection, "Have a cosmetic equipped in every slot.", hidden: true) { ctx in
            CosmeticKind.allCases.allSatisfy { ctx.equipped.id(for: $0) != nil }
        }
    ]
}
