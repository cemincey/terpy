import XCTest
@testable import TerpyKit

final class RampPresetTests: XCTestCase {

    func testCatalogHasShapesAndPresetCurves() {
        let all = BuiltInRampPresets.all
        XCTAssertEqual(Set(all.map(\.id)).count, all.count, "ids are unique")
        for id in ["shape-terp", "shape-rise", "shape-banger", "shape-finish", "match-rosin", "match-diamonds"] {
            XCTAssertNotNil(BuiltInRampPresets.preset(id: id), id)
        }
        for pid in ["flavor", "balanced", "max-vapor", "session", "rosin", "diamonds"] {
            XCTAssertTrue(all.contains { $0.source == .presetCurve(pid) }, pid)
            XCTAssertNotNil(BuiltInPresets.preset(id: pid))
        }
        XCTAssertTrue(all.allSatisfy { !$0.name.isEmpty && !$0.intent.isEmpty })
    }

    func testEveryPresetMakesAValidClampedCurve() {
        let limits = ProfileLimits.default
        for preset in BuiltInRampPresets.all {
            for base in [350.0, 500, 590] {
                for k in [0.5, 1, 1.5] {
                    let c = preset.curve(baseF: base, durationS: 45, intensity: k, limits: limits)
                    XCTAssertGreaterThanOrEqual(c.keyframes.count, 2, preset.id)
                    XCTAssertLessThanOrEqual(c.keyframes.count, RampCurve.maxKeyframes, preset.id)
                    XCTAssertTrue(c.validated(limits: limits).isValid, preset.id)
                    for kf in c.keyframes {
                        XCTAssertLessThanOrEqual(kf.tempF, limits.rampCeilingF, preset.id)
                        XCTAssertGreaterThanOrEqual(kf.tempF, limits.minTempF, preset.id)
                        XCTAssertLessThan(kf.tempF, 600)
                        XCTAssertEqual(kf.tempF.truncatingRemainder(dividingBy: 5), 0, "5 °F grid")
                    }
                    XCTAssertEqual(c.durationS, 45, accuracy: 1, preset.id)
                }
            }
        }
    }

    func testShapeFollowsBaseAndIntensity() {
        let rise = BuiltInRampPresets.preset(id: "shape-rise")!
        let c = rise.curve(baseF: 500, durationS: 40)
        XCTAssertEqual(c.sortedKeyframes.first?.tempF, 480)   // −20
        XCTAssertEqual(c.sortedKeyframes.last?.tempF, 540)    // +40
        let soft = rise.curve(baseF: 500, durationS: 40, intensity: 0.5)
        XCTAssertEqual(soft.sortedKeyframes.first?.tempF, 490)
        XCTAssertEqual(soft.sortedKeyframes.last?.tempF, 520)
        // Out-of-range intensity is clamped to 0.5–1.5.
        XCTAssertEqual(rise.curve(baseF: 500, durationS: 40, intensity: 9),
                       rise.curve(baseF: 500, durationS: 40, intensity: 1.5))
    }

    func testPresetCurveShiftsToBaseAndStretchesTime() {
        let flavor = BuiltInRampPresets.preset(id: "curve-flavor")!   // 440 → 470 around 455, 50 s
        XCTAssertEqual(flavor.suggestedTargetF, 455)
        let c = flavor.curve(baseF: 500, durationS: 100)
        XCTAssertEqual(c.sortedKeyframes.map(\.tempF), [485, 515])
        XCTAssertEqual(c.sortedKeyframes.map(\.timeS), [0, 100])
        let maxV = BuiltInRampPresets.preset(id: "curve-max-vapor")!.curve(baseF: 500, durationS: 70)
        XCTAssertEqual(maxV.boosts.map(\.atS), [44])   // 22 s of 35 → 44 s of 70
    }

    func testHotPresetNeverPassesCeiling() {
        let limits = ProfileLimits.device(warnTempF: 540, neverExceedF: nil)
        let c = BuiltInRampPresets.preset(id: "curve-diamonds")!.curve(baseF: 580, durationS: 40, intensity: 1.5, limits: limits)
        XCTAssertTrue(c.keyframes.allSatisfy { $0.tempF <= limits.rampCeilingF })
    }

    func testPreviewIsNormalized() {
        for preset in BuiltInRampPresets.all {
            let pts = preset.previewPoints(count: 12)
            XCTAssertEqual(pts.count, 12)
            XCTAssertEqual(pts.first?.x, 0)
            XCTAssertEqual(pts.last?.x, 1)
            XCTAssertTrue(pts.allSatisfy { $0.y >= 0 && $0.y <= 1 }, preset.id)
        }
    }
}

final class DrawCalibrationDemoTests: XCTestCase {

    /// The app's Demo loop: 10 Hz samples from `DemoDrawSynth`, rest, then three held pulls.
    func testDemoSynthCompletesCalibration() {
        var synth = DemoDrawSynth()
        var cal = DrawCalibration()
        var t = 0.0
        func run(_ seconds: Double, holding: Bool) {
            let end = t + seconds
            while t < end {
                cal.tick(time: t)
                cal.ingest(time: t, raw: synth.sample(time: t, holding: holding))
                t += 0.1
            }
        }
        run(4.5, holding: false)
        XCTAssertEqual(cal.stage, .pulls)
        XCTAssertEqual(cal.progress, 0.25, accuracy: 0.001)
        for _ in 0..<3 {
            run(1.5, holding: true)
            run(1.2, holding: false)
        }
        XCTAssertEqual(cal.stage, .done)
        XCTAssertEqual(cal.progress, 1)
        let r = try! XCTUnwrap(cal.result)
        XCTAssertEqual(r.peaks.count, 3)
        XCTAssertEqual(r.baseline, 0.03, accuracy: 0.01)
        XCTAssertGreaterThan(r.span, 0.15)
    }

    func testStuckHoldFailsWithReason() {
        var synth = DemoDrawSynth()
        var cal = DrawCalibration()
        var t = 0.0
        while t < 20 {
            cal.ingest(time: t, raw: synth.sample(time: t, holding: t > 5))
            t += 0.1
        }
        XCTAssertEqual(cal.stage, .failed)
        XCTAssertEqual(cal.failure, .pullNeverEnded)
    }

    func testNoSamplesStillTimesOut() {
        var cal = DrawCalibration()
        cal.tick(time: 0)
        cal.tick(time: 30)
        XCTAssertEqual(cal.stage, .rest)
        cal.tick(time: 61)
        XCTAssertEqual(cal.stage, .failed)
        XCTAssertEqual(cal.failure, .timedOut)
    }

    func testSynthResetClearsHeldLevel() {
        var synth = DemoDrawSynth()
        _ = synth.sample(time: 0, holding: true)
        _ = synth.sample(time: 1, holding: true)
        synth.reset()
        XCTAssertLessThan(synth.sample(time: 5, holding: false), 0.05)
    }
}
