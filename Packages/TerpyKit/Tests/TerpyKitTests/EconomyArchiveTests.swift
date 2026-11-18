import XCTest
@testable import TerpyKit

final class EconomyArchiveTests: XCTestCase {
    /// `App/Resources/Economy.json`, found from this file's location in the repo.
    static var shippedConfigURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // TerpyKitTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // TerpyKit
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("App/Resources/Economy.json")
    }

    func testArchiveRoundTripsEverything() throws {
        var (h, _) = makeHouse(seed: 1234)
        let items: [CapsuleCatalogItem] = [CapsuleCatalogItem(id: "a", rarity: .common),
                                           CapsuleCatalogItem(id: "b", rarity: .rare),
                                           CapsuleCatalogItem(id: "c", rarity: .epic),
                                           CapsuleCatalogItem(id: "d", rarity: .legendary)]
        h.dailyCompleted(streak: 4)
        h.credit(EconomyEarn.levelUp(to: 5))
        try h.pullCapsule(catalog: items, payment: .dailyFree)
        try h.pullCapsule(catalog: items, payment: .terps)
        try h.spinWheel(catalog: items)
        try h.spinSlots(bet: 5)
        try h.buyScratchCard()
        try h.buyScratchCard(free: true)
        try h.placeWager(matchID: "open", stake: 10, quote: WagerQuote(pElo: 0.4, p: 0.45, oddsHundredths: 211),
                         prop: PropBetRequest(kind: .over, stake: 10, recentCountedScores: [70, 71]))
        h.appOpened()

        let data = try h.archive.encodedJSON()
        let back = try EconomyArchive.decode(data)
        XCTAssertEqual(back, h.archive)
        XCTAssertEqual(back.ledger.balance, h.balance)
        XCTAssertEqual(back.rng, h.archive.rng)
        XCTAssertEqual(back.capsulePity, h.archive.capsulePity)
        XCTAssertEqual(back.ownedCosmeticIDs, h.archive.ownedCosmeticIDs)
        XCTAssertEqual(back.openWagers.count, 1)
        XCTAssertEqual(try back.encodedJSON(), data, "stable bytes")
        XCTAssertTrue(back.ledger.isConsistent)
    }

    func testArchiveDecodesWithMissingKeys() throws {
        let minimal = #"{"rng":{"seed":9,"draws":3}}"#
        let a = try EconomyArchive.decode(Data(minimal.utf8))
        XCTAssertEqual(a.rng, EconomyRNGState(seed: 9, draws: 3))
        XCTAssertEqual(a.ledger.balance, 0)
        XCTAssertEqual(a.schemaVersion, EconomyArchive.currentSchemaVersion)
        XCTAssertTrue(a.openWagers.isEmpty)
    }

    func testConfigJSONRoundTripsAndDefaultIsValid() throws {
        XCTAssertEqual(EconomyConfig.default.validationErrors(), [])
        let data = try EconomyConfig.default.encodedJSON()
        XCTAssertEqual(try EconomyConfig.decode(data), .default)
        XCTAssertEqual(EconomyConfig.load(nil), .default)
        XCTAssertEqual(EconomyConfig.load(Data("not json".utf8)), .default)
        var broken = EconomyConfig.default
        broken.slots.reels = []
        XCTAssertEqual(EconomyConfig.load(try broken.encodedJSON()), .default, "an invalid file falls back to the default")
    }

    func testShippedEconomyJSONMatchesTheDefaults() throws {
        let url = Self.shippedConfigURL
        if ProcessInfo.processInfo.environment["TERPY_WRITE_ECONOMY_JSON"] == "1" {
            var data = try EconomyConfig.default.encodedJSON()
            data.append(contentsOf: Array("\n".utf8))
            try data.write(to: url)
        }
        guard let data = try? Data(contentsOf: url) else {
            throw XCTSkip("App/Resources/Economy.json not reachable from \(url.path)")
        }
        XCTAssertEqual(try EconomyConfig.decode(data), .default,
                       "regenerate with TERPY_WRITE_ECONOMY_JSON=1 swift test --filter EconomyArchiveTests")
    }
}
