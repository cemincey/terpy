import Testing
import Foundation
@testable import TerpyKit

@Suite("Dither, stepped motion, segmented fill (v2 R3)")
struct DitherTests {
    @Test func bayer4IsAPermutationOf0to15() {
        #expect(Bayer.m4.flatMap { $0 }.sorted() == Array(0..<16))
    }

    @Test func bayer8IsAPermutationOf0to63() {
        #expect(Bayer.m8.count == 8 && Bayer.m8.allSatisfy { $0.count == 8 })
        #expect(Bayer.m8.flatMap { $0 }.sorted() == Array(0..<64))
        // The doubling rule keeps the 4 × 4 pattern in the top-left quadrant (scaled by 4).
        for y in 0..<4 { for x in 0..<4 { #expect(Bayer.m8[y][x] == 4 * Bayer.m4[y][x]) } }
    }

    @Test func densityIsMonotoneAndHitsTheEnds() {
        for size in [Bayer.Size.four, .eight] {
            #expect(Bayer.inkCount(density: 0, size: size) == 0)
            #expect(Bayer.inkCount(density: 1, size: size) == size.rawValue * size.rawValue)
            var last = 0
            for step in stride(from: 0.0, through: 1.0, by: 0.05) {
                let c = Bayer.inkCount(density: step, size: size)
                #expect(c >= last)
                last = c
            }
        }
    }

    @Test func houseLoaderLevelsGiveTheNominalInkShare() {
        // 25 / 50 / 75 % on the 8 × 8 matrix are exactly 16 / 32 / 48 cells.
        #expect(Bayer.inkCount(density: 0.25) == 16)
        #expect(Bayer.inkCount(density: 0.50) == 32)
        #expect(Bayer.inkCount(density: 0.75) == 48)
    }

    @Test func coordinatesWrapIncludingNegatives() {
        #expect(Bayer.threshold(x: -1, y: -1) == Bayer.threshold(x: 7, y: 7))
        #expect(Bayer.threshold(x: 9, y: 3) == Bayer.threshold(x: 1, y: 3))
        #expect(!Bayer.isInk(x: 0, y: 0, density: .nan))
    }

    @Test func steppedProgressMovesInWholeFrames() {
        let m = SteppedMotion.ritual
        #expect(m.progress(at: -1) == 0)
        #expect(m.progress(at: 0) == 0)
        #expect(m.progress(at: 0.079) == 0)          // inside frame 0 (80 ms per frame)
        #expect(abs(m.progress(at: 0.081) - 1.0 / 12) < 1e-9)
        #expect(m.progress(at: 0.96) == 1)
        #expect(m.progress(at: 99) == 1)
        let seen = Set(stride(from: 0.0, to: 0.96, by: 0.005).map { m.progress(at: $0) })
        #expect(seen.count == 12)                     // exactly 12 distinct frames
    }

    @Test func instantMotionIsAlreadyDoneAndReducedIsInstant() {
        #expect(SteppedMotion.instant.progress(at: 0) == 1)
        #expect(SteppedMotion.slow.reduced.progress(at: 0) == 1)
        #expect(SteppedMotion.fast.frames == 3 && SteppedMotion.medium.frames == 4)
    }

    @Test func quantizeSnapsDownAndClamps() {
        let m = SteppedMotion.fast
        #expect(m.quantize(0.5) == 1.0 / 3)
        #expect(m.quantize(-3) == 0 && m.quantize(7) == 1 && m.quantize(.nan) == 0)
    }

    @Test func breathStepsThroughTheSixLevelsAndHoldsUnderReduceMotion() {
        let seen = stride(from: 0.0, to: 1.6, by: 0.01).map { DitherBreath.level(at: $0) }
        var order: [Double] = []
        for l in seen where order.last != l { order.append(l) }
        #expect(order == DitherBreath.levels)
        #expect(DitherBreath.level(at: 1.6 + 0.01) == DitherBreath.levels[0])   // loops
        #expect(DitherBreath.level(at: 0.9, reduceMotion: true) == 0.25)
        #expect(DitherBreath.level(at: -0.1) == DitherBreath.levels.last)        // negative time wraps
    }

    @Test func segmentedNeverShowsDoneEarlyOrEmptyLate() {
        #expect(SegmentedFill.filledCells(fraction: 0, cells: 8) == 0)
        #expect(SegmentedFill.filledCells(fraction: 0.001, cells: 8) == 1)
        #expect(SegmentedFill.filledCells(fraction: 0.5, cells: 8) == 4)
        #expect(SegmentedFill.filledCells(fraction: 0.999, cells: 8) == 7)
        #expect(SegmentedFill.filledCells(fraction: 1, cells: 8) == 8)
        #expect(SegmentedFill.filledCells(fraction: 3, cells: 8) == 8)
        #expect(SegmentedFill.filledCells(fraction: .nan, cells: 8) == 0)
        #expect(SegmentedFill.filledCells(fraction: 0.5, cells: 0) == 0 || SegmentedFill.filledCells(fraction: 0.5, cells: 0) == 1)
        #expect(SegmentedFill.text(fraction: 0.5, cells: 8) == "[■■■■□□□□]")
    }

    @Test func cellCountHasAFloor() {
        #expect(SegmentedFill.cellCount(width: 10) == 4)
        #expect(SegmentedFill.cellCount(width: 300, cellWidth: 10, gap: 2) == 25)
        #expect(SegmentedFill.cellCount(width: .nan) == 4)
    }

    @Test func dissolveIsMonotoneAndCompleteAtTheEnds() {
        func revealed(_ p: Double) -> Int {
            var n = 0
            for y in 0..<8 { for x in 0..<8 where DitherDissolve.isRevealed(x: x, y: y, progress: p) { n += 1 } }
            return n
        }
        #expect(revealed(0) == 0 && revealed(1) == 64 && revealed(-1) == 0 && revealed(2) == 64)
        var last = 0
        for p in stride(from: 0.0, through: 1.0, by: 0.0625) { let n = revealed(p); #expect(n >= last); last = n }
        // Once a cell is revealed it stays revealed at every later progress.
        for y in 0..<8 { for x in 0..<8 {
            var on = false
            for p in stride(from: 0.0, through: 1.0, by: 0.05) {
                let r = DitherDissolve.isRevealed(x: x, y: y, progress: p)
                if on { #expect(r) }
                on = on || r
            }
        } }
    }
}

@Suite("Contrast and OPUS palettes (v2 R3)")
struct OpusPaletteTests {
    @Test func ratioKnownValues() {
        #expect(abs(Contrast.ratio(0x000000, 0xFFFFFF) - 21) < 0.001)
        #expect(abs(Contrast.ratio(0x777777, 0x777777) - 1) < 1e-9)
    }

    @Test func blendEndsAndMiddle() {
        #expect(Contrast.blend(ink: 0xFFFFFF, over: 0x000000, alpha: 0) == 0x000000)
        #expect(Contrast.blend(ink: 0xFFFFFF, over: 0x000000, alpha: 1) == 0xFFFFFF)
        #expect(Contrast.blend(ink: 0xFFFFFF, over: 0x000000, alpha: 0.5) == 0x808080)
        #expect(Contrast.blend(ink: 0xFFFFFF, over: 0x000000, alpha: .nan) == 0x000000)
    }

    @Test func nineDuotonesAndTheyAreUnique() {
        #expect(OpusPalette.all.count == 9)
        #expect(Set(OpusPalette.all.map(\.name)).count == 9)
        #expect(OpusPalette.all.filter(\.isLight).map(\.name) == ["Albedo"])
        #expect(OpusPalette.named("citrinitas") == OpusPalette.citrinitas)
        #expect(OpusPalette.named("nope") == nil)
    }

    /// The sheet's own table (DESIGN.md §3.3) lists ink:base and ink-72:base. The repo's copy of the
    /// values must reproduce it to one decimal place (the sheet rounds), so a typo in a hex is caught.
    @Test func paletteRatiosMatchTheSheet() {
        let sheet: [String: (Double, Double)] = [
            "Nigredo": (11.1, 6.1), "Albedo": (13.4, 5.9), "Citrinitas": (10.2, 5.7), "Rubedo": (7.8, 4.5),
            "Azoth": (9.1, 5.1), "Mercurius": (10.7, 6.0), "Viriditas": (11.8, 6.4), "Vitriol": (9.4, 5.4),
            "Saturnus": (8.8, 5.1),
        ]
        for p in OpusPalette.all {
            let want = sheet[p.name]!
            #expect(abs(p.inkOnBase - want.0) < 0.15, "\(p.name) ink:base \(p.inkOnBase) vs \(want.0)")
            #expect(abs(p.ink72OnBase - want.1) < 0.15, "\(p.name) ink-72:base \(p.ink72OnBase) vs \(want.1)")
        }
    }

    /// The Terpy floors (docs/spec/03-v2.md §4.3) before the CRT overlay: ink ≥ 7, ink-72 ≥ 4.5, alarm ≥ 4.5.
    @Test func floorsBeforeTheOverlay() {
        for p in OpusPalette.all {
            #expect(p.inkOnBase >= 7, "\(p.name) ink \(p.inkOnBase)")
            #expect(p.alarmOnBase >= 4.5 || p.alarmIsInvertedBand, "\(p.name) alarm \(p.alarmOnBase)")
        }
    }

    @Test func tintStepsAreOrderedAndEndPointsAreExact() {
        for p in OpusPalette.all {
            #expect(p.tint(100) == p.ink)
            #expect(p.tint(0) == p.base)
            let l = OpusPalette.tintSteps.map { Contrast.ratio(p.tint($0), p.base) }
            #expect(l == l.sorted(by: >))     // 100 → 6 gets closer to the base every step
        }
    }
}

@Suite("Settings snapshot carries the theme variant (v2 R3)")
struct ThemeVariantSnapshotTests {
    @Test func variantAndCRTRoundTrip() throws {
        var s = TerpySettingsSnapshot()
        s.themeID = "alchemy"; s.themeVariant = "Citrinitas"; s.crtOverride = false
        let back = try JSONDecoder().decode(TerpySettingsSnapshot.self, from: try JSONEncoder().encode(s))
        #expect(back.themeVariant == "Citrinitas" && back.crtOverride == false && back == s)
    }

    @Test func olderBackupsRestoreWithNoVariant() throws {
        let old = #"{"themeID":"sage"}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(TerpySettingsSnapshot.self, from: old)
        #expect(s.themeID == "sage" && s.themeVariant == nil && s.crtOverride == nil)
    }

    @Test func defaultsDoNotAddKeysToTheEncodedForm() throws {
        let json = String(decoding: try JSONEncoder().encode(TerpySettingsSnapshot()), as: UTF8.self)
        #expect(!json.contains("themeVariant") && !json.contains("crtOverride"))
    }
}
