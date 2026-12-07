import XCTest
@testable import TerpyKit

/// R11: the Proxy's `led/dif` is a pinned 0-1 inhale reading, not a proportional airflow value.
/// These pin the direct detector and the recorder's fast-draw path.
final class R11DrawTests: XCTestCase {

    // MARK: - InhaleMeter

    func testIdleWobbleNeverStartsAPull() {
        var meter = InhaleMeter()
        var t = 0.0
        // The recording shows idle wobble up to ~0.4. None of it is a pull.
        for i in 0..<300 {
            let v = [0.0, 0.2, 0.4, 0.1][i % 4]
            let out = meter.update(raw: v, time: t)
            XCTAssertFalse(out.pullStarted, "wobble \(v) at \(t) must not start a pull")
            t += 0.18
        }
        XCTAssertEqual(meter.puffs, 0)
        XCTAssertEqual(meter.level, 0, accuracy: 1e-9)
        XCTAssertFalse(meter.inPull)
    }

    func testPinStartsAndEndsAPullWithOnePuff() {
        var meter = InhaleMeter()
        var t = 0.0
        _ = meter.update(raw: 0, time: t); t += 0.18
        var started = false
        // Sensor pins ~0.4 s after the pull starts.
        for v in [0.95, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0] {
            let out = meter.update(raw: v, time: t)
            if out.pullStarted { started = true }
            t += 0.18
        }
        XCTAssertTrue(started)
        XCTAssertTrue(meter.inPull)
        XCTAssertEqual(meter.level, 1, accuracy: 1e-9)
        XCTAssertGreaterThan(meter.seconds, 0)

        // The sensor holds at 1.0 for ~0.9 s after the pull, then fades over ~5 s.
        var ended = false
        for v in [1.0, 1.0, 1.0, 1.0, 1.0, 0.9, 0.8, 0.5, 0.3, 0.0, 0.0, 0.0, 0.0] {
            let out = meter.update(raw: v, time: t)
            t += 0.18
            if out.pullEnded { ended = true; break }
        }
        XCTAssertTrue(ended)
        XCTAssertFalse(meter.inPull)
        XCTAssertEqual(meter.puffs, 1)
        XCTAssertGreaterThanOrEqual(meter.lastPullS, InhaleMeter.Config().minPullS)
    }

    func testShortBlipDoesNotCount() {
        var meter = InhaleMeter()
        var t = 0.0
        _ = meter.update(raw: 0, time: t); t += 0.18
        // One 0.18 s sample at 1.0 is a blip, not a hit.
        _ = meter.update(raw: 1.0, time: t); t += 0.18
        var ended = false
        for _ in 0..<6 {
            let out = meter.update(raw: 0, time: t)
            t += 0.18
            if out.pullEnded { ended = true }
        }
        XCTAssertTrue(ended)
        XCTAssertEqual(meter.puffs, 0)
    }

    func testFrozenReadingDoesNotBecomeAnEternalPull() {
        var meter = InhaleMeter()
        var t = 0.0
        _ = meter.update(raw: 0, time: t); t += 0.18
        _ = meter.update(raw: 1.0, time: t)
        XCTAssertTrue(meter.inPull)
        // Dynamic inhale turns off: the device freezes dif. End the pull, don't count it forever.
        let out = meter.update(raw: 1.0, time: t + 40, live: false)
        XCTAssertTrue(out.pullEnded)
        XCTAssertFalse(meter.inPull)
        XCTAssertEqual(meter.level, 0, accuracy: 1e-9)
    }

    func testReleaseDropsTheBarInsteadOfShowingTheFade() {
        var meter = InhaleMeter()
        var t = 0.0
        _ = meter.update(raw: 0, time: t); t += 0.18
        _ = meter.update(raw: 1.0, time: t)
        for _ in 0..<6 { t += 0.18; _ = meter.update(raw: 1.0, time: t) }
        // End the pull, then the sensor's 5 s fade is not a 5 s draw.
        _ = meter.update(raw: 0.0, time: t + 0.18)
        let after = meter.update(raw: 0.4, time: t + 1.0)
        XCTAssertLessThan(after.level, 0.2)
    }

    func testPreheatLeftoverDoesNotBecomeAPull() {
        var meter = InhaleMeter()
        var t = 0.0
        // Preheat: the reading is not live, even if the sensor happens to sit high.
        for _ in 0..<40 {
            _ = meter.update(raw: 1.0, time: t, live: false)
            t += 0.18
        }
        // Ready starts with the sensor still holding the preheat value. It must not count.
        for _ in 0..<12 {
            let out = meter.update(raw: 1.0, time: t)
            XCTAssertFalse(out.pullStarted)
            t += 0.18
        }
        XCTAssertFalse(meter.inPull)
        XCTAssertEqual(meter.puffs, 0)
        // The first quiet live reading arms timing; the next real pull counts.
        _ = meter.update(raw: 0.3, time: t); t += 0.18
        for _ in 0..<8 { _ = meter.update(raw: 1.0, time: t); t += 0.18 }
        for _ in 0..<10 { _ = meter.update(raw: 0.0, time: t); t += 0.18 }
        XCTAssertEqual(meter.puffs, 1)
    }

    func testSoftPullAtHalfScaleCounts() {
        var meter = InhaleMeter()
        var t = 0.0
        // A device whose pull only reaches 0.55. The old 0.90 start missed every one of these.
        for _ in 0..<10 { _ = meter.update(raw: 0.05, time: t); t += 0.18 }
        var started = false
        for _ in 0..<8 {
            let out = meter.update(raw: 0.55, time: t)
            if out.pullStarted { started = true }
            t += 0.18
        }
        XCTAssertTrue(started, "a soft pull above the quiet floor must start")
        for _ in 0..<12 { _ = meter.update(raw: 0.05, time: t); t += 0.18 }
        XCTAssertEqual(meter.puffs, 1)
    }

    func testSoftPullAboveAHighRestingFloorCounts() {
        var meter = InhaleMeter()
        var t = 0.0
        // This device rests at 0.6, so a fixed start would either miss the pull or fire on idle.
        for _ in 0..<12 { _ = meter.update(raw: 0.6, time: t); t += 0.18 }
        var started = false
        for _ in 0..<10 {
            let out = meter.update(raw: 0.75, time: t)
            if out.pullStarted { started = true }
            t += 0.18
        }
        XCTAssertTrue(started, "a 0.15 rise above a high resting floor must start")
        for _ in 0..<12 { _ = meter.update(raw: 0.6, time: t); t += 0.18 }
        XCTAssertEqual(meter.puffs, 1)
    }

    func testSustainedHighAtCycleStartIsNotA30sHit() {
        var meter = InhaleMeter()
        var t = 0.0
        // Ready arrives with the sensor held high for 27 s. It is the floor, not a pull.
        for _ in 0..<150 {
            let out = meter.update(raw: 1.0, time: t)
            XCTAssertFalse(out.pullStarted, "a held high reading must never start a hit")
            t += 0.18
        }
        XCTAssertFalse(meter.inPull)
        XCTAssertEqual(meter.puffs, 0)
        // Once it fades, a real pull counts normally.
        for _ in 0..<20 { _ = meter.update(raw: 0.3, time: t); t += 0.18 }
        for _ in 0..<8 { _ = meter.update(raw: 0.8, time: t); t += 0.18 }
        for _ in 0..<12 { _ = meter.update(raw: 0.3, time: t); t += 0.18 }
        XCTAssertEqual(meter.puffs, 1)
    }

    func testShortDipInsideAPullIsMerged() {
        var meter = InhaleMeter()
        var t = 0.0
        _ = meter.update(raw: 0, time: t); t += 0.18
        // Two seconds of a real pull.
        for _ in 0..<11 { _ = meter.update(raw: 1.0, time: t); t += 0.18 }
        // A 0.36 s sensor dip below the end level, then the same pull continues.
        _ = meter.update(raw: 0.3, time: t); t += 0.18
        _ = meter.update(raw: 0.3, time: t); t += 0.18
        for _ in 0..<8 { _ = meter.update(raw: 1.0, time: t); t += 0.18 }
        // Release and wait out the merge gap.
        for _ in 0..<10 { _ = meter.update(raw: 0.0, time: t); t += 0.18 }
        XCTAssertEqual(meter.puffs, 1, "a short dip must not split one rip into two")
        XCTAssertGreaterThan(meter.lastPullS, 2.5)
    }

    // MARK: - R12: faster sampling, release detection, hit time

    func testOneNoisySampleNeverCounts() {
        var meter = InhaleMeter()
        var t = 0.0
        _ = meter.update(raw: 0, time: t); t += 0.06
        // A single sample at the pin, then straight back to rest. It must not confirm.
        _ = meter.update(raw: 1.0, time: t); t += 0.06
        var ended = false
        for _ in 0..<20 {
            let out = meter.update(raw: 0, time: t); t += 0.06
            if out.pullEnded { ended = true }
        }
        XCTAssertTrue(ended)
        XCTAssertEqual(meter.puffs, 0, "one noisy sample is not a hit")
    }

    func testTwoSipsAfterAFullReleaseCountTwice() {
        var meter = InhaleMeter()
        var t = 0.0
        _ = meter.update(raw: 0, time: t); t += 0.06
        for _ in 0..<15 { _ = meter.update(raw: 1.0, time: t); t += 0.06 }   // 0.9 s
        for _ in 0..<5 { _ = meter.update(raw: 0.0, time: t); t += 0.06 }    // full release
        for _ in 0..<15 { _ = meter.update(raw: 1.0, time: t); t += 0.06 }
        for _ in 0..<10 { _ = meter.update(raw: 0.0, time: t); t += 0.06 }
        XCTAssertEqual(meter.puffs, 2, "a release to rest ends the first sip, not merges it")
        XCTAssertEqual(meter.discardedPulls, 0)
    }

    func testHitTimeExcludesThePostPullHoldAndFade() {
        var meter = InhaleMeter()
        var t = 0.0
        _ = meter.update(raw: 0, time: t); t += 0.06
        // Detect a pin, then the sensor holds, then falls: the hit is the pull, not the tail.
        for _ in 0..<25 { _ = meter.update(raw: 1.0, time: t); t += 0.06 }    // 1.5 s high
        for _ in 0..<30 { _ = meter.update(raw: 0.9, time: t); t += 0.06 }    // hold
        for _ in 0..<40 { _ = meter.update(raw: 0.5, time: t); t += 0.06 }    // fade
        for _ in 0..<20 { _ = meter.update(raw: 0.0, time: t); t += 0.06 }
        XCTAssertEqual(meter.puffs, 1)
        XCTAssertEqual(meter.lastPullS, 1.15, accuracy: 0.2,
                       "1.5 s at the pin minus the 0.9 s hold plus the 0.55 s lead gives ~1.15 s")
        XCTAssertLessThan(meter.lastPullS, 2.0, "the 5 s fade must never be part of the hit")
    }

    func testPinnedSensorIsDiscardedInsteadOfRecorded() {
        var meter = InhaleMeter()
        var t = 0.0
        _ = meter.update(raw: 0, time: t); t += 0.06
        var abandoned = false
        var ended = false
        for _ in 0..<600 {                       // 36 s pinned
            let out = meter.update(raw: 1.0, time: t); t += 0.06
            if out.abandoned { abandoned = true }
            if out.pullEnded { ended = true; break }
        }
        XCTAssertTrue(ended)
        XCTAssertTrue(abandoned)
        XCTAssertEqual(meter.puffs, 0, "a pinned sensor is not a 30 s hit")
        XCTAssertEqual(meter.discardedPulls, 1)
    }

    func testPauseDuringPullDoesNotArmAPhantomPull() {
        var meter = InhaleMeter()
        var t = 0.0
        for _ in 0..<5 { _ = meter.update(raw: 0.1, time: t); t += 0.06 }   // quiet floor
        for _ in 0..<20 { _ = meter.update(raw: 1.0, time: t); t += 0.06 }  // ~1.2 s pull
        XCTAssertTrue(meter.inPull)
        for _ in 0..<3 { _ = meter.update(raw: 0, time: t, live: false); t += 0.06 }  // sensor pauses
        XCTAssertFalse(meter.inPull)
        XCTAssertEqual(meter.puffs, 1, "the pull before the pause still counts")
        // The first live sample after the pause is a held-high value. It becomes the new floor,
        // not a rising edge.
        for _ in 0..<6 { _ = meter.update(raw: 0.8, time: t); t += 0.06 }
        XCTAssertFalse(meter.inPull, "a held value after a pause must not start a phantom pull")
        XCTAssertEqual(meter.puffs, 1)
    }

    func testFaceoffDirectSegmentDropsThePostPullHold() {
        // The sensor pins high for the real rip plus its ~0.9 s hold. A 0.95 s segment is a
        // 0.6 s rip after the same correction the Dab meter uses.
        var samples: [FaceoffSample] = []
        var t = 0.0
        for _ in 0..<5 {
            samples.append(FaceoffSample(time: t, tempF: 505, drawRaw: 0, state: .active,
                                         drawLevel: 0, drawPulling: false))
            t += 0.19
        }
        for _ in 0..<5 {
            samples.append(FaceoffSample(time: t, tempF: 505, drawRaw: 1, state: .active,
                                         drawLevel: 1, drawPulling: true))
            t += 0.19
        }
        for _ in 0..<5 {
            samples.append(FaceoffSample(time: t, tempF: 505, drawRaw: 0, state: .active,
                                         drawLevel: 0, drawPulling: false))
            t += 0.19
        }
        let report = RipScorer().score(samples, intent: FaceoffProfileIntent(targetTempF: 505),
                                       windowOpen: 0)
        XCTAssertEqual(report.pulls.count, 1)
        let pull = try? XCTUnwrap(report.pulls.first)
        if let pull {
            XCTAssertEqual(pull.end - pull.start, 0.6, accuracy: 0.12,
                           "the hold must not inflate the scored pull")
        }
    }

    // MARK: - CycleRecorder

    private let profile = RecordedCycle.ProfileSnapshot(slot: 1, name: "Test", tempF: 540, timeS: 20)
    private var context: CycleContext {
        CycleContext(profile: profile, now: Date(timeIntervalSince1970: 1_000), batteryPct: 80, isDemo: true)
    }

    func testDirectModeCountsOneRealPullAndIgnoresWobble() {
        var rec = CycleRecorder()
        rec.setDrawSensorMode(.direct01)
        _ = rec.ingest(TelemetrySample(time: 0, tempC: 280, targetC: 282, draw: 0),
                       events: [.cycleStarted(at: 0), .reachedTemperature(at: 0, tempC: 280)],
                       context: context)
        var t = 0.2
        // Idle wobble first: no draws.
        for v in [0.0, 0.2, 0.4, 0.1, 0.3] {
            _ = rec.ingest(TelemetrySample(time: t, tempC: 280, draw: v), events: [], context: context)
            t += 0.2
        }
        XCTAssertEqual(rec.liveDrawCount, 0)
        // A real pull at Ready.
        for _ in 0..<10 {
            _ = rec.ingest(TelemetrySample(time: t, tempC: 280, draw: 1.0), events: [], context: context)
            t += 0.2
        }
        XCTAssertTrue(rec.isDrawing)
        XCTAssertEqual(rec.lastDrawLevel, 1, accuracy: 1e-9)
        // Release and let the detector end the pull.
        for _ in 0..<10 {
            _ = rec.ingest(TelemetrySample(time: t, tempC: 280, draw: 0.0), events: [], context: context)
            t += 0.2
        }
        XCTAssertEqual(rec.liveDrawCount, 1)
        XCTAssertFalse(rec.isDrawing)
    }

    func testFastDrawFeedsTheRecorderWithoutAFullPoll() {
        var rec = CycleRecorder()
        rec.setDrawSensorMode(.direct01)
        _ = rec.ingest(TelemetrySample(time: 0, tempC: 280, targetC: 282, draw: 0),
                       events: [.cycleStarted(at: 0)], context: context)
        var t = 0.1
        for _ in 0..<10 {
            _ = rec.ingestDraw(raw: 1.0, time: t)
            t += 0.15
        }
        XCTAssertTrue(rec.isDrawing)
        for _ in 0..<10 {
            _ = rec.ingestDraw(raw: 0.0, time: t)
            t += 0.15
        }
        XCTAssertEqual(rec.liveDrawCount, 1)
        XCTAssertFalse(rec.isDrawing)
    }

    func testFastDrawStartingHighDoesNotBecomeAHit() {
        var rec = CycleRecorder()
        rec.setDrawSensorMode(.direct01)
        _ = rec.ingest(TelemetrySample(time: 0, tempC: 280, targetC: 282, draw: 0),
                       events: [.cycleStarted(at: 0)], context: context)
        var t = 0.1
        // Heat-up: the app reports the reading as not live, even when the sensor is high.
        for _ in 0..<100 {
            _ = rec.ingestDraw(raw: 1.0, time: t, live: false)
            t += 0.15
        }
        _ = rec.ingest(TelemetrySample(time: t, tempC: 282, draw: nil),
                       events: [.reachedTemperature(at: t, tempC: 282)], context: context)
        // Ready arrives with the sensor still held high for 3 s. It is the floor, not a hit.
        for _ in 0..<20 {
            _ = rec.ingestDraw(raw: 1.0, time: t, live: true)
            t += 0.15
        }
        XCTAssertFalse(rec.isDrawing)
        XCTAssertEqual(rec.liveDrawCount, 0)
        // It fades; then one real pull is counted.
        for _ in 0..<10 { _ = rec.ingestDraw(raw: 0.3, time: t, live: true); t += 0.15 }
        for _ in 0..<8 { _ = rec.ingestDraw(raw: 0.9, time: t, live: true); t += 0.15 }
        for _ in 0..<12 { _ = rec.ingestDraw(raw: 0.3, time: t, live: true); t += 0.15 }
        XCTAssertEqual(rec.liveDrawCount, 1)
        XCTAssertFalse(rec.isDrawing)
    }

    func testAdaptiveModeIsStillTheDefault() {
        var rec = CycleRecorder()
        XCTAssertEqual(rec.drawSensorMode, .adaptive)
        XCTAssertEqual(InhaleMeter().puffs, 0)
    }

    // MARK: - Faceoff scoring on the direct signal

    private func directSamples(pulls: Int) -> [FaceoffSample] {
        var samples: [FaceoffSample] = []
        var t = 0.0
        func add(_ pulling: Bool) {
            samples.append(FaceoffSample(time: t, tempF: 505, drawRaw: pulling ? 1 : 0,
                                         state: .active,
                                         drawLevel: pulling ? 1 : 0,
                                         drawPulling: pulling))
            t += 0.2
        }
        for _ in 0..<5 { add(false) }
        for _ in 0..<pulls {
            for _ in 0..<5 { add(true) }
            for _ in 0..<5 { add(false) }
        }
        return samples
    }

    func testFaceoffDirectLevelScoresPullsWithoutMaxStrengthPenalty() {
        let samples = directSamples(pulls: 2)
        let intent = FaceoffProfileIntent(targetTempF: 505)
        let report = RipScorer().score(samples, intent: intent, windowOpen: 0)
        XCTAssertEqual(report.pulls.count, 2, "every real pull must register")
        XCTAssertEqual(report.puffCount, 2)
        XCTAssertTrue(report.hardPulls.isEmpty, "a binary sensor must not flag every pull as too hard")
        XCTAssertEqual(report.drawPeaks, [], "the adaptive peak history is not used in direct mode")
        XCTAssertGreaterThan(report.breakdown.timing, 0)
    }

    func testFaceoffDirectPullsBeforeTheWindowAreIgnored() {
        var samples: [FaceoffSample] = []
        var t = 0.0
        // A preheat artifact looks like a pull before the scored window opens at t = 4.
        for _ in 0..<10 {
            samples.append(FaceoffSample(time: t, tempF: 400, drawRaw: 1, state: .preheat,
                                         drawLevel: 1, drawPulling: true))
            t += 0.2
        }
        for _ in 0..<5 {
            samples.append(FaceoffSample(time: t, tempF: 505, drawRaw: 0, state: .active,
                                         drawLevel: 0, drawPulling: false))
            t += 0.2
        }
        for _ in 0..<5 {
            samples.append(FaceoffSample(time: t, tempF: 505, drawRaw: 1, state: .active,
                                         drawLevel: 1, drawPulling: true))
            t += 0.2
        }
        for _ in 0..<10 {
            samples.append(FaceoffSample(time: t, tempF: 505, drawRaw: 0, state: .active,
                                         drawLevel: 0, drawPulling: false))
            t += 0.2
        }
        let report = RipScorer().score(samples, intent: FaceoffProfileIntent(targetTempF: 505),
                                       windowOpen: 3.0)
        XCTAssertEqual(report.pulls.count, 1, "only the pull after Ready is a round pull")
        XCTAssertEqual(report.puffCount, 1)
    }

    func testFaceoffAdaptiveSamplesStillUseTheNormalizer() {
        // A proportional sensor: a lift above the resting baseline is a pull.
        var samples: [FaceoffSample] = []
        var t = 0.0
        for i in 0..<40 {
            let pulling = (10...16).contains(i) || (28...34).contains(i)
            samples.append(FaceoffSample(time: t, tempF: 505,
                                         drawRaw: pulling ? 0.35 : 0.03, state: .active))
            t += 0.2
        }
        let intent = FaceoffProfileIntent(targetTempF: 505)
        let report = RipScorer(config: .default, priorPeaks: [0.3]).score(samples, intent: intent, windowOpen: 0)
        XCTAssertEqual(report.pulls.count, 2)
    }

    func testFaceoffSampleDecodesWithoutTheDirectFields() throws {
        // Archived rounds and old backups must keep decoding after the optional fields were added.
        let json = #"{"time":1,"tempF":500,"drawRaw":0.1,"state":"active"}"#
        let sample = try JSONDecoder().decode(FaceoffSample.self, from: Data(json.utf8))
        XCTAssertNil(sample.drawLevel)
        XCTAssertNil(sample.drawPulling)
    }
}
