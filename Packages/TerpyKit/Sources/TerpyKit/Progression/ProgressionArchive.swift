import Foundation

/// Everything the engine needs besides the archive: the calendar (local day, ISO week), tolerance breaks,
/// the catalogs, and an injected clock for `refresh` (events carry their own dates).
public struct ProgressionContext: Sendable {
    public var calendar: Calendar
    public var breaks: [ToleranceBreak]
    public var catalog: CosmeticCatalog
    public var roster: PersonaRoster
    public var requiredThemeIDs: [String]
    public var clock: any TerpyClock
    /// Wall-clock date that corresponds to `clock.now == 0`.
    public var clockOrigin: Date

    public init(calendar: Calendar, breaks: [ToleranceBreak] = [], catalog: CosmeticCatalog = .builtIn,
                roster: PersonaRoster = .builtIn, requiredThemeIDs: [String] = StickerBook.defaultThemeIDs,
                clock: any TerpyClock = SystemClock(), clockOrigin: Date = Date()) {
        self.calendar = calendar
        self.breaks = breaks
        self.catalog = catalog
        self.roster = roster
        self.requiredThemeIDs = requiredThemeIDs
        self.clock = clock
        self.clockOrigin = clockOrigin
    }

    public var now: Date { clockOrigin.addingTimeInterval(clock.now) }
}

/// Matches paid so far on a local day (the three-match limit) and personal bests paid.
public struct DayLedger: Codable, Sendable, Equatable {
    public var dayKey: String
    /// Every finished match that day, paid or not.
    public var matchesCounted: Int
    public var personalBestsPaid: Int
    public init(dayKey: String = "", matchesCounted: Int = 0, personalBestsPaid: Int = 0) {
        self.dayKey = dayKey
        self.matchesCounted = matchesCounted
        self.personalBestsPaid = personalBestsPaid
    }
}

public struct EarnedSticker: Codable, Sendable, Equatable {
    public var id: String
    public var earnedOn: String
}

/// What one call changed, for the result screen and the app's toasts.
public struct ProgressionResult: Sendable, Equatable {
    public var awards: [XPAward] = []
    public var xpGained: Int { awards.map(\.amount).reduce(0, +) }
    /// The match was one of the day's first three (pays match XP and personal bests).
    public var matchPaid = false
    /// Plain wording for the result screen when the day's limit was already used.
    public var matchLimitNote: String?
    public var dailyCompleted = false
    /// A Daily that was already completed today was replayed (pays nothing more).
    public var dailyReplay = false
    public var personalBests = 0
    public var careOutcome: CareOutcome?
    public var completedQuests: [String] = []
    public var boardCleared = false
    public var levelsGained: [Int] = []
    public var levelRewards: [LevelReward] = []
    public var newStickers: [String] = []
    public var newCosmetics: [String] = []
    /// The bot whose trophy was granted by this match.
    public var trophyBotID: String?
    public var freezesSpent = 0
}

public enum ProgressionArchiveError: Error, Equatable {
    /// The data was written by a newer app version.
    case newerVersion(Int)
}

/// The persisted Progression state (XP, level, Daily/streak/freezes, quests, stickers, cosmetics).
/// Included in the app backup. `version` drives migration: unknown fields are ignored, missing fields
/// take defaults, and data from a newer version is refused rather than silently downgraded.
public struct ProgressionArchive: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public var version: Int
    public internal(set) var xp: Int
    public internal(set) var level: Int
    public var dayLedger: DayLedger
    /// Best counted round Rip Score so far (0 = none yet; the first score only sets the baseline).
    public var personalBest: Double
    public var care: CareLedger
    public var daily: DailyState
    public var streak: StreakState
    public var quests: QuestBoard
    public var stats: ProgressionStats
    public var stickers: [EarnedSticker]
    public var owned: [OwnedCosmetic]
    public var equipped: EquippedCosmetics
    /// The last `Self.appliedMatchIDLimit` match ids `applyMatch` handled, oldest first. A repeat of one
    /// of them pays nothing (a result screen must not be able to book a match twice).
    public var appliedMatchIDs: [String] = []
    public static let appliedMatchIDLimit = 50

    public init(catalog: CosmeticCatalog = .builtIn) {
        version = Self.currentVersion
        xp = 0
        level = 0
        dayLedger = DayLedger()
        personalBest = 0
        care = CareLedger()
        daily = DailyState()
        streak = StreakState()
        quests = QuestBoard()
        stats = ProgressionStats()
        stickers = []
        owned = catalog.starters.map { OwnedCosmetic(id: $0.id, obtainedOn: "") }
        equipped = EquippedCosmetics()
    }

    private enum CodingKeys: String, CodingKey {
        case version, xp, level, dayLedger, personalBest, care, daily, streak, quests, stats, stickers, owned, equipped, appliedMatchIDs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let v = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
        if v > Self.currentVersion { throw ProgressionArchiveError.newerVersion(v) }
        // Version 0/1 → 1: no structural change yet; every field below is optional on read.
        version = Self.currentVersion
        xp = Swift.max(0, try c.decodeIfPresent(Int.self, forKey: .xp) ?? 0)
        level = LevelCurve.level(forXP: xp)
        dayLedger = try c.decodeIfPresent(DayLedger.self, forKey: .dayLedger) ?? DayLedger()
        personalBest = try c.decodeIfPresent(Double.self, forKey: .personalBest) ?? 0
        care = try c.decodeIfPresent(CareLedger.self, forKey: .care) ?? CareLedger()
        daily = try c.decodeIfPresent(DailyState.self, forKey: .daily) ?? DailyState()
        streak = try c.decodeIfPresent(StreakState.self, forKey: .streak) ?? StreakState()
        quests = try c.decodeIfPresent(QuestBoard.self, forKey: .quests) ?? QuestBoard()
        stats = try c.decodeIfPresent(ProgressionStats.self, forKey: .stats) ?? ProgressionStats()
        stickers = try c.decodeIfPresent([EarnedSticker].self, forKey: .stickers) ?? []
        owned = try c.decodeIfPresent([OwnedCosmetic].self, forKey: .owned) ?? []
        equipped = try c.decodeIfPresent(EquippedCosmetics.self, forKey: .equipped) ?? EquippedCosmetics()
        appliedMatchIDs = try c.decodeIfPresent([String].self, forKey: .appliedMatchIDs) ?? []
    }

    public static func decode(from data: Data) throws -> ProgressionArchive {
        try JSONDecoder().decode(ProgressionArchive.self, from: data)
    }

    public func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return try enc.encode(self)
    }

    public var ownedIDs: Set<String> { Set(owned.map(\.id)) }
    public var earnedStickerIDs: Set<String> { Set(stickers.map(\.id)) }
    public func isOwned(_ id: String) -> Bool { owned.contains { $0.id == id } }

    /// The title shown in the 1v1 lobby: the equipped title, else the one the level has reached.
    public func lobbyTitle(catalog: CosmeticCatalog = .builtIn) -> String? {
        if let id = equipped.title, let item = catalog.item(id) { return item.value }
        return LevelCurve.titleName(forLevel: level)
    }

    // MARK: Engine

    /// Roll the day, week and streak forward to `date`'s day (forward only). Call on app open and before
    /// every event. Returns events for the sticker pass.
    private mutating func prepare(date: Date, context: ProgressionContext, result: inout ProgressionResult) -> [ProgressionEvent] {
        let cal = context.calendar
        let day = DayKey.key(date, calendar: cal)
        if day > dayLedger.dayKey { dayLedger = DayLedger(dayKey: day) }
        let week = DayKey.weekKey(date, calendar: cal)
        if week > quests.weekKey { quests = WeeklyQuests.board(forWeekKey: week) }
        let spent = DailyStreak.settle(&streak, today: day, breaks: context.breaks, calendar: cal)
        guard spent > 0 else { return [] }
        result.freezesSpent = spent
        return [.freezeSpent]
    }

    /// Give out cosmetics not yet owned. Returns whether any were new.
    @discardableResult
    private mutating func grant(_ items: [Cosmetic], day: String, result: inout ProgressionResult) -> Bool {
        var any = false
        for item in items where !isOwned(item.id) {
            owned.append(OwnedCosmetic(id: item.id, obtainedOn: day))
            result.newCosmetics.append(item.id)
            any = true
        }
        return any
    }

    private mutating func addQuestAwards(_ ids: [String], result: inout ProgressionResult, events: inout [ProgressionEvent]) {
        for id in ids {
            result.awards.append(XPAward(source: .weeklyQuest, amount: XPRules.weeklyQuestXP, detail: id))
            result.completedQuests.append(id)
            stats.questsCompleted += 1
            events.append(.questCompleted(id: id))
        }
        if !quests.cleared, !quests.quests.isEmpty, quests.quests.allSatisfy(\.completed) {
            quests.cleared = true
            stats.boardsCleared += 1
            result.boardCleared = true
            events.append(.boardCleared(weekKey: quests.weekKey))
        }
    }

    /// Add the awards' XP, grant level rewards, then run the sticker pass over `events` until nothing new appears.
    private mutating func finish(events: [ProgressionEvent], day: String, context: ProgressionContext,
                                 result: inout ProgressionResult) {
        var queue = events
        let before = level
        xp += result.xpGained
        level = LevelCurve.level(forXP: xp)
        if level > before {
            for n in (before + 1)...level {
                let reward = LevelCurve.reward(forLevel: n, catalog: context.catalog)
                result.levelsGained.append(n)
                result.levelRewards.append(reward)
                if grant(reward.cosmeticIDs.compactMap { context.catalog.item($0) }, day: day, result: &result) {
                    queue.append(.collectionChanged)
                }
                queue.append(.levelUp(n))
            }
        }
        var passes = 0
        while !queue.isEmpty && passes < 64 {
            passes += 1
            let event = queue.removeFirst()
            let ctx = StickerContext(event: event, stats: stats, level: level, owned: ownedIDs, equipped: equipped,
                                     catalog: context.catalog, roster: context.roster,
                                     requiredThemeIDs: context.requiredThemeIDs)
            for id in StickerBook.evaluate(ctx, earned: earnedStickerIDs) {
                stickers.append(EarnedSticker(id: id, earnedOn: day))
                result.newStickers.append(id)
                if grant(context.catalog.items(forSticker: id), day: day, result: &result) {
                    queue.append(.collectionChanged)
                }
            }
        }
    }

    /// App open / day rollover: rotates the quest board, settles the streak (spending freezes).
    @discardableResult
    public mutating func refresh(context: ProgressionContext, now: Date? = nil) -> ProgressionResult {
        var result = ProgressionResult()
        let date = now ?? context.now
        let events = prepare(date: date, context: context, result: &result)
        finish(events: events, day: DayKey.key(date, calendar: context.calendar), context: context, result: &result)
        return result
    }

    /// A finished Faceoff match. Solo heat cycles have no entry point here and earn nothing.
    @discardableResult
    public mutating func applyMatch(_ m: MatchSummary, context: ProgressionContext) -> ProgressionResult {
        var result = ProgressionResult()
        // Already booked (a repeated finish): nothing changes and nothing is paid.
        guard !appliedMatchIDs.contains(m.id) else { return result }
        appliedMatchIDs.append(m.id)
        if appliedMatchIDs.count > Self.appliedMatchIDLimit {
            appliedMatchIDs.removeFirst(appliedMatchIDs.count - Self.appliedMatchIDLimit)
        }
        let cal = context.calendar
        let day = DayKey.key(m.endedAt, calendar: cal)
        var events = prepare(date: m.endedAt, context: context, result: &result)

        // Three-match daily limit: match XP and personal bests only for the first three matches of the local day.
        dayLedger.matchesCounted += 1
        let paid = dayLedger.matchesCounted <= XPRules.paidMatchesPerDay
        result.matchPaid = paid
        if !paid { result.matchLimitNote = XPRules.limitNote }

        if paid {
            let technique = XPRules.techniqueXP(m)
            if technique > 0 {
                result.awards.append(XPAward(source: .matchTechnique, amount: technique, detail: "average score"))
            }
            result.awards.append(XPAward(source: .matchResult, amount: XPRules.resultXP(m.result, ghost: m.isGhost),
                                         detail: m.result.rawValue))
        }

        // Personal best: a counted round above the best so far; the first score only sets the baseline.
        // Once per match, on the match's top counted round (a best-of-three gets no extra chances).
        let priorBest = personalBest
        if let top = m.countedRounds.max(by: { $0.score < $1.score }), top.score > priorBest + 1e-9 {
            if paid, priorBest > 0, dayLedger.personalBestsPaid < XPRules.maxPersonalBestsPerDay {
                dayLedger.personalBestsPaid += 1
                result.personalBests += 1
                result.awards.append(XPAward(source: .personalBest, amount: XPRules.personalBestXP,
                                             detail: "round \(top.round)"))
            }
            personalBest = top.score
        }

        // Daily Challenge: completed once per local day; replays pay nothing more.
        if let key = m.dailyKey, key == day, !m.countedRounds.isEmpty {
            if daily.isCompleted(day) {
                result.dailyReplay = true
            } else {
                daily.record(DailyCompletion(dayKey: day, result: m.result, score: m.techniqueAverage ?? 0, botID: m.botID))
                DailyStreak.complete(&streak, day: day, breaks: context.breaks, calendar: cal)
                stats.dailiesCompleted += 1
                result.dailyCompleted = true
                result.awards.append(XPAward(source: .dailyChallenge, amount: XPRules.dailyChallengeXP, detail: day))
                events.append(.dailyCompleted(dayKey: day))
            }
        }

        // Weekly quests see the match with the beaten set from before it.
        let prior = stats.beatenBotIDs
        let done = WeeklyQuests.apply(.match(m, priorBeatenBotIDs: prior), to: &quests)
        addQuestAwards(done, result: &result, events: &events)

        stats.absorb(m)

        // Bot trophy: its specific items, no randomness.
        if m.countsAsBeat, let bot = m.botID, !prior.contains(bot) {
            result.trophyBotID = bot
            grant(context.catalog.items(forTrophy: bot), day: day, result: &result)
            events.append(.collectionChanged)
        }
        events.append(.match(m))
        finish(events: events, day: day, context: context, result: &result)
        return result
    }

    /// A logged care action. Pays under the care rule only.
    @discardableResult
    public mutating func applyCare(_ e: CareEvent, context: ProgressionContext) -> ProgressionResult {
        var result = ProgressionResult()
        let cal = context.calendar
        let day = DayKey.key(e.date, calendar: cal)
        var events = prepare(date: e.date, context: context, result: &result)

        let eval = CareRules.evaluate(e, ledger: care, calendar: cal)
        care = eval.ledger
        result.careOutcome = eval.outcome
        if eval.outcome.paid {
            result.awards.append(XPAward(source: .care, amount: eval.outcome.xp, detail: e.kind.rawValue))
        }
        let done = WeeklyQuests.apply(.care(e, eval.outcome), to: &quests)
        addQuestAwards(done, result: &result, events: &events)
        stats.absorb(e, outcome: eval.outcome, wasLate: eval.wasLate)
        events.append(.care(e, eval.outcome))
        finish(events: events, day: day, context: context, result: &result)
        return result
    }

    /// Record that a theme was tried (for "every theme tried").
    @discardableResult
    public mutating func markThemeTried(_ themeID: String, context: ProgressionContext, now: Date? = nil) -> ProgressionResult {
        var result = ProgressionResult()
        let date = now ?? context.now
        let day = DayKey.key(date, calendar: context.calendar)
        var events = prepare(date: date, context: context, result: &result)
        if stats.themesTried.insert(themeID).inserted { events.append(.themeTried(themeID)) }
        finish(events: events, day: day, context: context, result: &result)
        return result
    }

    /// Equip an owned cosmetic in its kind's slot. Returns nil if it isn't owned or doesn't exist; otherwise the
    /// result of the sticker pass the change triggered (e.g. "Dressed Up").
    @discardableResult
    public mutating func equip(_ id: String, context: ProgressionContext, now: Date? = nil) -> ProgressionResult? {
        guard isOwned(id), let item = context.catalog.item(id) else { return nil }
        equipped.set(id, for: item.kind)
        var result = ProgressionResult()
        let day = DayKey.key(now ?? context.now, calendar: context.calendar)
        finish(events: [.collectionChanged], day: day, context: context, result: &result)
        return result
    }

    /// Add cosmetics won outside Progression (a capsule pull, N5) to the collection, then run the sticker pass
    /// over the change (Collector-style stickers). Unknown ids and ones already owned are ignored; nothing is equipped.
    @discardableResult
    public mutating func grantCosmetics(_ ids: [String], context: ProgressionContext, now: Date? = nil) -> ProgressionResult {
        var result = ProgressionResult()
        let day = DayKey.key(now ?? context.now, calendar: context.calendar)
        let items = ids.compactMap { context.catalog.item($0) }
        guard grant(items, day: day, result: &result) else { return result }
        finish(events: [.collectionChanged], day: day, context: context, result: &result)
        return result
    }

    /// Back to the theme default for a slot.
    public mutating func unequip(_ kind: CosmeticKind) { equipped.set(nil, for: kind) }

    /// Drop equipped ids that are no longer owned (after a restore from a different backup).
    public mutating func repairEquipped() {
        let have = ownedIDs
        for kind in CosmeticKind.allCases {
            if let id = equipped.id(for: kind), !have.contains(id) { equipped.set(nil, for: kind) }
        }
    }
}
