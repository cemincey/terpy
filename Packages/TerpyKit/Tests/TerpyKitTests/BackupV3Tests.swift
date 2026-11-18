import XCTest
@testable import TerpyKit

/// Backup schema 3: optional `progression` and `economy` sections, the 2 -> 3 migration, and what a
/// restore does with them.
final class BackupV3Tests: XCTestCase {
    private let created = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func house(seed: UInt64 = 77) -> House {
        let time = EconomyTime(clock: ManualClock(), epoch: created, calendar: PG.cal)
        return House(seed: seed, time: time)
    }

    private let items: [CapsuleCatalogItem] = [
        CapsuleCatalogItem(id: "a", rarity: .common), CapsuleCatalogItem(id: "b", rarity: .rare),
        CapsuleCatalogItem(id: "c", rarity: .epic), CapsuleCatalogItem(id: "d", rarity: .legendary)]

    /// A wallet that has done a bit of everything.
    private func busyHouse() throws -> House {
        var h = house()
        h.credit(EarnLine(kind: .adjustment, terps: 1000, reference: "test:topup"))
        h.credit(EconomyEarn.levelUp(to: 5))
        h.dailyCompleted(streak: 3, dayKey: "2026-11-18")
        for _ in 0..<3 { try h.pullCapsule(catalog: items, payment: .terps) }
        try h.spinSlots(bet: 5)
        try h.buyScratchCard()
        try h.placeWager(matchID: "open-1", stake: 10, quote: WagerQuote(pElo: 0.4, p: 0.45, oddsHundredths: 211))
        return h
    }

    private func progression() -> ProgressionArchive {
        var a = PG.fresh()
        let ctx = PG.context()
        var m = PG.match(PG.d(2026, 11, 18), scores: [88])
        m.id = "backup-fixture-match"   // fixed so two builds of this fixture compare equal
        a.applyMatch(m, context: ctx)
        a.grantCosmetics(["dial.dashed"], context: ctx)
        return a
    }

    private func backup(progression: ProgressionArchive?, economy: EconomyArchive?) -> TerpyBackup {
        TerpyBackup(createdAt: created, progression: progression, economy: economy)
    }

    func testCurrentSchemaIsThree() {
        XCTAssertEqual(TerpyBackup.currentSchemaVersion, 3)
        XCTAssertEqual(BackupCodec.standard.currentVersion, 3)
    }

    func testRoundTripKeepsBothSections() throws {
        let h = try busyHouse()
        let p = progression()
        let doc = backup(progression: p, economy: h.archive)
        let data = try BackupCodec.standard.encode(doc)
        let back = try BackupCodec.standard.decode(data)
        XCTAssertEqual(back.schemaVersion, 3)
        XCTAssertEqual(back.progression, p)
        XCTAssertEqual(back.economy, h.archive)
        XCTAssertEqual(back, doc)
        XCTAssertEqual(try BackupCodec.standard.encode(back), data, "stable bytes")
        XCTAssertEqual(back.summary["ledgerEntries"], h.archive.ledger.entries.count)
    }

    func testLedgerRngPityAndOwnedCosmeticsSurvive() throws {
        let h = try busyHouse()
        let doc = backup(progression: progression(), economy: h.archive)
        let back = try BackupCodec.standard.decode(try BackupCodec.standard.encode(doc))
        let e = try XCTUnwrap(back.economy)
        XCTAssertEqual(e.ledger.entries, h.archive.ledger.entries)
        XCTAssertEqual(e.ledger.balance, h.balance)
        XCTAssertTrue(e.ledger.isConsistent)
        XCTAssertEqual(e.rng, h.archive.rng)
        XCTAssertEqual(e.capsulePity, h.archive.capsulePity)
        XCTAssertEqual(e.ownedCosmeticIDs, h.archive.ownedCosmeticIDs)
        XCTAssertEqual(e.openWagers, h.archive.openWagers)
        XCTAssertEqual(e.stats, h.archive.stats)
        let p = try XCTUnwrap(back.progression)
        XCTAssertTrue(p.isOwned("dial.dashed"))
        XCTAssertEqual(p.xp, progression().xp)

        // The restored wallet continues the same draw sequence: a killed or restored app never rerolls.
        var original = h
        var restored = House(archive: e, seed: 0, time: original.time)
        let a = try original.pullCapsule(catalog: items, owned: [], payment: .terps)
        let b = try restored.pullCapsule(catalog: items, owned: [], payment: .terps)
        XCTAssertEqual(a, b)
        XCTAssertEqual(original.archive, restored.archive)
    }

    func testVersion2FileMigratesWithNoSections() throws {
        // Write a v3 file, then strip it back to what a v2 app wrote.
        let doc = backup(progression: progression(), economy: try busyHouse().archive)
        let data = try BackupCodec.standard.encode(doc)
        var tree = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        tree.removeValue(forKey: "progression")
        tree.removeValue(forKey: "economy")
        tree["schemaVersion"] = 2
        let v2 = try JSONSerialization.data(withJSONObject: tree)

        XCTAssertEqual(try BackupCodec.standard.version(of: v2), 2)
        XCTAssertEqual(try BackupCodec.standard.migrationPath(from: 2).map(\.fromVersion), [2])
        let back = try BackupCodec.standard.decode(v2)
        XCTAssertEqual(back.schemaVersion, 3)
        XCTAssertNil(back.progression)
        XCTAssertNil(back.economy)
    }

    func testVersion1FileRunsBothMigrations() throws {
        let json = #"{"kind":"terpy.backup","schemaVersion":1,"createdAt":0}"#
        XCTAssertEqual(try BackupCodec.standard.migrationPath(from: 1).map(\.fromVersion), [1, 2])
        let back = try BackupCodec.standard.decode(Data(json.utf8))
        XCTAssertEqual(back.schemaVersion, 3)
        XCTAssertNil(back.economy)
    }

    func testNewerVersionIsRefused() {
        let json = #"{"kind":"terpy.backup","schemaVersion":4,"createdAt":0}"#
        XCTAssertThrowsError(try BackupCodec.standard.decode(Data(json.utf8))) {
            XCTAssertEqual($0 as? BackupError, .newerVersion(found: 4, supported: 3))
        }
    }

    // MARK: Restore

    func testSnapshotAndReplaceRestoreRoundTripThroughAStore() async throws {
        let h = try busyHouse()
        let p = progression()
        let source = InMemoryTerpyStore()
        try await source.saveProgression(p)
        try await source.saveEconomy(h.archive)
        let snap = try await BackupService.snapshot(of: source, at: created)
        XCTAssertEqual(snap.progression, p)
        XCTAssertEqual(snap.economy, h.archive)

        let target = InMemoryTerpyStore()
        try await BackupService.restore(snap, into: target, mode: .replace, now: created)
        let gotP = try await target.loadProgression()
        let gotE = try await target.loadEconomy()
        XCTAssertEqual(gotP, p)
        XCTAssertEqual(gotE, h.archive)
    }

    func testReplaceWithAV2BackupLeavesTheWalletAlone() async throws {
        let h = try busyHouse()
        let store = InMemoryTerpyStore()
        try await store.saveProgression(progression())
        try await store.saveEconomy(h.archive)
        let v2Like = backup(progression: nil, economy: nil)
        try await BackupService.restore(v2Like, into: store, mode: .replace, now: created)
        let p = try await store.loadProgression()
        let e = try await store.loadEconomy()
        XCTAssertEqual(p, progression())
        XCTAssertEqual(e, h.archive)
    }

    func testMergeKeepsTheFurtherAlongArchiveWholeNeverAMix() throws {
        let big = try busyHouse().archive
        let small = house(seed: 5).archive
        let rich = progression()
        let poor = PG.fresh()

        let current = backup(progression: poor, economy: small)
        let incoming = backup(progression: rich, economy: big)
        let merged = RestorePlanner.apply(current: current, incoming: incoming, mode: .merge)
        XCTAssertEqual(merged.progression, rich)
        XCTAssertEqual(merged.economy, big)

        let reverse = RestorePlanner.apply(current: incoming, incoming: current, mode: .merge)
        XCTAssertEqual(reverse.progression, rich)
        XCTAssertEqual(reverse.economy, big)
    }

    func testPreviewShowsXPAndTerps() throws {
        let big = try busyHouse().archive
        let current = backup(progression: PG.fresh(), economy: house(seed: 5).archive)
        let incoming = backup(progression: progression(), economy: big)
        let preview = RestorePlanner.preview(current: current, incoming: incoming, mode: .replace)
        XCTAssertTrue(preview.hasChanges)
        XCTAssertEqual(preview.xpFrom, 0)
        XCTAssertGreaterThan(preview.xpTo, 0)
        XCTAssertEqual(preview.terpsTo, big.ledger.balance)
        XCTAssertTrue(preview.lines.contains { $0.hasPrefix("XP:") })
        XCTAssertTrue(preview.lines.contains { $0.hasPrefix("Terps:") })
    }

    func testGrantCosmeticsOwnsOnceAndIgnoresUnknown() {
        var a = PG.fresh()
        let ctx = PG.context()
        let r = a.grantCosmetics(["dial.dashed", "no-such-item"], context: ctx)
        XCTAssertEqual(r.newCosmetics, ["dial.dashed"])
        XCTAssertTrue(a.isOwned("dial.dashed"))
        XCTAssertFalse(a.isOwned("no-such-item"))
        XCTAssertTrue(a.grantCosmetics(["dial.dashed"], context: ctx).newCosmetics.isEmpty)
    }
}
