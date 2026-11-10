import XCTest
@testable import TerpyKit

final class ProfileM5Tests: XCTestCase {

    func profile(_ name: String = "Daily", temp: Double = 500, time: Double = 40) -> Profile {
        Profile(id: "p1", name: name, tempF: temp, timeS: time)
    }

    // MARK: Limits

    func testLimitsNeverReachHardCutoff() {
        let l = ProfileLimits(minTempF: 700, maxTempF: 650, warnTempF: 999)
        XCTAssertLessThanOrEqual(l.maxTempF, 590)
        XCTAssertLessThan(l.minTempF, l.maxTempF)
        XCTAssertLessThanOrEqual(l.warnTempF, l.maxTempF)
        XCTAssertLessThan(l.rampCeilingF, ProfileLimits.hardCutoffF)
        let n = ProfileLimits(minTempF: .nan, maxTempF: .infinity, warnTempF: .nan)
        XCTAssertEqual(n.minTempF, 350)
        XCTAssertEqual(n.maxTempF, 590)
        XCTAssertEqual(n.warnTempF, 560)
    }

    func testRampCeilingIsMinOfWarnMax590() {
        XCTAssertEqual(ProfileLimits().rampCeilingF, 560)
        XCTAssertEqual(ProfileLimits(maxTempF: 540, warnTempF: 560).rampCeilingF, 540)
        XCTAssertEqual(ProfileLimits(maxTempF: 590, warnTempF: 590).rampCeilingF, 590)
    }

    // MARK: Validation

    func testValidProfilePassesUnchanged() {
        let v = ProfileValidator.validate(profile())
        XCTAssertTrue(v.isValid)
        XCTAssertFalse(v.wasClamped)
        XCTAssertEqual(v.profile, profile())
    }

    func testTempAndTimeClampedAndReported() {
        let v = ProfileValidator.validate(profile(temp: 650, time: 5))
        XCTAssertTrue(v.isValid)
        XCTAssertEqual(v.profile.tempF, 590)
        XCTAssertEqual(v.profile.timeS, 15)
        XCTAssertTrue(v.adjustments.contains { $0.field == .temp && $0.reason == .aboveMaximum })
        XCTAssertTrue(v.adjustments.contains { $0.field == .time && $0.reason == .belowMinimum })
        let low = ProfileValidator.validate(profile(temp: 200, time: 500))
        XCTAssertEqual(low.profile.tempF, 350)
        XCTAssertEqual(low.profile.timeS, 120)
    }

    func testNaNIsRejectedNotWritten() {
        let v = ProfileValidator.validate(profile(temp: .nan, time: .infinity))
        XCTAssertFalse(v.isValid)
        XCTAssertTrue(v.errors.contains { $0.field == .temp })
        XCTAssertTrue(v.errors.contains { $0.field == .time })
        XCTAssertEqual(v.profile.tempF, 350) // safe fallback, but invalid
    }

    func testHugeFiniteValueDoesNotTrap() {
        let v = ProfileValidator.validate(profile(temp: 1e300))
        XCTAssertEqual(v.profile.tempF, 590)
    }

    func testWarnTemperatureProducesWarning() {
        let v = ProfileValidator.validate(profile(temp: 575))
        XCTAssertTrue(v.isValid)
        XCTAssertTrue(v.warnings.contains { $0.field == .temp })
    }

    func testBoostClampedToRangeAndToMaxMinusTarget() {
        var p = profile(temp: 570)
        p.boostTempF = 35
        p.boostTimeS = 90
        let v = ProfileValidator.validate(p)
        XCTAssertEqual(v.profile.boostTempF, 20)   // 570 + 20 = 590
        XCTAssertEqual(v.profile.boostTimeS, 60)
        XCTAssertTrue(v.adjustments.contains { $0.field == .boostTemp && $0.reason == .boostExceedsMax })
        p.boostTempF = 80
        p.tempF = 450
        XCTAssertEqual(ProfileValidator.validate(p).profile.boostTempF, 40)
        p.boostTempF = -5
        XCTAssertEqual(ProfileValidator.validate(p).profile.boostTempF, 0)
    }

    func testColorValidation() {
        var p = profile()
        p.colorBytes = [0xA2, 0x01, 0x02]
        XCTAssertTrue(ProfileValidator.validate(p).isValid)
        p.colorBytes = [1, 2, 3, 4, 5, 6, 7, 8]
        XCTAssertTrue(ProfileValidator.validate(p).isValid)
        p.colorBytes = [0x01, 0x02]
        XCTAssertFalse(ProfileValidator.validate(p).isValid)
    }

    // MARK: Names

    func testNameTruncatedTo16Bytes() {
        let v = ProfileValidator.validate(profile("Extremely Long Profile Name"))
        XCTAssertEqual(v.profile.name, "Extremely Long P")
        XCTAssertEqual(v.profile.name.utf8.count, 16)
        XCTAssertTrue(v.adjustments.contains { $0.field == .name && $0.reason == .truncated })
    }

    func testNameTruncationNeverSplitsMultibyteCharacters() {
        let s = ProfileName.sanitizedForWrite("Ünïcødé🔥🔥🔥🔥", maxBytes: 16)
        XCTAssertLessThanOrEqual(s.utf8.count, 16)
        XCTAssertTrue("Ünïcødé🔥🔥🔥🔥".hasPrefix(s))
    }

    func testNameStripsControlCharactersAndRejectsEmpty() {
        XCTAssertEqual(ProfileName.sanitizedForWrite("  A\u{0}B\nC  "), "ABC")
        XCTAssertFalse(ProfileValidator.validate(profile("   ")).isValid)
    }

    func testNameReadDecodesUpTo32BytesAndStopsAtNul() {
        let bytes = Array("Balanced".utf8) + [0, 0x41, 0x42]
        XCTAssertEqual(ProfileName.decodeRead(bytes), "Balanced")
        let long = [UInt8](repeating: 0x41, count: 40)
        XCTAssertEqual(ProfileName.decodeRead(long).count, 32)
    }

    // MARK: Model

    func testTerpyEnhancedAndCodableRoundTrip() throws {
        var p = profile()
        XCTAssertFalse(p.isTerpyEnhanced)
        p.ramp = RampCurve(keyframes: [RampKeyframe(0, 480), RampKeyframe(30, 520)])
        p.tags = ["daily"]
        p.notes = "n"
        p.favorite = true
        XCTAssertTrue(p.isTerpyEnhanced)
        let data = try JSONEncoder().encode(p)
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: data), p)
    }

    func testDuplicateAndUsage() {
        var p = profile()
        p.favorite = true
        p.recordUse(at: Date(timeIntervalSince1970: 10))
        XCTAssertEqual(p.usageCount, 1)
        XCTAssertEqual(p.updatedAt, Date(timeIntervalSince1970: 10))
        let d = p.duplicated(newId: "p2", at: Date(timeIntervalSince1970: 20))
        XCTAssertEqual(d.id, "p2")
        XCTAssertEqual(d.name, "Daily copy")
        XCTAssertEqual(d.usageCount, 0)
        XCTAssertFalse(d.favorite)
    }

    func testRampInProfileIsClampedToRampCeiling() {
        var p = profile()
        p.ramp = RampCurve(keyframes: [RampKeyframe(0, 300), RampKeyframe(200, 595)])
        let v = ProfileValidator.validate(p)
        XCTAssertEqual(v.profile.ramp?.keyframes.first?.tempF, 350)
        XCTAssertEqual(v.profile.ramp?.keyframes.last?.tempF, 560)
        XCTAssertEqual(v.profile.ramp?.keyframes.last?.timeS, 120)
        XCTAssertTrue(v.adjusted(.ramp))
    }

    // MARK: Presets

    func testBuiltInPresetsDecode() {
        let all = BuiltInPresets.all
        XCTAssertEqual(all.count, 8)
        XCTAssertEqual(Set(all.map(\.id)).count, 8)
        XCTAssertNotNil(BuiltInPresets.preset(id: BuiltInPresets.defaultPresetId))
        let balanced = BuiltInPresets.preset(id: "balanced")!
        XCTAssertEqual(balanced.targetF, 510)
        XCTAssertEqual(balanced.durationS, 40)
        XCTAssertEqual(balanced.ramp?.interpolation, .easeIn)
        XCTAssertEqual(balanced.ramp?.keyframes, [RampKeyframe(0, 495), RampKeyframe(40, 525)])
        XCTAssertEqual(balanced.lightingPresetId, "ember-breathe")
    }

    func testPresetTableValues() {
        let expect: [String: (Double, Double)] = [
            "flavor": (455, 50), "balanced": (510, 40), "max-vapor": (575, 35), "low-and-slow": (430, 75),
            "session": (500, 90), "rosin": (470, 45), "diamonds": (545, 40), "warm-qtip": (350, 20),
        ]
        for p in BuiltInPresets.all {
            let e = expect[p.id]!
            XCTAssertEqual(p.targetF, e.0, p.id)
            XCTAssertEqual(p.durationS, e.1, p.id)
        }
        XCTAssertNil(BuiltInPresets.preset(id: "low-and-slow")!.ramp)
        XCTAssertEqual(BuiltInPresets.preset(id: "max-vapor")!.boosts, [RampBoost(atS: 22)])
        XCTAssertEqual(BuiltInPresets.preset(id: "session")!.ramp?.interpolation, .step)
        XCTAssertFalse(BuiltInPresets.preset(id: "warm-qtip")!.countsTowardStats)
    }

    func testEveryPresetMakesAValidProfile() {
        for p in BuiltInPresets.all {
            let v = p.makeProfile(id: p.id)
            XCTAssertTrue(v.isValid, "\(p.id): \(v.errors)")
            XCTAssertLessThanOrEqual(v.profile.name.utf8.count, 16)
            XCTAssertLessThanOrEqual(v.profile.tempF, 590)
        }
    }

    func testMaxVaporRampIsClampedToWarnByDefault() {
        let v = BuiltInPresets.preset(id: "max-vapor")!.makeProfile()
        XCTAssertEqual(v.profile.ramp?.keyframes.last?.tempF, 560)
        XCTAssertTrue(v.adjusted(.ramp))
        XCTAssertTrue(v.warnings.contains { $0.field == .temp })
        XCTAssertEqual(v.profile.ramp?.boosts, [RampBoost(atS: 22)])
        // With the warn raised to 590 nothing is clamped.
        let raised = BuiltInPresets.preset(id: "max-vapor")!.makeProfile(limits: ProfileLimits(warnTempF: 590))
        XCTAssertFalse(raised.adjusted(.ramp))
    }

    func testWarmQtipUsesDeviceMinimum() {
        let q = BuiltInPresets.preset(id: "warm-qtip")!
        XCTAssertTrue(q.usesDeviceMinimum)
        XCTAssertEqual(q.makeProfile(limits: ProfileLimits(minTempF: 400)).profile.tempF, 400)
        XCTAssertTrue(q.makeProfile().profile.tags.contains("care"))
    }

    func testPresetJSONRoundTripsAppendixBShape() throws {
        let json = #"{"id":"balanced","name":"Balanced","nickname":"Happy Medium","targetF":510,"durationS":40,"ramp":{"interpolation":"easeIn","keyframes":[[0,495],[40,525]]},"boosts":[],"lightingPresetId":"ember-breathe","countsTowardStats":true}"#
        let p = try JSONDecoder().decode(Preset.self, from: Data(json.utf8))
        XCTAssertEqual(p, BuiltInPresets.preset(id: "balanced")!.withoutIntent)
        let again = try JSONDecoder().decode(Preset.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(again, p)
    }

    func testMalformedKeyframeFailsToDecode() {
        let json = #"{"interpolation":"linear","keyframes":[[0,495,1]]}"#
        XCTAssertThrowsError(try JSONDecoder().decode(RampCurve.self, from: Data(json.utf8)))
    }
}

private extension Preset {
    var withoutIntent: Preset { var p = self; p.intent = nil; return p }
}
