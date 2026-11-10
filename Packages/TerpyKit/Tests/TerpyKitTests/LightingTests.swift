// LightingTests.swift — M6 lighting core. Golden byte vectors are hand-derived from MinceWare's
// encoders as documented in report 03 §A.5 (the report gives the tables and scales, not raw bytes).
import Foundation
import XCTest
@testable import TerpyKit

private func hex(_ d: Data) -> String { d.map { String(format: "%02x", $0) }.joined() }
private func c(_ h: String) -> LightColor { LightColor(hex: h)! }

final class CBORTests: XCTestCase {
    func testIntegerHeadsMatchMinceWare() {
        let v = CBORValue.array(([0, 23, 24, 255, 256, 65535, 65536, 4_294_967_295, -1, -24, -25, -256, -257, -4096] as [Int64]).map(CBORValue.int))
        XCTAssertEqual(hex(v.encoded()),
                       "8e" + "00" + "17" + "1818" + "18ff" + "190100" + "19ffff" + "1a00010000" + "1affffffff"
                       + "20" + "37" + "3818" + "38ff" + "390100" + "390fff")
    }

    func testMapKeepsInsertionOrder() throws {
        let v = CBORValue.intMap([(9, .int(1)), (2, .int(2)), (0, .bytes([1, 2]))])
        XCTAssertEqual(hex(v.encoded()), "a3" + "0901" + "0202" + "00420102")
        XCTAssertEqual(try CBORValue.decode(v.encoded()).intKeys, [9, 2, 0])
    }

    func testRoundTripAllKinds() throws {
        let v = CBORValue.intMap([
            (0, .array([.int(-4096), .int(1 << 40), .bytes([]), .text("Terpy")])),
            (1, .float(1.5)), (2, .float(0.1)), (3, .bool(true)), (4, .null),
            (5, .intMap([(0, .array([.array([.int(23040), .int(160)])]))])),
        ])
        XCTAssertEqual(try CBORValue.decode(v.encoded()), v)
        XCTAssertEqual(hex(CBORValue.float(1.5).encoded()), "fa3fc00000")
        XCTAssertEqual(hex(CBORValue.int(1 << 40).encoded()), "1b0000010000000000")
    }

    func testDecodeHalfFloat() throws {
        XCTAssertEqual(try CBORValue.decode(Data([0xF9, 0x3C, 0x00])), .float(1.0))
    }

    func testRejectsMalformed() {
        XCTAssertThrowsError(try CBORValue.decode(Data([0x19, 0x01]))) { XCTAssertEqual($0 as? CBORError, .truncated) }
        XCTAssertThrowsError(try CBORValue.decode(Data([0x43, 0x01]))) { XCTAssertEqual($0 as? CBORError, .truncated) }
        XCTAssertThrowsError(try CBORValue.decode(Data([0x9a, 0xff, 0xff, 0xff, 0xff])))   // huge array count
        XCTAssertThrowsError(try CBORValue.decode(Data([0x5f])))                            // indefinite
        XCTAssertThrowsError(try CBORValue.decode(Data([0xc0, 0x00])))                      // tag
        XCTAssertThrowsError(try CBORValue.decode(Data([0x00, 0x00]))) { XCTAssertEqual($0 as? CBORError, .trailingBytes(1)) }
        XCTAssertThrowsError(try CBORValue.decode(Data(repeating: 0x81, count: 100) + [0x00]))   // depth
    }
}

final class LegacyLightingTests: XCTestCase {
    func testEightByteLayout() {
        XCTAssertEqual(hex(LegacyLightingEncoder.encode(c("#ff3d00"), mode: .staticColor)), "ff3d000001000000")
        XCTAssertEqual(hex(LegacyLightingEncoder.encode(c("#0033ff"), mode: .circlingSlow)), "0033ff0015000000")
        XCTAssertEqual(LegacyLanternMode.allCases.map(\.rawValue), [1, 5, 6, 7, 0x15])
    }

    func testDecode() {
        let d = LegacyLightingEncoder.encode(c("#123456"), mode: .rising)
        XCTAssertEqual(LegacyLightingEncoder.decode(d)?.color, c("#123456"))
        XCTAssertEqual(LegacyLightingEncoder.decode(d)?.mode, .rising)
        XCTAssertNil(LegacyLightingEncoder.decode(Data([1, 2, 3])))
    }
}

final class ProxyLightingTests: XCTestCase {
    func testJSRounding() {
        XCTAssertEqual(LightingMath.jsRound(2.5), 3)
        XCTAssertEqual(LightingMath.jsRound(-2.5), -2)
        XCTAssertEqual(LightingMath.jsRound(-0.5), 0)
        XCTAssertEqual(LightingMath.jsRound(-4095.5), -4095)
    }

    /// `Fn([#ff3d00])`: {0:{0:0,1:{0:255,1:1024,2:1,3:0,4:1,5:[0×12],6:h'ff3d00',7:32}}}
    func testStaticOneColorGolden() throws {
        let expected = "a1" + "00" + "a2" + "0000" + "01" + "a8"
            + "0018ff" + "01190400" + "0201" + "0300" + "0401"
            + "058c" + String(repeating: "00", count: 12)
            + "0643ff3d00" + "071820"
        XCTAssertEqual(hex(try ProxyLightingEncoder.staticColors([c("#ff3d00")])), expected)
    }

    func testStaticTwoColorGolden() throws {
        let off = "00000000" + "1a00010000" + String(repeating: "191000", count: 5) + "1a00010000" + "00"
        let expected = "a100a2000001a8" + "0018ff01190400020103000401"
            + "058c" + off + "0646" + "ff3d00ff8a00" + "071820"
        XCTAssertEqual(hex(try ProxyLightingEncoder.staticColors(LightingLook.ember.colors)), expected)
    }

    func testStaticUsesOffsetRowPerColorCountAndCapsAtSix() throws {
        let seven = (0..<7).map { LightColor(r: UInt8($0), g: 0, b: 0) }
        for n in 1...7 {
            let doc = try CBORValue.decode(ProxyLightingEncoder.staticColors(Array(seven.prefix(n))))
            let p = doc[0]![1]!
            XCTAssertEqual(p[5]!.arrayValue!, ProxyLightingEncoder.staticOffsets[min(n, 6) - 1].map(CBORValue.int))
            XCTAssertEqual(p[6]!.bytesValue!.count, min(n, 6) * 3)
            XCTAssertNil(p[10])
        }
        XCTAssertThrowsError(try ProxyLightingEncoder.staticColors([])) { XCTAssertEqual($0 as? LightingError, .noColors) }
    }

    func testStaticInhaleExtensionAddsKey10() throws {
        let p = try CBORValue.decode(ProxyLightingEncoder.staticColors([.white], inhaleReactive: true))[0]![1]!
        XCTAssertEqual(p.intKeys, [0, 1, 2, 3, 4, 5, 6, 7, 10])
        XCTAssertEqual(p[10], .int(256))
    }

    func testGradientSmoothstepWraps() {
        let g = ProxyLightingEncoder.gradient([.black, .white], length: 10)
        XCTAssertEqual(g.map(\.r), [0, 27, 90, 165, 228, 255, 228, 165, 90, 27])
        XCTAssertEqual(g.map(\.g), g.map(\.r))
        // hold 0.3: the first 30 % of each segment stays on the start color
        let h = ProxyLightingEncoder.gradient([.black, .white], length: 10, hold: 0.3)
        XCTAssertEqual(h[1].r, 0)
    }

    /// disco, tempo 0, black→white, no inhale: speed 64, di0 16, di1 128, plDenom 1, offsets Rn×2.
    func testDiscoTempoZeroGolden() throws {
        let offsets = ["1992aa", "198556", "197800", "196aaa", "195d56", "195000",
                       "1942aa", "193556", "192800", "191aaa", "190d56", "00"].joined()
        let grays: [UInt8] = [0, 27, 90, 165, 228, 255, 228, 165, 90, 27]
        let colors = grays.map { String(format: "%02x%02x%02x", $0, $0, $0) }.joined()
        let expected = "a100a2000001ab" + "0018ff" + "01190400" + "08190100" + "09190800"
            + "0201" + "0300" + "0401" + "058c" + offsets + "06581e" + colors + "070a" + "0a00"
        XCTAssertEqual(hex(try ProxyLightingEncoder.mood(.disco, colors: [.black, .white], tempo: 0)), expected)
    }

    func testFadeAndSpinAtFullTempo() throws {
        let fade = try CBORValue.decode(ProxyLightingEncoder.mood(.fade, colors: LightingLook.sunset.colors, tempo: 1,
                                                                  inhaleReactive: true))[0]![1]!
        XCTAssertEqual(fade.intKeys, [0, 1, 8, 9, 2, 3, 4, 5, 6, 7, 10])
        XCTAssertEqual(fade[1], .int(2560))   // round(480/3)=160 ×16
        XCTAssertEqual(fade[9], .int(4080))   // min(320,255) ×16
        XCTAssertEqual(fade[8], .int(510))    // 255/8 ×16
        XCTAssertEqual(fade[4], .int(0))
        XCTAssertEqual(fade[7], .int(15))
        XCTAssertEqual(fade[6]!.bytesValue!.count, 45)
        XCTAssertEqual(fade[10], .int(256))

        let spin = try CBORValue.decode(ProxyLightingEncoder.mood(.spin, colors: [c("#e8ecff")], tempo: 1))[0]![1]!
        XCTAssertEqual(spin[1], .int(4080))
        XCTAssertEqual(spin[2], .int(7))
        XCTAssertEqual(spin[3], .int(1))
        XCTAssertEqual(spin[4], .int(1))
        XCTAssertEqual(spin[5]!.arrayValue!, Array(repeating: .int(0), count: 12))
    }

    func testSlideAndSplitOffsetsVerbatim() throws {
        let slide = try CBORValue.decode(ProxyLightingEncoder.mood(.slide, colors: LightingLook.aurora.colors, tempo: 0.5))[0]![1]!
        XCTAssertEqual(slide[5]!.arrayValue!, ([5973, 10240, 14507, 18087, 20480, 18087, 14507, 10240, 5973, 2393, 0, 2393] as [Int64]).map(CBORValue.int))
        XCTAssertEqual(slide[1], .int(40 * 16))   // o = 0.25·480 = 120 → round(40)
        XCTAssertEqual(slide[4], .int(0))

        let kf: (Int64) -> CBORValue = { .array([.int(23040), .int(160), .int($0), .int(160)]) }
        let expected4: [CBORValue] = [.int(7680), .int(0), .int(7680), .int(15360), kf(69120), .int(61440),
                                      .int(53760), .int(46080), .int(53760), .int(61440), kf(69120), .int(15360)]
        let four = (0..<4).map { LightColor(r: UInt8($0 * 60), g: 10, b: 200) }
        let split = try CBORValue.decode(ProxyLightingEncoder.mood(.split, colors: four, tempo: 0.5))[0]![1]!
        XCTAssertEqual(split[5]!.arrayValue!, expected4)
        XCTAssertEqual(ProxyLightingEncoder.splitOffsets(colorCount: 2)[6], .int(33280))
        XCTAssertEqual(ProxyLightingEncoder.splitOffsets(colorCount: 6)[4], kf(89600))
    }

    func testMoodMinimumColorsAndNaN() {
        XCTAssertThrowsError(try ProxyLightingEncoder.mood(.disco, colors: [.white], tempo: 0.5)) {
            XCTAssertEqual($0 as? LightingError, .notEnoughColors(mood: .disco, needed: 2, got: 1))
        }
        XCTAssertNoThrow(try ProxyLightingEncoder.mood(.spin, colors: [.white], tempo: 0.5))
        XCTAssertThrowsError(try ProxyLightingEncoder.mood(.fade, colors: [.white, .black], tempo: .nan))
        XCTAssertThrowsError(try ProxyLightingEncoder.mood(.lava, colors: [.white, .black], tempo: 0.5, density: .nan))
    }

    func testTempoIsClamped() throws {
        XCTAssertEqual(try ProxyLightingEncoder.mood(.fade, colors: [.white, .black], tempo: 7),
                       try ProxyLightingEncoder.mood(.fade, colors: [.white, .black], tempo: 1))
    }

    func testDecoderReadsColors() throws {
        XCTAssertEqual(ProxyLightingDecoder.colors(from: try ProxyLightingEncoder.staticColors(LightingLook.deepSea.colors)),
                       LightingLook.deepSea.colors)
        XCTAssertEqual(ProxyLightingDecoder.colors(from: Data([0xff])), [])
    }
}

final class ParticleMoodTests: XCTestCase {
    func testLavaDefaultDensity() throws {
        let data = try ProxyLightingEncoder.mood(.lava, colors: LightingLook.ember.colors, tempo: 0.5)
        XCTAssertEqual(ProxyLightingDecoder.kind(of: data), 2)
        let l = try CBORValue.decode(data)[0]![1]!
        XCTAssertEqual(l.intKeys, [0, 1, 2, 3, 4, 5, 6, 7])
        XCTAssertEqual(l[3], .bytes([0xff, 0x3d, 0x00, 0xff, 0x8a, 0x00]))
        XCTAssertEqual(l[4], .int(0)); XCTAssertEqual(l[5], .int(-4096)); XCTAssertEqual(l[6], .int(4096)); XCTAssertEqual(l[7], .int(1))
        let a = l[0]!
        XCTAssertEqual(a.intKeys, Array(0...15))
        XCTAssertEqual(a[12], .int(2)); XCTAssertEqual(a[13], .int(4))                // density 2 → e 0.2
        XCTAssertEqual(a[11], .int(73))                                               // u = 0.286 ×256
        XCTAssertEqual(l[2]![11], .int(24))                                           // u/3
        XCTAssertEqual(a[7], .int(171))                                               // 2/3 ×256
        XCTAssertEqual(a[15], .int(192))                                              // 0.75 ×256
        XCTAssertEqual(a[0], .array([.array([.int(-16384), .int(0)]), .array([.int(16384), .int(0)])]))
        XCTAssertEqual(a[1], .array([.array([.int(-4096), .int(1024)]), .array([.int(0), .int(-102)]),
                                     .array([.int(4096), .int(-768)])]))
        let spawn = a[5]!
        XCTAssertEqual(spawn.intKeys, [2, 3, 4, 5, 6, 7])
        XCTAssertEqual(spawn[2], .int(-4095)); XCTAssertEqual(spawn[3], .int(-4095))
        XCTAssertEqual(spawn[4], .int(3080)); XCTAssertEqual(spawn[5], .int(6062))
        let term = a[6]!.arrayValue!
        XCTAssertEqual(term.count, 2)
        XCTAssertEqual(term[0].intKeys, Array(0...8))
        XCTAssertEqual(term[0][1], .int(4096)); XCTAssertEqual(term[1][1], .int(-4096))
        XCTAssertEqual(term[0][4], .int(205))                                         // 0.8 ×256
        XCTAssertEqual(l[2]![6]!.arrayValue![1][5], .int(97))                         // 0.38 ×256
    }

    func testConfettiDefaultDensityTempoZero() throws {
        let l = try CBORValue.decode(ProxyLightingEncoder.mood(.confetti, colors: LightingLook.sunset.colors, tempo: 0,
                                                               inhaleReactive: true))[0]![1]!
        XCTAssertEqual(l[4], .int(256))
        let a = l[0]!
        XCTAssertEqual(a[12], .int(5)); XCTAssertEqual(a[13], .int(6))               // density 6 → e 0.4
        XCTAssertEqual(a[1], .array([.array([.int(-4096), .int(1280)]), .array([.int(4096), .int(1280)])]))
        XCTAssertEqual(a[2], .array([.array([.int(-16384), .int(10240)]), .array([.int(16384), .int(10240)])]))
        XCTAssertEqual(a[4], .int(3072))                                              // visc 3·d, d = 4
        XCTAssertEqual(a[14], .int(13107))                                            // 0.2·u, u = 2
        let spawn = a[5]!
        XCTAssertEqual(spawn.intKeys, [2, 3, 4, 5, 6, 7, 8, 9, 10, 11])
        XCTAssertEqual(spawn[6], .int(20972)); XCTAssertEqual(spawn[7], .int(6554))
        XCTAssertEqual(spawn[8], .int(-1536)); XCTAssertEqual(spawn[9], .int(1536)); XCTAssertEqual(spawn[10], .int(1536))
        XCTAssertEqual(l[2]![4], .int(512))
        let term = a[6]!.arrayValue!
        XCTAssertEqual(term[0][5], .int(256)); XCTAssertEqual(term[0][8], .int(13107))
        XCTAssertEqual(term[1][4], .int(256)); XCTAssertEqual(term[1][8], .int(0))
    }

    func testDensityClampsAndChangesCounts() throws {
        let lo = try CBORValue.decode(ProxyLightingEncoder.mood(.confetti, colors: [.white, .black], tempo: 0.3, density: -50))
        let hi = try CBORValue.decode(ProxyLightingEncoder.mood(.confetti, colors: [.white, .black], tempo: 0.3, density: 99))
        XCTAssertEqual(lo[0]![1]![0]![12], .int(2)); XCTAssertEqual(hi[0]![1]![0]![12], .int(10))
        let lavaHi = try CBORValue.decode(ProxyLightingEncoder.mood(.lava, colors: [.white, .black], tempo: 1, density: 10))
        XCTAssertEqual(lavaHi[0]![1]![1]![12], .int(5)); XCTAssertEqual(lavaHi[0]![1]![1]![13], .int(7))
    }

    func testAllMoodsAllTemposEncodeDeterministically() throws {
        for m in LightingMood.allCases {
            for t in stride(from: 0.0, through: 1.0, by: 0.25) {
                let a = try ProxyLightingEncoder.mood(m, colors: LightingLook.aurora.colors, tempo: t, inhaleReactive: true)
                let b = try ProxyLightingEncoder.mood(m, colors: LightingLook.aurora.colors, tempo: t, inhaleReactive: true)
                XCTAssertEqual(a, b)
                XCTAssertEqual(try CBORValue.decode(a).encoded(), a, "\(m) round-trips")
            }
        }
    }
}

final class LanternControlTests: XCTestCase {
    func testBrightnessByteAndIndex2() throws {
        XCTAssertEqual(try LightingBrightness.byte(fromPercent: 100), 255)
        XCTAssertEqual(try LightingBrightness.byte(fromPercent: 0), 5)
        XCTAssertEqual(try LightingBrightness.byte(fromPercent: 50), 128)
        XCTAssertThrowsError(try LightingBrightness.byte(fromPercent: .nan))
        let raw = Data([10, 20, 30, 40])
        XCTAssertEqual(LightingBrightness.read(raw), 30)
        XCTAssertEqual(try LightingBrightness.modified(raw, percent: 100), Data([10, 20, 255, 40]))
        XCTAssertEqual(try LightingBrightness.modified(Data([9]), percent: 100), Data([255]))
        XCTAssertThrowsError(try LightingBrightness.modified(Data([1, 2]), percent: 50))
        XCTAssertNil(LightingBrightness.read(Data()))
        let w = try LightingBrightness.write(current: raw, percent: 20)
        XCTAssertEqual(w.path, "/u/app/ui/lbrt")
        XCTAssertEqual(w.value, Data([10, 20, 51, 40]))
    }

    func testLanternWrites() throws {
        XCTAssertEqual(LanternControl.command(on: true), LightingWrite(path: "/p/app/ltrn/cmd", value: Data([1]), truncate: false))
        XCTAssertEqual(hex(try LanternControl.timer(seconds: 7200).value), "0000e145")          // 7200.0f LE
        XCTAssertEqual(hex(try LanternControl.timer(seconds: 7200, encoding: .uint32Scaled(200)).value), "00f91500")  // 1 440 000
        XCTAssertEqual(try LanternControl.timer(seconds: 1e9), try LanternControl.timer(seconds: 86400))
        XCTAssertThrowsError(try LanternControl.timer(seconds: .infinity))
        XCTAssertTrue(LanternControl.color(Data([1])).truncate)
        XCTAssertEqual(LanternControl.preview(Data([1])).path, "/p/app/led/pclr")
        XCTAssertEqual(LightingPaths.profileColor(slot: 3), "/u/app/hc/3/colr")
        XCTAssertNil(LightingPaths.profileColor(slot: 4))
    }

    func testStealthAndLanternAreMutuallyExclusive() throws {
        var s = LanternStealthState(lanternOn: true, stealthOn: true)
        XCTAssertFalse(s.lanternOn)                           // normalized
        let color = try ProxyLightingEncoder.staticColors([.white])
        let on = try s.enableLantern(color: color)
        XCTAssertEqual(on.map(\.path), ["/u/app/ui/stlm", "/p/app/ltrn/cmd", "/p/app/ltrn/time", "/p/app/ltrn/colr"])
        XCTAssertEqual(on[0].value, Data([0]))
        XCTAssertTrue(s.lanternOn); XCTAssertFalse(s.stealthOn)
        XCTAssertEqual(try s.enableLantern(color: color).map(\.path), ["/p/app/ltrn/colr"])   // already on: color only
        let st = s.enableStealth()
        XCTAssertEqual(st.map(\.path), ["/p/app/ltrn/cmd", "/u/app/ui/stlm"])
        XCTAssertEqual(st[0].value, Data([0])); XCTAssertEqual(st[1].value, Data([1]))
        XCTAssertFalse(s.lanternOn); XCTAssertTrue(s.stealthOn)
        XCTAssertEqual(s.disableLantern(), [])
        XCTAssertEqual(s.disableStealth().count, 1)
    }

    func testNoLightingWriteTouchesHeat() throws {
        var s = LanternStealthState()
        let writes = try s.enableLantern(color: Data([0])) + s.enableStealth() + s.disableStealth()
        XCTAssertFalse(writes.contains { $0.path == "/p/app/mc" || $0.path.hasPrefix("/p/htr") })
    }
}

final class LightingModelTests: XCTestCase {
    func testTenLooksVerbatim() {
        XCTAssertEqual(LightingLook.builtIns.map(\.name),
                       ["Ember", "Glacier", "Amethyst", "Jade", "Sunset", "Rose Quartz", "Golden Hour", "Deep Sea", "Aurora", "Moonlight"])
        XCTAssertEqual(LightingLook.aurora.colors.map(\.hex), ["#00ff9c", "#00c3ff", "#8a3dff"])
        XCTAssertEqual(LightingLook.moonlight.colors, [c("#E8ECFF")])
        XCTAssertEqual(Set(LightingLook.builtIns.map(\.id)).count, 10)
        XCTAssertEqual(LightingPreset.builtIns.count, 10)
    }

    func testCapabilitySplit() throws {
        XCTAssertEqual(LightingCapability.from(chamberType: 4), .proxyCBOR)
        XCTAssertEqual(LightingCapability.from(chamberType: 5), .proxyCBOR)
        XCTAssertEqual(LightingCapability.from(chamberType: 1), .legacy8Byte)
        XCTAssertEqual(LightingCapability.from(chamberType: nil), .legacy8Byte)
        XCTAssertEqual(LightingCapability.legacy8Byte.availableMoods, [])
        XCTAssertEqual(LightingCapability.proxyCBOR.availableMoods.count, 7)
        XCTAssertFalse(LightingCapability.legacy8Byte.supportsPreview)

        let mood = LightingEffect.mood(MoodSettings(mood: .lava, colors: LightingLook.ember.colors))
        XCTAssertFalse(LightingCapability.legacy8Byte.supports(mood))
        XCTAssertThrowsError(try LightingCapability.legacy8Byte.encode(mood))
        XCTAssertEqual(ProxyLightingDecoder.kind(of: try LightingCapability.proxyCBOR.encode(mood)!), 2)

        let solid = LightingEffect.solid(colors: [c("#ff3d00")], inhaleReactive: false)
        XCTAssertEqual(hex(try LightingCapability.legacy8Byte.encode(solid)!), "ff3d000001000000")
        XCTAssertEqual(try LightingCapability.proxyCBOR.encode(solid), try ProxyLightingEncoder.staticColors([c("#ff3d00")]))
        XCTAssertThrowsError(try LightingCapability.legacy8Byte.encode(.solid(colors: LightingLook.ember.colors, inhaleReactive: false)))
        XCTAssertNil(try LightingCapability.proxyCBOR.encode(.off))
    }

    func testPhaseLightingFallbackAndDedup() throws {
        let idle = LightingEffect.solid(colors: [.white], inhaleReactive: false)
        let active = LightingEffect.mood(MoodSettings(mood: .disco, colors: LightingLook.ember.colors, tempo: 0.8, inhaleReactive: true))
        let pl = PhaseLighting([.idle: idle, .active: active])
        XCTAssertEqual(pl.effect(for: .preheat), idle)
        XCTAssertEqual(pl.effect(for: .active), active)
        XCTAssertNil(try pl.write(entering: .preheat, from: .idle, capability: .proxyCBOR))   // same bytes
        let w = try pl.write(entering: .active, from: .ready, capability: .proxyCBOR)
        XCTAssertEqual(w?.path, "/p/app/ltrn/colr"); XCTAssertEqual(w?.truncate, true)
        XCTAssertNil(try PhaseLighting().write(entering: .idle, from: nil, capability: .proxyCBOR))

        let legacy = pl.adapted(to: .legacy8Byte)
        XCTAssertEqual(legacy.effect(for: .active), .legacy(color: c("#ff3d00"), mode: .staticColor))
        XCTAssertNotNil(try legacy.write(entering: .active, from: nil, capability: .legacy8Byte))
    }

    func testPresetCodableRoundTrip() throws {
        let p = LightingPreset(id: "p1", name: "Night", phases: PhaseLighting([
            .idle: .solid(colors: LightingLook.deepSea.colors, inhaleReactive: false),
            .active: .mood(MoodSettings(mood: .confetti, colors: LightingLook.aurora.colors, tempo: 0.4, density: 8)),
            .cooldown: .off,
        ]), brightnessPercent: 140, stealth: false)
        XCTAssertEqual(p.brightnessPercent, 100)
        let back = try JSONDecoder().decode(LightingPreset.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back, p)
    }
}

final class SunsetFadeTests: XCTestCase {
    func testFifteenMinuteScheduleFrom100() throws {
        let plan = try SunsetFadePlanner(startPercent: 100, minutes: 15)
        let s = plan.schedule()
        XCTAssertEqual(s.count, 30)
        XCTAssertEqual(s.first, SunsetFadeStep(offsetSeconds: 30, action: .brightness(percent: 97)))   // 100·(1−1/30)
        XCTAssertEqual(s[14].action, .brightness(percent: 50))
        XCTAssertEqual(s[28].action, .brightness(percent: 5))                                            // floor (3.33 → 5)
        XCTAssertEqual(s.last, SunsetFadeStep(offsetSeconds: 900, action: .lanternOff))
        let pcts = s.compactMap { if case .brightness(let p) = $0.action { p } else { nil } }
        XCTAssertEqual(pcts, pcts.sorted(by: >))
    }

    func testDurationsAndValidation() throws {
        XCTAssertEqual(try SunsetFadePlanner(startPercent: 60, minutes: 60).schedule().count, 120)
        XCTAssertEqual(try SunsetFadePlanner(startPercent: 60, minutes: 30).action(atElapsed: 0), .brightness(percent: 60))
        XCTAssertEqual(try SunsetFadePlanner(startPercent: 60, minutes: 30).action(atElapsed: 5000), .lanternOff)
        XCTAssertThrowsError(try SunsetFadePlanner(startPercent: .nan, minutes: 15))
        XCTAssertEqual(SunsetFadePlanner.allowedMinutes, [15, 30, 60])
    }
}
