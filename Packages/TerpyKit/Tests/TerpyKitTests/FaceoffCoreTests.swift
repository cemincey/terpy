import XCTest
@testable import TerpyKit

/// Synthetic telemetry for Faceoff tests (10 Hz).
enum FaceoffSynth {
    struct Pull {
        var start: Double
        var duration: Double
        /// Raw draw amplitude above the baseline.
        var amplitude: Double = 0.12
        /// Raw wobble amplitude (spikiness).
        var wobble: Double = 0
    }

    /// A steady prior peak history so the normalizer span is stable (~0.23).
    static let priorPeaks = Array(repeating: 0.2, count: 10)

    /// Heat starts at t = 0, ramps 80 °F → target over `preheat` s, holds until
    /// `preheat + hold`, then cools for `tail` s. `pause` marks a safety pause (from, to).
    static func session(target: Double = 500, preheat: Double = 20, hold: Double = 40, tail: Double = 6,
                        pulls: [Pull], pause: (Double, Double)? = nil, dt: Double = 0.1) -> [FaceoffSample] {
        var out: [FaceoffSample] = []
        let end = preheat + hold
        let steps = Int(((end + tail) / dt).rounded())
        for i in 0...steps {
            let t = Double(i) * dt
            var temp: Double
            var state: FaceoffHeatState
            if t < preheat {
                temp = 80 + (target - 80) * t / preheat
                state = .preheat
            } else if t <= end {
                temp = target
                state = .active
            } else {
                temp = target - 15 * (t - end)
                state = .cooldown
            }
            var raw = 0.05
            for p in pulls where t >= p.start && t <= p.start + p.duration {
                let x = t - p.start
                let env = min(1, x / 0.3, (p.duration - x) / 0.3)
                let wob = p.wobble * (i % 2 == 0 ? 1 : -1)
                raw += max(0, (p.amplitude + wob) * env)
                if state == .active { temp -= min(10, 8 * x) }
            }
            if let (a, b) = pause, t >= a, t < b, state.isHeating { state = .safetyPause }
            out.append(FaceoffSample(time: t, tempF: temp, drawRaw: raw, state: state))
        }
        return out
    }

    static func runRound(_ samples: [FaceoffSample], intent: FaceoffProfileIntent,
                         normalizeHeat: Bool = false) -> (FaceoffRoundEngine, RipReport) {
        var engine = FaceoffRoundEngine(intent: intent)
        for s in samples { engine.ingest(s) }
        if engine.phase != .finished, let last = samples.last { engine.finish(at: last.time) }
        return (engine, engine.report(priorPeaks: priorPeaks, normalizeHeat: normalizeHeat))
    }

    static let goodPulls = [Pull(start: 22, duration: 5), Pull(start: 32, duration: 5), Pull(start: 42, duration: 5)]
}

final class FaceoffRandomTests: XCTestCase {
    func testSameSeedSameSequence() {
        var a = FaceoffRandom(seed: 42), b = FaceoffRandom(seed: 42)
        for _ in 0..<100 { XCTAssertEqual(a.next(), b.next()) }
        var c = FaceoffRandom(seed: 43)
        XCTAssertNotEqual(FaceoffRandom(seed: 42).state, c.state)
        XCTAssertNotEqual(a.next(), c.next())
    }

    func testUnitRangeAndNormalMean() {
        var r = FaceoffRandom(seed: 7)
        var sum = 0.0
        for _ in 0..<10_000 {
            let u = r.unit()
            XCTAssert(u >= 0 && u < 1)
            sum += r.normal(mean: 0.5, sd: 0.1)
        }
        XCTAssertEqual(sum / 10_000, 0.5, accuracy: 0.01)
    }

    func testStringHashIsStable() {
        XCTAssertEqual(FaceoffRandom.hash(""), 0xCBF2_9CE4_8422_2325)   // FNV-1a offset basis
        XCTAssertEqual(FaceoffRandom.hash("a"), 0xAF63_DC4C_8601_EC8C)  // published FNV-1a vector
        XCTAssertEqual(FaceoffRandom(seedString: "x"), FaceoffRandom(seedString: "x"))
    }
}

final class FaceoffSignalTests: XCTestCase {
    func testNormalizerDetectsPullAndUsesDefaultSpanUntilThreePeaks() {
        var n = DrawNormalizer()
        XCTAssertEqual(n.span, 0.25)
        var starts = 0, ends = 0
        for pull in 0..<3 {
            let base = Double(pull) * 10
            for i in 0..<100 {
                let t = base + Double(i) * 0.1
                let raw = (i >= 20 && i < 50) ? 0.25 : 0.05
                let o = n.update(raw: raw, time: t)
                if o.pullStarted { starts += 1 }
                if o.pullEnded { ends += 1 }
                XCTAssert(o.level >= 0 && o.level <= 1)
            }
            if pull < 2 { XCTAssertEqual(n.span, 0.25) }
        }
        XCTAssertEqual(starts, 3)
        XCTAssertEqual(ends, 3)
        XCTAssertEqual(n.peaks.count, 3)
        // span = max(0.04, P90(peaks)·1.15), peaks ≈ 0.2 above baseline
        XCTAssertEqual(n.span, FaceoffStats.percentile(n.peaks, 0.9) * 1.15, accuracy: 1e-12)
        XCTAssertEqual(n.span, 0.23, accuracy: 0.01)
    }

    func testNormalizerBaselineDriftsUpSlowlyAndDropsAtOnce() {
        var n = DrawNormalizer()
        _ = n.update(raw: 0.10, time: 0)
        _ = n.update(raw: 0.50, time: 1)          // +1 s → baseline rises by 0.01 only
        XCTAssertEqual(n.baseline ?? 0, 0.11, accuracy: 1e-12)
        _ = n.update(raw: 0.02, time: 2)          // falls straight to a lower raw value
        XCTAssertEqual(n.baseline ?? 0, 0.02, accuracy: 1e-12)
    }

    func testNormalizerHysteresisThresholds() {
        var n = DrawNormalizer(peaks: [0.2, 0.2, 0.2])       // span 0.23
        _ = n.update(raw: 0, time: 0)
        XCTAssertFalse(n.update(raw: 0.06, time: 0.1).inPull)  // 0.06 < 0.3·0.23 = 0.069
        XCTAssertTrue(n.update(raw: 0.08, time: 0.2).pullStarted)
        XCTAssertTrue(n.update(raw: 0.035, time: 0.3).inPull)  // lift ≈ 0.032 > 0.12·0.23 = 0.0276
        XCTAssertTrue(n.update(raw: 0.02, time: 0.4).pullEnded)
    }

    func testNormalizerIgnoresNonFinite() {
        var n = DrawNormalizer()
        let o = n.update(raw: .nan, time: 0)
        XCTAssertEqual(o.level, 0)
        XCTAssertNil(n.baseline)
    }

    func testPuffCounterHysteresis() {
        var c = PuffCounter()
        for v in [0.0, 0.4, 0.5, 0.3, 0.2, 0.4, 0.1, 0.36, 0.15, 0.35] { c.update(level: v) }
        // 0.4 counts; 0.3/0.2 don't re-arm; 0.4 again no; 0.1 re-arms; 0.36 counts; 0.15 re-arms; 0.35 counts
        XCTAssertEqual(c.count, 3)
    }

    func testTempDipDetectsValidDipOnly() {
        var d = TempDipDetector()
        var t = 0.0
        func feed(_ f: Double, _ seconds: Double) {
            let end = t + seconds
            while t < end { d.update(time: t, tempF: f); t += 0.1 }
        }
        feed(500, 5)
        // 10 °F drop over 1 s, hold 2 s, recover over 1 s.
        for i in 0..<10 { d.update(time: t, tempF: 500 - Double(i + 1)); t += 0.1 }
        feed(490, 2)
        for i in 0..<10 { d.update(time: t, tempF: 490 + Double(i + 1)); t += 0.1 }
        feed(500, 5)
        XCTAssertEqual(d.dips.count, 1)
        XCTAssertGreaterThanOrEqual(d.dips[0].dipF, 6)
        XCTAssertGreaterThanOrEqual(d.dips[0].duration, 1)

        // A 3 °F wobble is not a pull.
        var small = TempDipDetector()
        for i in 0..<100 {
            let f = 500 - (i >= 40 && i < 60 ? 3.0 : 0)
            small.update(time: Double(i) * 0.1, tempF: f)
        }
        XCTAssertTrue(small.dips.isEmpty)

        // Below 350 °F nothing is tracked.
        var cool = TempDipDetector()
        for i in 0..<100 { cool.update(time: Double(i) * 0.1, tempF: 340 - Double(i)) }
        XCTAssertTrue(cool.dips.isEmpty)
    }

    func testQualityGate() {
        let g = SessionQualityGate()
        XCTAssertTrue(g.evaluate(durationSeconds: 20, peakTempF: 450).counted)
        XCTAssertEqual(g.evaluate(durationSeconds: 19.9, peakTempF: 500).reasons, [.tooShort])
        XCTAssertEqual(g.evaluate(durationSeconds: 60, peakTempF: 449).reasons, [.tooCool])
        XCTAssertEqual(g.evaluate(durationSeconds: 5, peakTempF: 300).reasons, [.tooShort, .tooCool])
        XCTAssertFalse(g.evaluate(durationSeconds: .nan, peakTempF: 500).counted)
        XCTAssertTrue(g.evaluate(FaceoffSynth.session(pulls: [])).counted)
        XCTAssertFalse(g.evaluate(FaceoffSynth.session(target: 440, pulls: [])).counted)
        XCTAssertFalse(g.evaluate(FaceoffSynth.session(preheat: 5, hold: 10, pulls: [])).counted)
    }

    func testDeviceStateMapping() {
        XCTAssertEqual(FaceoffHeatState(deviceStateID: 7), .preheat)
        XCTAssertEqual(FaceoffHeatState(deviceStateID: 10), .ready)
        XCTAssertEqual(FaceoffHeatState(deviceStateID: 4), .idle)
        XCTAssertTrue(FaceoffHeatState.fade.isHeating)
        XCTAssertFalse(FaceoffHeatState.safetyPause.isHeating)
        XCTAssertTrue(FaceoffHeatState.safetyPause.isInCycle)
    }
}

final class RipScoreTests: XCTestCase {
    let intent = FaceoffProfileIntent(targetTempF: 500)

    func testDefaultWeightsSumTo100() {
        XCTAssertEqual(ScoringConfig.default.weights.total, 100)
    }

    func testSteadyPullsInWindowScoreHigh() {
        let (_, r) = FaceoffSynth.runRound(FaceoffSynth.session(pulls: FaceoffSynth.goodPulls), intent: intent)
        XCTAssertEqual(r.pulls.count, 3)
        XCTAssertEqual(r.puffCount, 3)
        XCTAssertEqual(r.breakdown.hardPullCount, 0)
        XCTAssertGreaterThan(r.breakdown.fractions.smoothness, 0.9)
        XCTAssertGreaterThan(r.breakdown.fractions.consistency, 0.9)
        XCTAssertGreaterThan(r.breakdown.fractions.timing, 0.95)
        XCTAssertGreaterThan(r.breakdown.total, 80)
        XCTAssertLessThanOrEqual(r.breakdown.total, 100)
        XCTAssertTrue(r.gate.counted)
        XCTAssertEqual(r.tempDips.count, 3)
        XCTAssertEqual(r.dipAgreement, 1)
        XCTAssertEqual(r.drawPeaks.count, FaceoffSynth.priorPeaks.count + 3)
    }

    func testNoPullsScoresZero() {
        let (_, r) = FaceoffSynth.runRound(FaceoffSynth.session(pulls: []), intent: intent)
        XCTAssertEqual(r.breakdown.total, 0)
    }

    func testSpikyPullsLoseSmoothness() {
        let spiky = FaceoffSynth.goodPulls.map { FaceoffSynth.Pull(start: $0.start, duration: $0.duration, wobble: 0.05) }
        let (_, good) = FaceoffSynth.runRound(FaceoffSynth.session(pulls: FaceoffSynth.goodPulls), intent: intent)
        let (_, bad) = FaceoffSynth.runRound(FaceoffSynth.session(pulls: spiky), intent: intent)
        XCTAssertLessThan(bad.breakdown.smoothness, good.breakdown.smoothness - 5)
        XCTAssertLessThan(bad.breakdown.total, good.breakdown.total)
    }

    func testDrawingHarderNeverScoresMore() {
        // Same timing, much harder pulls → control penalty, never a bonus.
        let hard = FaceoffSynth.goodPulls.map { FaceoffSynth.Pull(start: $0.start, duration: $0.duration, amplitude: 0.24) }
        let (_, good) = FaceoffSynth.runRound(FaceoffSynth.session(pulls: FaceoffSynth.goodPulls), intent: intent)
        let (_, h) = FaceoffSynth.runRound(FaceoffSynth.session(pulls: hard), intent: intent)
        XCTAssertGreaterThan(h.breakdown.hardPullCount, 0)
        XCTAssertGreaterThan(h.breakdown.controlPenalty, 0)
        XCTAssertLessThan(h.breakdown.total, good.breakdown.total)
        XCTAssertFalse(h.hardPulls.isEmpty)
        XCTAssertGreaterThanOrEqual(h.hardPulls[0].duration, 0.6)
    }

    func testPullingBeforeReadyHurtsTiming() {
        let early = [FaceoffSynth.Pull(start: 5, duration: 5), FaceoffSynth.Pull(start: 12, duration: 5)]
        let (_, r) = FaceoffSynth.runRound(FaceoffSynth.session(pulls: early), intent: intent)
        XCTAssertLessThan(r.breakdown.fractions.timing, 0.1)
    }

    func testLatePullLosesSomeTiming() {
        let late = [FaceoffSynth.Pull(start: 55, duration: 4)]
        let (_, r) = FaceoffSynth.runRound(FaceoffSynth.session(hold: 45, pulls: late), intent: intent)
        XCTAssertLessThan(r.breakdown.fractions.timing, 0.9)
        XCTAssertGreaterThanOrEqual(r.breakdown.fractions.timing, 0.5)
    }

    func testDrawingIntoCooldownHurtsEfficiency() {
        let overrun = [FaceoffSynth.Pull(start: 25, duration: 4), FaceoffSynth.Pull(start: 58, duration: 5)]
        let (_, r) = FaceoffSynth.runRound(FaceoffSynth.session(hold: 40, pulls: overrun), intent: intent)
        XCTAssertLessThan(r.breakdown.fractions.efficiency, 0.9)
    }

    func testTemperatureAdherenceFollowsProfileIntentNotHeat() {
        let s = FaceoffSynth.session(target: 480, pulls: FaceoffSynth.goodPulls)
        let (_, onTarget) = FaceoffSynth.runRound(s, intent: FaceoffProfileIntent(targetTempF: 480))
        // Scoring the same cycle against a hotter intent is worse: hotter is not better.
        let (_, wrongIntent) = FaceoffSynth.runRound(s, intent: FaceoffProfileIntent(targetTempF: 560, readyTempF: 470))
        XCTAssertGreaterThan(onTarget.breakdown.fractions.temperatureAdherence, 0.9)
        XCTAssertLessThan(wrongIntent.breakdown.fractions.temperatureAdherence, 0.1)
    }

    func testHeatDifficultyFactorIsBoundedAndOnlyTouchesAdherence() {
        let h = HeatDifficultyConfig()
        XCTAssertEqual(h.factor(targetF: 500), 1)
        XCTAssertEqual(h.factor(targetF: 2000), h.maxFactor)
        XCTAssertEqual(h.factor(targetF: -100), h.minFactor)
        XCTAssertEqual(h.factor(targetF: .nan), 1)
        let f = ComponentFractions(timing: 0.8, smoothness: 0.8, consistency: 0.8, temperatureAdherence: 0.8, efficiency: 0.8)
        let a = RipBreakdown.make(fractions: f, hardPulls: 0, heatFactor: 1)
        let b = RipBreakdown.make(fractions: f, hardPulls: 0, heatFactor: 1.05)
        XCTAssertEqual(a.smoothness, b.smoothness)
        XCTAssertEqual(b.temperatureAdherence, a.temperatureAdherence * 1.05, accuracy: 1e-9)
        let maxed = RipBreakdown.make(fractions: ComponentFractions(timing: 1, smoothness: 1, consistency: 1,
                                                                    temperatureAdherence: 1, efficiency: 1),
                                      hardPulls: 0, heatFactor: 1.06)
        XCTAssertEqual(maxed.total, 100, accuracy: 1e-9)
    }

    func testBreakdownClampsAndPenaltyCaps() {
        let f = ComponentFractions(timing: 2, smoothness: -1, consistency: .nan, temperatureAdherence: 0.5, efficiency: 1)
        let b = RipBreakdown.make(fractions: f, hardPulls: 99)
        XCTAssertEqual(b.timing, 25)
        XCTAssertEqual(b.smoothness, 0)
        XCTAssertEqual(b.consistency, 0)
        XCTAssertEqual(b.controlPenalty, 20)
        XCTAssertEqual(b.total, 25 + 10 + 10 - 20, accuracy: 1e-9)
        XCTAssertEqual(RipBreakdown.make(fractions: .zero, hardPulls: 3).total, 0)
    }

    func testModeScores() {
        let f = ComponentFractions(timing: 1, smoothness: 0.5, consistency: 1, temperatureAdherence: 1, efficiency: 0)
        let b = RipBreakdown.make(fractions: f, hardPulls: 1)
        XCTAssertEqual(b.modeScore(.quick), b.total)
        XCTAssertEqual(b.modeScore(.steadyHand), 50 - 10, accuracy: 1e-9)
        XCTAssertEqual(b.modeScore(.precision), 100 - 5, accuracy: 1e-9)
    }

    func testScoringConfigJSONRoundTripAndCustomWeights() throws {
        let data = try ScoringConfig.default.encodedJSON()
        XCTAssertEqual(try ScoringConfig.load(from: data), .default)

        var custom = ScoringConfig.default
        custom.weights = ScoringWeights(timing: 0, smoothness: 100, consistency: 0, temperatureAdherence: 0, efficiency: 0)
        let reloaded = try ScoringConfig.load(from: custom.encodedJSON())
        let f = ComponentFractions(timing: 1, smoothness: 0.5, consistency: 1, temperatureAdherence: 1, efficiency: 1)
        XCTAssertEqual(RipBreakdown.make(fractions: f, hardPulls: 0, config: reloaded).total, 50, accuracy: 1e-9)
        // Weights that don't sum to 100 are rescaled.
        custom.weights = ScoringWeights(timing: 1, smoothness: 1, consistency: 0, temperatureAdherence: 0, efficiency: 0)
        XCTAssertEqual(RipBreakdown.make(fractions: f, hardPulls: 0, config: custom).total, 75, accuracy: 1e-9)
        XCTAssertThrowsError(try ScoringConfig.load(from: Data("{}".utf8)))
    }
}

final class FaceoffRoundEngineTests: XCTestCase {
    let intent = FaceoffProfileIntent(targetTempF: 500)

    func testPhasesAndReadyWindow() {
        var e = FaceoffRoundEngine(intent: intent)
        XCTAssertEqual(e.phase, .waitingForHeat)
        XCTAssertTrue(e.ingest(FaceoffSample(time: 0, tempF: 80, drawRaw: 0, state: .idle)).isEmpty)
        XCTAssertEqual(e.phase, .waitingForHeat)
        for s in FaceoffSynth.session(pulls: FaceoffSynth.goodPulls) { e.ingest(s) }
        XCTAssertEqual(e.phase, .finished)
        // Ramp 80→500 over 20 s crosses 490 at ≈19.5 s.
        XCTAssertEqual(e.windowOpenedAt ?? 0, 19.5, accuracy: 0.11)
        XCTAssertEqual(e.cycleEndedAt ?? 0, 60.1, accuracy: 0.11)
        XCTAssertEqual(e.roundClock, 60.1 - 19.5, accuracy: 0.25)
    }

    func testRoundClockPausesDuringSafetyPause() {
        let samples = FaceoffSynth.session(pulls: FaceoffSynth.goodPulls, pause: (30, 40))
        var e = FaceoffRoundEngine(intent: intent)
        var events: [FaceoffRoundEvent] = []
        for s in samples { events += e.ingest(s) }
        XCTAssertTrue(events.contains(.paused(at: 30)))
        XCTAssertTrue(events.contains(.resumed(at: 40)))
        XCTAssertEqual(e.pausedSeconds, 10, accuracy: 0.11)
        XCTAssertEqual(e.roundClock, 60.1 - 19.5 - 10, accuracy: 0.25)
    }

    func testPreheatCapOpensWindow() {
        var e = FaceoffRoundEngine(intent: intent, preheatCapSeconds: 10)
        var events: [FaceoffRoundEvent] = []
        for i in 0...150 {
            events += e.ingest(FaceoffSample(time: Double(i) * 0.1, tempF: 300, drawRaw: 0, state: .preheat))
        }
        XCTAssertTrue(events.contains(.windowOpened(at: 10, capped: true)) || e.windowOpenedAt.map { abs($0 - 10) < 0.11 } == true)
        XCTAssertEqual(e.phase, .live)
    }

    func testAbortedPreheatFinishesWithZero() {
        var e = FaceoffRoundEngine(intent: intent, tailSeconds: 0)
        e.ingest(FaceoffSample(time: 0, tempF: 100, drawRaw: 0, state: .preheat))
        e.ingest(FaceoffSample(time: 1, tempF: 120, drawRaw: 0, state: .idle))
        XCTAssertEqual(e.phase, .finished)
        XCTAssertNil(e.windowOpenedAt)
        XCTAssertEqual(e.report().breakdown.total, 0)
    }

    func testIgnoresOutOfOrderAndStopsAfterFinish() {
        var e = FaceoffRoundEngine(intent: intent, tailSeconds: 0)
        e.ingest(FaceoffSample(time: 5, tempF: 495, drawRaw: 0, state: .active))
        XCTAssertTrue(e.ingest(FaceoffSample(time: 4, tempF: 495, drawRaw: 0, state: .active)).isEmpty)
        e.ingest(FaceoffSample(time: 6, tempF: 400, drawRaw: 0, state: .cooldown))
        XCTAssertEqual(e.phase, .finished)
        XCTAssertTrue(e.ingest(FaceoffSample(time: 7, tempF: 495, drawRaw: 0, state: .active)).isEmpty)
        XCTAssertEqual(e.samples.count, 2)
    }

    func testNewCycleDuringTailEndsRound() {
        var e = FaceoffRoundEngine(intent: intent, tailSeconds: 5)
        e.ingest(FaceoffSample(time: 0, tempF: 495, drawRaw: 0, state: .active))
        e.ingest(FaceoffSample(time: 30, tempF: 495, drawRaw: 0, state: .active))
        e.ingest(FaceoffSample(time: 31, tempF: 480, drawRaw: 0, state: .cooldown))
        XCTAssertEqual(e.phase, .cycleEnded)
        e.ingest(FaceoffSample(time: 32, tempF: 300, drawRaw: 0, state: .preheat))
        XCTAssertEqual(e.phase, .finished)
        XCTAssertEqual(e.samples.count, 3)
    }
}
