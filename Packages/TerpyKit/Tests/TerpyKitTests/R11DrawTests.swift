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
        for v in [1.0, 1.0, 1.0, 1.0, 1.0, 0.9, 0.8, 0.5, 0.3, 0.0] {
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
        let out = meter.update(raw: 0, time: t)
        XCTAssertTrue(out.pullEnded)
        XCTAssertFalse(out.counted)
        XCTAssertEqual(meter.puffs, 0)
    }

    func testFrozenReadingDoesNotBecomeAnEternalPull() {
        var meter = InhaleMeter()
        var t = 0.0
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
        _ = meter.update(raw: 1.0, time: t)
        for _ in 0..<6 { t += 0.18; _ = meter.update(raw: 1.0, time: t) }
        // End the pull, then the sensor's 5 s fade is not a 5 s draw.
        _ = meter.update(raw: 0.0, time: t + 0.18)
        let after = meter.update(raw: 0.4, time: t + 1.0)
        XCTAssertLessThan(after.level, 0.2)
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

    func testAdaptiveModeIsStillTheDefault() {
        var rec = CycleRecorder()
        XCTAssertEqual(rec.drawSensorMode, .adaptive)
        XCTAssertEqual(InhaleMeter().puffs, 0)
    }
}
