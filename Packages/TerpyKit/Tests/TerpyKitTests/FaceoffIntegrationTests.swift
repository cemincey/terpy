import XCTest
@testable import TerpyKit

/// M7 integration helpers: preset mapping, heat mapping, hard-pull watch, calibration, Demo draws,
/// and the app's bundled `Personas.json` staying in sync with the embedded roster.
final class FaceoffIntegrationTests: XCTestCase {

    func testEveryPersonaPresetResolvesWithinLimits() {
        let limits = HeatLimits()
        for p in PersonaRoster.builtIn.personas {
            XCTAssertFalse(p.preferredPresets.isEmpty, p.id)
            for id in p.preferredPresets {
                XCTAssertTrue(FaceoffPresetMap.isKnown(id), "\(p.id) → \(id)")
                let preset = FaceoffPresetMap.preset(for: id)
                XCTAssertTrue((limits.minF...limits.maxF).contains(preset.targetF), id)
                XCTAssertTrue((10...120).contains(preset.durationS), id)
                XCTAssertNotNil(BuiltInPresets.preset(id: preset.id), "\(id) maps to M5 preset \(preset.id)")
            }
        }
    }

    func testVariantsAndFallback() {
        let hot = FaceoffPresetMap.preset(for: "balanced-hot")
        XCTAssertEqual(hot.id, "balanced")
        XCTAssertEqual(hot.targetF, 540)
        XCTAssertNil(hot.ramp)
        let cloud = FaceoffPresetMap.preset(for: "hot-cloud")
        XCTAssertEqual(cloud.id, "max-vapor")
        XCTAssertEqual(cloud.targetF, 585)
        XCTAssertLessThanOrEqual(cloud.targetF, HeatLimits().maxF)
        XCTAssertEqual(FaceoffPresetMap.preset(for: "flavor").targetF, 455)
        XCTAssertFalse(FaceoffPresetMap.isKnown("nope"))
        XCTAssertEqual(FaceoffPresetMap.preset(for: "nope").id, BuiltInPresets.defaultPresetId)
    }

    func testHeatPhaseMapping() {
        XCTAssertEqual(FaceoffHeatState.from(.preheating), .preheat)
        XCTAssertEqual(FaceoffHeatState.from(.ready), .ready)
        XCTAssertEqual(FaceoffHeatState.from(.active), .active)
        XCTAssertEqual(FaceoffHeatState.from(.fading), .fade)
        XCTAssertEqual(FaceoffHeatState.from(.cooldown), .cooldown)
        XCTAssertEqual(FaceoffHeatState.from(.idle), .idle)
        XCTAssertEqual(FaceoffHeatState.from(.sleeping), .idle)
        XCTAssertNil(FaceoffHeatState.from(.disconnected))
        XCTAssertNil(FaceoffHeatState.from(.unknown))
        for phase in [HeatPhase.preheating, .ready, .active, .fading] {
            XCTAssertTrue(FaceoffHeatState.from(phase)!.isHeating, "\(phase)")
        }
    }

    func testHardPullWatchFiresOncePerRun() {
        var w = HardPullWatch(threshold: 0.85)
        var fires = 0
        var t = 0.0
        for _ in 0..<20 { if w.update(level: 0.95, time: t) { fires += 1 }; t += 0.1 }   // 2 s over
        XCTAssertEqual(fires, 1)
        for _ in 0..<5 { if w.update(level: 0.4, time: t) { fires += 1 }; t += 0.1 }
        for _ in 0..<4 { if w.update(level: 0.9, time: t) { fires += 1 }; t += 0.1 }    // 0.3 s: too short
        XCTAssertEqual(fires, 1)
        _ = w.update(level: 0.2, time: t)
        for _ in 0..<10 { if w.update(level: 0.9, time: t) { fires += 1 }; t += 0.1 }
        XCTAssertEqual(fires, 2)
        XCTAssertFalse(w.update(level: .nan, time: t))
    }

    func testCalibrationFindsThreePulls() {
        var cal = DrawCalibration()
        var t = 0.0
        func feed(_ raw: Double, for seconds: Double) {
            let end = t + seconds
            while t < end { cal.ingest(time: t, raw: raw + 0.002 * sin(t * 7)); t += 0.1 }
        }
        feed(0.05, for: 4.2)
        XCTAssertEqual(cal.stage, .pulls)
        XCTAssertEqual(cal.baseline ?? 0, 0.05, accuracy: 0.005)
        for amp in [0.20, 0.22, 0.18] {
            feed(0.05, for: 1)
            feed(0.05 + amp, for: 2.5)
        }
        feed(0.05, for: 1)
        XCTAssertEqual(cal.stage, .done)
        let r = try! XCTUnwrap(cal.result)
        XCTAssertEqual(r.peaks.count, 3)
        XCTAssertEqual(r.peaks[1], 0.22, accuracy: 0.01)
        XCTAssertGreaterThan(r.span, 0.2)
        // The seeded normalizer reads a typical pull of the calibrated size around 0.8–0.95.
        var n = DrawNormalizer(peaks: r.peaks)
        var last = 0.0
        for i in 0..<20 { last = n.update(raw: 0.05, time: Double(i) * 0.1).level }
        for i in 20..<40 { last = n.update(raw: 0.25, time: Double(i) * 0.1).level }
        XCTAssertGreaterThan(last, 0.7)
    }

    func testCalibrationIgnoresBlipsAndTimesOut() {
        var cal = DrawCalibration()
        var t = 0.0
        while t < 4.5 { cal.ingest(time: t, raw: 0.05); t += 0.1 }
        // 0.2 s blips never count.
        for _ in 0..<5 {
            cal.ingest(time: t, raw: 0.3); t += 0.1
            cal.ingest(time: t, raw: 0.3); t += 0.1
            cal.ingest(time: t, raw: 0.05); t += 0.5
        }
        XCTAssertTrue(cal.peaks.isEmpty)
        while t < 62 { cal.ingest(time: t, raw: 0.05); t += 0.5 }
        XCTAssertEqual(cal.stage, .failed)
        XCTAssertNil(cal.result)
    }

    /// A Demo round end to end: heat telemetry + held "draws" from the synthesizer → round engine →
    /// a scored, counted report with real pulls (what the app's Demo mode does).
    func testDemoSynthRoundScores() {
        var synth = DemoDrawSynth()
        var engine = FaceoffRoundEngine(intent: FaceoffProfileIntent(targetTempF: 525))
        let holds: [ClosedRange<Double>] = [24...28.5, 33...37.5, 42...46.5]
        var t = 0.0
        while engine.phase != .finished, t < 120 {
            let state: FaceoffHeatState
            let temp: Double
            switch t {
            case ..<20: state = .preheat; temp = 80 + (525 - 80) * t / 20
            case ..<60: state = .active; temp = 525
            default: state = .cooldown; temp = 525 - (t - 60) * 8
            }
            let raw = synth.sample(time: t, holding: holds.contains { $0.contains(t) })
            engine.ingest(FaceoffSample(time: t, tempF: temp, drawRaw: raw, state: state))
            t += 0.2
        }
        XCTAssertEqual(engine.phase, .finished)
        let r = engine.report(priorPeaks: [])
        XCTAssertEqual(r.pulls.count, 3)
        XCTAssertTrue(r.gate.counted)
        XCTAssertGreaterThan(r.breakdown.total, 50)
        XCTAssertEqual(r.breakdown.hardPullCount, 0)
    }

    /// The app ships `App/Resources/Faceoff/Personas.json` so the roster can grow without code
    /// changes (§7.8.6); it must decode and match the embedded roster.
    func testBundledPersonasJSONMatchesEmbedded() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("App/Resources/Faceoff/Personas.json")
        let data = try Data(contentsOf: url)
        let bundled = try PersonaRoster.load(from: data)
        XCTAssertEqual(bundled, PersonaRoster.builtIn)
    }
}
