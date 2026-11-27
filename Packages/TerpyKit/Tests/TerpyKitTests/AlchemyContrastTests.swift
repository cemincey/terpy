import Testing
@testable import TerpyKit

@Suite("Alchemy contrast with CRT enabled")
struct AlchemyContrastTests {
    @Test func allNinePalettesKeepTheirFloorsWithTexture() {
        for p in OpusPalette.all {
            #expect(OpusContrastPolicy.worstRatio(p.ink, p.base) >= 7, "\(p.name) primary")
            #expect(OpusContrastPolicy.worstRatio(OpusContrastPolicy.secondary(p), p.base) >= 4.5, "\(p.name) secondary")
            #expect(OpusContrastPolicy.worstRatio(p.alarm, p.base) >= 4.5, "\(p.name) alarm")
            #expect(OpusContrastPolicy.worstRatio(p.base, p.alarm) >= 4.5, "\(p.name) Stop label")
        }
    }

    @Test func accessibilityPromotionDoesNotInventATint() {
        for p in OpusPalette.all {
            #expect([p.ink, p.tint(72)].contains(OpusContrastPolicy.secondary(p)))
        }
        #expect(OpusContrastPolicy.secondary(.rubedo) == OpusPalette.rubedo.ink)
    }
}


@Suite("Alchemy accessories are free starters")
struct AlchemyAccessoryTests {
    @Test func noConsumptionOrWagerNeeded() {
        let catalog = CosmeticCatalog.builtIn
        let archive = ProgressionArchive(catalog: catalog)
        for id in ["dial.instrument", "effect.dither-dissolve", "icon.alchemy"] {
            #expect(catalog.item(id)?.obtainedBy == .level(0))
            #expect(catalog.item(id)?.capsuleEligible == false)
            #expect(archive.isOwned(id))
        }
    }
}
