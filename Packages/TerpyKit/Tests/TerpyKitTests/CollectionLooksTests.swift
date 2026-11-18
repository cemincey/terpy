import XCTest
@testable import TerpyKit

/// §5.4: every lighting-look cosmetic resolves to a real look; accents derive readable text.
final class CollectionLooksTests: XCTestCase {
    let catalog = CosmeticCatalog.builtIn
    let roster = PersonaRoster.builtIn

    func testEveryLightingLookCosmeticResolves() {
        let items = catalog.items(ofKind: .lightingLook)
        XCTAssertFalse(items.isEmpty)
        for item in items {
            guard let look = CosmeticLooks.look(for: item, roster: roster) else {
                XCTFail("\(item.id) did not resolve")
                continue
            }
            XCTAssertEqual(look.id, item.value)
            XCTAssertFalse(look.colors.isEmpty, item.id)
            XCTAssertLessThanOrEqual(look.colors.count, 6)
            for c in look.colors {
                XCTAssertGreaterThanOrEqual(Swift.max(c.r, Swift.max(c.g, c.b)), 70, item.id)
            }
        }
    }

    func testPersonaLooksUseTheBotsPalette() throws {
        let item = try XCTUnwrap(catalog.item("persona.curren-y"))
        let look = try XCTUnwrap(CosmeticLooks.look(for: item, roster: roster))
        XCTAssertEqual(look.name, item.name)
        XCTAssertEqual(look.colors.count, 2)
        XCTAssertEqual(look.colors.last, LightColor(hex: "#E8C547"))
    }

    func testDarkPaletteColoursAreDroppedAndDimOnesBrightened() throws {
        // Mike Tyson: #B22222 + #1C1C1C. The near-black one is dropped.
        let item = try XCTUnwrap(catalog.item("persona.mike-tyson"))
        let look = try XCTUnwrap(CosmeticLooks.look(for: item, roster: roster))
        XCTAssertEqual(look.colors.count, 1)
        XCTAssertEqual(look.colors[0], LightColor(hex: "#B22222"))
        XCTAssertNil(CosmeticLooks.lit(LightColor(hex: "#1C1C1C")!))
        let dim = try XCTUnwrap(CosmeticLooks.lit(LightColor(hex: "#3B2E5A")!))
        XCTAssertGreaterThanOrEqual(Swift.max(dim.r, Swift.max(dim.g, dim.b)), 149)
    }

    func testUnknownIDsAndKindsFallBack() throws {
        XCTAssertNil(CosmeticLooks.look(id: "persona.nobody", name: "x", roster: roster))
        XCTAssertNil(CosmeticLooks.look(id: "look.nope", name: "x", roster: roster))
        let accent = try XCTUnwrap(catalog.item("accent.fresh-leaf"))
        XCTAssertNil(CosmeticLooks.look(for: accent, roster: roster))
    }

    func testAccentDerivationMeetsContrastOnDarkAndLightSurfaces() {
        for item in catalog.items(ofKind: .accentColor) {
            for surface in ["#10141A", "#FFFFFF"] {
                guard let d = ColorContrast.derive(accentHex: item.value, surfaceHex: surface) else {
                    XCTFail("\(item.id)")
                    continue
                }
                XCTAssertGreaterThanOrEqual(d.textRatio, 4.5, "\(item.id) on \(surface)")
                XCTAssertGreaterThanOrEqual(d.onAccentRatio, 4.5, "\(item.id) on-accent")
            }
        }
    }
}
