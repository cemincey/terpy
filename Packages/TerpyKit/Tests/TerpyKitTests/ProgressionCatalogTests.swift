import XCTest
@testable import TerpyKit

/// §5.3 sticker book, §5.4 cosmetics, contrast math, the archive, and the generated resource files.
final class ProgressionCatalogTests: XCTestCase {
    let ctx = PG.context()
    let catalog = CosmeticCatalog.builtIn

    // MARK: Cosmetics

    func testCatalogSizeKindsAndRarities() {
        XCTAssertTrue((55...80).contains(catalog.items.count), "count \(catalog.items.count)")
        XCTAssertEqual(Set(catalog.items.map(\.id)).count, catalog.items.count, "ids unique")
        for kind in CosmeticKind.allCases { XCTAssertFalse(catalog.items(ofKind: kind).isEmpty, "\(kind)") }
        for rarity in CosmeticRarity.allCases { XCTAssertTrue(catalog.items.contains { $0.rarity == rarity }, "\(rarity)") }
    }

    func testEveryFaceoffUnlockResolvesToItsBotsTrophyCosmetic() {
        let table = FaceoffProgress.unlockTable()
        XCTAssertEqual(table.count, PersonaRoster.builtIn.personas.count)
        for (bot, items) in table {
            for unlock in items {
                guard let id = catalog.cosmeticID(for: unlock), let item = catalog.item(id) else {
                    XCTFail("\(bot): \(unlock) has no cosmetic"); continue
                }
                XCTAssertEqual(item.obtainedBy, .botTrophy(bot), "\(bot) \(unlock)")
            }
            XCTAssertEqual(Set(catalog.items(forTrophy: bot).map(\.id)).count, items.count, bot)
        }
        XCTAssertEqual(catalog.cosmeticID(for: .opponent("snoop-dogg")), nil)
    }

    func testPersonaLightingIdsAndLungsOfSteelIconExist() {
        for p in PersonaRoster.builtIn.personas {
            let look = catalog.item("persona." + p.id)
            XCTAssertEqual(look?.kind, .lightingLook)
            XCTAssertEqual(look?.value, p.unlock.lightingPresetID)
        }
        let icon = catalog.item("icon.lungs-of-steel")
        XCTAssertEqual(icon?.kind, .appIcon)
        XCTAssertEqual(icon?.value, "lungs-of-steel")
        XCTAssertEqual(icon?.rarity, .legendary)
    }

    func testCapsuleFlagOnlyOnCapsuleItemsAndPoolCoversEveryRarity() {
        for it in catalog.items { XCTAssertEqual(it.capsuleEligible, it.obtainedBy == .capsule, it.id) }
        for rarity in CosmeticRarity.allCases { XCTAssertTrue(catalog.capsulePool.contains { $0.rarity == rarity }, "\(rarity)") }
        XCTAssertFalse(catalog.capsulePool.contains { $0.kind == .title })
    }

    func testStickerAndLevelSourcesPointAtRealThings() {
        let stickerIDs = Set(StickerBook.all.map(\.id))
        for it in catalog.items {
            switch it.obtainedBy {
            case .sticker(let s): XCTAssertTrue(stickerIDs.contains(s), it.id)
            case .botTrophy(let b): XCTAssertNotNil(PersonaRoster.builtIn.personas.first { $0.id == b }, it.id)
            case .level(let n): XCTAssertTrue((0...50).contains(n), it.id)
            case .capsule: break
            }
        }
        XCTAssertEqual(catalog.starters.map(\.id), ["dial.solid", "dial.instrument", "effect.dither-dissolve", "icon.alchemy"])
    }

    func testSetsAndCompleteSets() {
        let tier1 = catalog.sets.first { $0.id == "set.tier-1" }
        XCTAssertEqual(tier1?.memberIDs.count, 4)   // two bots, lights + accent each
        XCTAssertEqual(catalog.completeSets(owned: Set(tier1?.memberIDs ?? [])).map(\.id), ["set.tier-1"])
        XCTAssertTrue(catalog.completeSets(owned: []).isEmpty)
    }

    func testEquipRequiresOwnershipAndFillsTheKindSlot() {
        var a = ProgressionArchive()
        XCTAssertNil(a.equip("accent.ember", context: ctx))
        XCTAssertNotNil(a.equip("dial.solid", context: ctx))
        XCTAssertEqual(a.equipped.dialSkin, "dial.solid")
        a.unequip(.dialSkin)
        XCTAssertNil(a.equipped.dialSkin)
    }

    func testSourceCodableRoundTrip() throws {
        let sources: [CosmeticSource] = [.level(7), .botTrophy("berner"), .sticker("feather"), .capsule]
        let data = try JSONEncoder().encode(sources)
        XCTAssertEqual(try JSONDecoder().decode([CosmeticSource].self, from: data), sources)
    }

    // MARK: Contrast

    func testRatioExtremesAndParsing() throws {
        XCTAssertEqual(ColorContrast.ratio(hex: "#000000", "#FFFFFF") ?? 0, 21, accuracy: 0.001)
        XCTAssertEqual(ColorContrast.ratio(hex: "#FFF", "#ffffff") ?? 0, 1, accuracy: 1e-9)
        XCTAssertNil(ColorContrast.parse(hex: "#12"))
        XCTAssertNil(ColorContrast.parse(hex: "zzzzzz"))
        XCTAssertEqual(ColorContrast.hex(try XCTUnwrap(ColorContrast.parse(hex: "1f6f8b"))), "#1F6F8B")
    }

    func testFailingBotAccentIsLightenedUntilItPasses() throws {
        let surface = "#121212"
        let raw = try XCTUnwrap(ColorContrast.ratio(hex: "#1F6F8B", surface))
        XCTAssertLessThan(raw, 4.5)
        let text = try XCTUnwrap(ColorContrast.accentText(accentHex: "#1F6F8B", surfaceHex: surface))
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(ColorContrast.ratio(hex: text, surface)), 4.5)
        // Lightened: every channel is at least the original's.
        let a = try XCTUnwrap(ColorContrast.parse(hex: "#1F6F8B"))
        let t = try XCTUnwrap(ColorContrast.parse(hex: text))
        XCTAssertTrue(t.r >= a.r && t.g >= a.g && t.b >= a.b)
    }

    func testPassingAccentIsUnchangedAndLightSurfaceDarkens() throws {
        XCTAssertEqual(ColorContrast.accentText(accentHex: "#F2C14E", surfaceHex: "#121212"), "#F2C14E")
        let onLight = try XCTUnwrap(ColorContrast.accentText(accentHex: "#F2C14E", surfaceHex: "#FFFFFF"))
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(ColorContrast.ratio(hex: onLight, "#FFFFFF")), 4.5)
        XCTAssertNotEqual(onLight, "#F2C14E")
    }

    func testOnAccentPicksBlackOrWhite() {
        XCTAssertEqual(ColorContrast.onAccent(accentHex: "#F2C14E"), "#000000")
        XCTAssertEqual(ColorContrast.onAccent(accentHex: "#1F6F8B"), "#FFFFFF")
        XCTAssertEqual(ColorContrast.onAccent(accentHex: "#FFFFFF"), "#000000")
        XCTAssertNil(ColorContrast.onAccent(accentHex: "nope"))
    }

    func testEveryCatalogAccentDerivesAccessiblyOnDarkSurfaces() throws {
        for surface in ["#0B0B0F", "#121212", "#1B1F1B", "#241B33"] {
            for item in catalog.items(ofKind: .accentColor) {
                let d = try XCTUnwrap(ColorContrast.derive(accentHex: item.value, surfaceHex: surface), item.id)
                XCTAssertGreaterThanOrEqual(d.textRatio, 4.5, "\(item.id) on \(surface)")
                XCTAssertGreaterThanOrEqual(d.onAccentRatio, 4.5, "\(item.id) onAccent")
            }
        }
    }

    // MARK: Sticker book

    func testStickerBookShape() {
        let all = StickerBook.all
        XCTAssertTrue((38...50).contains(all.count), "count \(all.count)")
        XCTAssertEqual(Set(all.map(\.id)).count, all.count)
        for g in StickerGroup.allCases { XCTAssertTrue(all.contains { $0.info.group == g }, "\(g)") }
        XCTAssertTrue(all.contains { $0.info.hidden })
        XCTAssertTrue(all.contains { !$0.info.hidden })
        // Names from the brief exist.
        for id in ["feather", "clockwork", "on-the-dot", "low-and-slow", "perfect-round", "first-blood", "giant-killer",
                   "clean-sweep", "comeback", "lungs-of-steel", "fresh-glass", "on-schedule", "spare-parts",
                   "daily-7", "daily-30", "quest-board-cleared", "quest-weeks-4", "first-cosmetic", "full-set", "every-theme"] {
            XCTAssertNotNil(StickerBook.def(id), id)
        }
    }

    func testFeatherNeedsZeroWarningsAndSmoothness() {
        var a = ProgressionArchive()
        let warned: [RoundSummary] = [RoundSummary(round: 1, score: 80, smoothness: 23, easeOffWarnings: 1)]
        a.applyMatch(PG.match(PG.d(2026, 11, 18), rounds: warned), context: ctx)
        XCTAssertFalse(a.earnedStickerIDs.contains("feather"))
        let clean: [RoundSummary] = [RoundSummary(round: 1, score: 80, smoothness: 22, easeOffWarnings: 0)]
        let r = a.applyMatch(PG.match(PG.d(2026, 11, 18), rounds: clean), context: ctx)
        XCTAssertTrue(r.newStickers.contains("feather"))
        // Its cosmetic rewards arrive with it.
        XCTAssertTrue(a.isOwned("title.featherweight"))
        XCTAssertTrue(a.isOwned("effect.pollen-drift"))
    }

    func testEvaluationIsIncrementalAndNeverRepeats() {
        var a = ProgressionArchive()
        let rounds: [RoundSummary] = [RoundSummary(round: 1, score: 96, timing: 25, smoothness: 25)]
        let first = a.applyMatch(PG.match(PG.d(2026, 11, 18), rounds: rounds), context: ctx)
        XCTAssertTrue(Set(first.newStickers).isSuperset(of: ["perfect-round", "on-the-dot", "glass-smooth"]))
        let count = a.stickers.count
        let again = a.applyMatch(PG.match(PG.d(2026, 11, 18), rounds: rounds), context: ctx)
        XCTAssertTrue(again.newStickers.isEmpty)
        XCTAssertEqual(a.stickers.count, count)
        XCTAssertEqual(Set(a.stickers.map(\.id)).count, a.stickers.count)
    }

    func testClockworkNeedsThreeConsistentRoundsRunning() {
        var a = ProgressionArchive()
        func play(_ cons: Double) -> ProgressionResult {
            let r: [RoundSummary] = [RoundSummary(round: 1, score: 70, consistency: cons)]
            return a.applyMatch(PG.match(PG.d(2026, 11, 18), rounds: r), context: ctx)
        }
        _ = play(19); _ = play(19)
        _ = play(10)    // breaks the run
        _ = play(19); _ = play(19)
        XCTAssertFalse(a.earnedStickerIDs.contains("clockwork"))
        XCTAssertTrue(play(19).newStickers.contains("clockwork"))
    }

    func testFaceoffStickersAndBotTrophy() {
        var a = ProgressionArchive()
        let rounds: [RoundSummary] = [RoundSummary(round: 1, score: 70, winner: .opponent),
                                      RoundSummary(round: 2, score: 80), RoundSummary(round: 3, score: 85)]
        let r = a.applyMatch(PG.match(PG.d(2026, 11, 18), bot: "kid-cudi", result: .win, playerRating: 900, rounds: rounds),
                             context: ctx)
        XCTAssertTrue(Set(r.newStickers).isSuperset(of: ["first-blood", "comeback", "giant-killer"]))   // 1200 vs 900
        XCTAssertFalse(r.newStickers.contains("clean-sweep"))
        XCTAssertEqual(r.trophyBotID, "kid-cudi")
        XCTAssertTrue(a.isOwned("persona.kid-cudi"))
        XCTAssertTrue(a.isOwned("accent.kid-cudi"))
        // Beating the same bot again grants no second trophy.
        let again = a.applyMatch(PG.match(PG.d(2026, 11, 18), bot: "kid-cudi", scores: [80]), context: ctx)
        XCTAssertNil(again.trophyBotID)
    }

    func testTierClearedAndFinalBoss() {
        var a = ProgressionArchive()
        let t1 = PersonaRoster.builtIn.personas(inTier: 1).map(\.id)
        XCTAssertEqual(t1.count, 2)
        a.applyMatch(PG.match(PG.d(2026, 11, 18), bot: t1[0], scores: [80, 80]), context: ctx)
        XCTAssertFalse(a.earnedStickerIDs.contains("tier-1-cleared"))
        a.applyMatch(PG.match(PG.d(2026, 11, 18), bot: t1[1], scores: [80, 80]), context: ctx)
        XCTAssertTrue(a.earnedStickerIDs.contains("tier-1-cleared"))
        XCTAssertTrue(a.earnedStickerIDs.contains("clean-sweep"))
        let boss = a.applyMatch(PG.match(PG.d(2026, 11, 19), bot: "chief-keef", scores: [90, 90]), context: ctx)
        XCTAssertTrue(boss.newStickers.contains("lungs-of-steel"))
        XCTAssertTrue(a.isOwned("icon.lungs-of-steel"))
    }

    func testUnratedWinsDoNotCountAsBeats() {
        var a = ProgressionArchive()
        let rounds: [RoundSummary] = [RoundSummary(round: 1, score: 80, counted: false)]
        let r = a.applyMatch(PG.match(PG.d(2026, 11, 18), result: .win, rounds: rounds), context: ctx)
        XCTAssertFalse(r.newStickers.contains("first-blood"))
        XCTAssertNil(r.trophyBotID)
        let ghost = a.applyMatch(PG.match(PG.d(2026, 11, 18), mode: .ghost, bot: nil, scores: [80]), context: ctx)
        XCTAssertTrue(ghost.newStickers.contains("ghost-buster"))
        XCTAssertFalse(ghost.newStickers.contains("first-blood"))
    }

    func testCareStickersFollowTheCareRule() {
        var a = ProgressionArchive()
        var earned = Set<String>()
        for i in 0..<4 {
            let date = CareCalendar.addingDays(7 * i, to: PG.d(2026, 11, 1), calendar: PG.cal)
            let r = a.applyCare(CareEvent(date: date, kind: .clean, dueDate: date), context: ctx)
            earned.formUnion(r.newStickers)
            if i == 0 { XCTAssertTrue(r.newStickers.contains("fresh-glass")) }
        }
        XCTAssertTrue(earned.contains("on-schedule"))
        // A late clean breaks the run.
        let late = a.applyCare(CareEvent(date: PG.d(2026, 12, 20), kind: .clean, dueDate: PG.d(2026, 12, 1)), context: ctx)
        XCTAssertEqual(late.xpGained, 0)
        XCTAssertEqual(a.stats.onTimeCleanRun, 0)
        // Spare Parts: two different parts.
        a.applyCare(CareEvent(date: PG.d(2026, 12, 21), kind: .partSwap, partID: "a"), context: ctx)
        let second = a.applyCare(CareEvent(date: PG.d(2026, 12, 21), kind: .partSwap, partID: "b"), context: ctx)
        XCTAssertTrue(second.newStickers.contains("spare-parts"))
        // Q-tip counts for nothing.
        let before = a.stats
        a.applyCare(CareEvent(date: PG.d(2026, 12, 22), kind: .qtipRoutine, dueDate: PG.d(2026, 12, 22)), context: ctx)
        XCTAssertEqual(a.stats, before)
    }

    func testCollectionStickersAndThemes() {
        var a = ProgressionArchive()
        XCTAssertFalse(a.earnedStickerIDs.contains("first-cosmetic"))
        a.applyMatch(PG.match(PG.d(2026, 11, 18), scores: [80]), context: ctx)   // level 1 grants an accent
        XCTAssertTrue(a.earnedStickerIDs.contains("first-cosmetic"))
        for t in StickerBook.defaultThemeIDs.dropLast() { a.markThemeTried(t, context: ctx, now: PG.d(2026, 11, 18)) }
        XCTAssertFalse(a.earnedStickerIDs.contains("every-theme"))
        let r = a.markThemeTried(StickerBook.defaultThemeIDs.last!, context: ctx, now: PG.d(2026, 11, 18))
        XCTAssertTrue(r.newStickers.contains("every-theme"))
    }

    func testDailyCountStickers() {
        var a = ProgressionArchive()
        var all = Set<String>()
        for day in 1...7 {
            let when = PG.d(2026, 11, day)
            let r = a.applyMatch(PG.match(when, mode: .daily, scores: [70], dailyKey: DayKey.key(when, calendar: PG.cal)), context: ctx)
            all.formUnion(r.newStickers)
        }
        XCTAssertTrue(all.isSuperset(of: ["daily-first", "daily-7"]))
        XCTAssertFalse(all.contains("daily-30"))
    }

    // MARK: Archive

    func testArchiveRoundTripsAfterRealUse() throws {
        var a = ProgressionArchive()
        a.applyMatch(PG.match(PG.d(2026, 11, 18), mode: .daily, scores: [88, 90], dailyKey: PG.key(2026, 11, 18)), context: ctx)
        a.applyCare(CareEvent(date: PG.d(2026, 11, 18), kind: .partSwap, partID: "x"), context: ctx)
        a.equip("accent.fresh-leaf", context: ctx)
        let back = try ProgressionArchive.decode(from: try a.encoded())
        XCTAssertEqual(back, a)
        XCTAssertEqual(back.version, ProgressionArchive.currentVersion)
    }

    func testMigrationFriendlyDecoding() throws {
        let empty = try ProgressionArchive.decode(from: Data("{}".utf8))
        XCTAssertEqual(empty.xp, 0)
        XCTAssertEqual(empty.level, 0)
        XCTAssertEqual(empty.streak.freezes, 2)
        let partial = try ProgressionArchive.decode(from: Data(#"{"version":1,"xp":1200,"futureField":true}"#.utf8))
        XCTAssertEqual(partial.xp, 1200)
        XCTAssertEqual(partial.level, 5)     // recomputed, never trusted
        XCTAssertThrowsError(try ProgressionArchive.decode(from: Data(#"{"version":99}"#.utf8))) { error in
            XCTAssertEqual(error as? ProgressionArchiveError, .newerVersion(99))
        }
    }

    func testRepairEquippedDropsUnownedIDs() {
        var a = ProgressionArchive()
        a.equipped.accentColor = "accent.ember"
        a.equipped.dialSkin = "dial.solid"
        a.repairEquipped()
        XCTAssertNil(a.equipped.accentColor)
        XCTAssertEqual(a.equipped.dialSkin, "dial.solid")
    }

    func testMatchSummaryBuildsFromAFinishedFaceoffMatch() throws {
        let config = FaceoffMatchConfig(mode: .steadyHand, opponent: .bot(id: "martha-stewart"), seed: 7)
        var m = try FaceoffMatch(config: config)
        _ = try m.prepareRound()
        let player = RipBreakdown.make(fractions: ComponentFractions(timing: 1, smoothness: 1, consistency: 1,
                                                                     temperatureAdherence: 1, efficiency: 1), hardPulls: 0)
        _ = try m.submitPlayerRound(player)
        let s = try XCTUnwrap(MatchSummary(match: m, endedAt: PG.d(2026, 11, 18), playerRatingBefore: 1000))
        XCTAssertEqual(s.botID, "martha-stewart")
        XCTAssertEqual(s.rounds.count, 1)
        XCTAssertEqual(s.rounds[0].score, 100, accuracy: 1e-9)
        XCTAssertEqual(s.mode, .steadyHand)
        XCTAssertTrue(s.ratedEligible)
        var unfinished = try FaceoffMatch(config: config)
        _ = try unfinished.prepareRound()
        XCTAssertNil(MatchSummary(match: unfinished, endedAt: PG.d(2026, 11, 18), playerRatingBefore: 1000))
    }

    // MARK: Generated resource files

    static var repoRoot: URL {
        var u = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { u.deleteLastPathComponent() }
        return u
    }

    /// `TERPY_WRITE_RESOURCES=1 swift test --filter ProgressionCatalogTests/testWriteResources` regenerates the files.
    func testWriteResourcesWhenAsked() throws {
        guard ProcessInfo.processInfo.environment["TERPY_WRITE_RESOURCES"] == "1" else {
            throw XCTSkip("set TERPY_WRITE_RESOURCES=1 to regenerate App/Resources/{Stickers,Cosmetics}.json")
        }
        let dir = Self.repoRoot.appendingPathComponent("App/Resources")
        try StickerBook.jsonData().write(to: dir.appendingPathComponent("Stickers.json"))
        try catalog.jsonData().write(to: dir.appendingPathComponent("Cosmetics.json"))
    }

    func testResourceFilesMatchTheEmbeddedDefaults() throws {
        let dir = Self.repoRoot.appendingPathComponent("App/Resources")
        let stickers = dir.appendingPathComponent("Stickers.json")
        let cosmetics = dir.appendingPathComponent("Cosmetics.json")
        guard FileManager.default.fileExists(atPath: stickers.path), FileManager.default.fileExists(atPath: cosmetics.path) else {
            throw XCTSkip("App/Resources not present in this checkout")
        }
        let s = try JSONDecoder().decode(StickerCatalog.self, from: Data(contentsOf: stickers))
        XCTAssertEqual(s, StickerBook.catalog, "Stickers.json is stale; regenerate it")
        let c = try JSONDecoder().decode(CosmeticCatalog.self, from: Data(contentsOf: cosmetics))
        XCTAssertEqual(c, catalog, "Cosmetics.json is stale; regenerate it")
    }
}
