import XCTest
@testable import TerpyKit

/// R6 Group A: F1 hold clock (heat-up is not session time) and F2 unified pull detection.
final class R6HoldClockTests: XCTestCase {

    private func sample(_ t: Double, total: Double? = 20, elapsed: Double? = nil) -> TelemetrySample {
        TelemetrySample(time: t, tempC: 300, targetC: 300, elapsedS: elapsed, totalS: total)
    }

    func testClockIsNilUntilAnchoredThenCountsDown() {
        var c = HoldClock()
        XCTAssertNil(c.remaining(at: 5, total: 20))
        c.start(at: 10)
        XCTAssertEqual(c.remaining(at: 10, total: 20), 20)
        XCTAssertEqual(c.remaining(at: 14.2, total: 20), 16)   // rounds up
        XCTAssertEqual(c.progress(at: 20, total: 20)!, 0.5, accuracy: 1e-9)
        XCTAssertEqual(c.remaining(at: 99, total: 20), 0)
        XCTAssertEqual(c.progress(at: 99, total: 20), 1)
    }

    func testFirstAnchorWinsAndResetClears() {
        var c = HoldClock()
        c.start(at: 10); c.start(at: 50)
        XCTAssertEqual(c.startedAt, 10)
        c.reset()
        XCTAssertNil(c.startedAt)
        c.start(at: .nan)
        XCTAssertNil(c.startedAt)
    }

    func testDurationIsClamped() {
        var c = HoldClock(); c.start(at: 0)
        XCTAssertNil(c.remaining(at: 1, total: 0))
        XCTAssertNil(c.remaining(at: 1, total: .infinity))
        XCTAssertEqual(c.remaining(at: 0, total: 99_999), 1800)
        XCTAssertEqual(c.remaining(at: 0, total: 0.2), 1)
        XCTAssertEqual(c.remaining(at: -5, total: 20), 20)   // time before the anchor never goes negative
    }

    /// The device's `elap` runs from the button press (Q21 worst case): the dial must not use it.
    func testDashboardIgnoresHeatUpEvenWhenDeviceElapsedIncludesIt() {
        var d = DashboardState()
        d.apply(sample(0, elapsed: 0), phase: .preheating, events: [.cycleStarted(at: 0)])
        d.apply(sample(12, elapsed: 12), phase: .preheating, events: [])
        XCTAssertEqual(d.phase, .preheat)
        XCTAssertEqual(d.timeRemainingS, 20, "preheat shows the full hold")
        d.apply(sample(13, elapsed: 13), phase: .active,
                events: [.reachedTemperature(at: 13, tempC: 300)])
        XCTAssertEqual(d.timeRemainingS, 20)
        XCTAssertFalse(d.usesDeviceClock)
        d.apply(sample(18, elapsed: 18), phase: .active, events: [])
        XCTAssertEqual(d.timeRemainingS, 15, "the device clock would have said 2")
        XCTAssertEqual(d.progress, 0.25 + 0.75 * 0.25, accuracy: 1e-9)
        d.apply(sample(40, elapsed: 40), phase: .fading, events: [])
        XCTAssertEqual(d.timeRemainingS, 0)
    }

    func testBoostLengthensTheHoldViaDeviceTotal() {
        var d = DashboardState()
        d.apply(sample(0), phase: .preheating, events: [.cycleStarted(at: 0)])
        d.apply(sample(5), phase: .active, events: [.reachedTemperature(at: 5, tempC: 300)])
        d.apply(sample(10, total: 30), phase: .active, events: [])
        XCTAssertEqual(d.timeRemainingS, 25)
    }

    func testHintIsUsedOnlyWithoutDeviceTotalAndCountsBoosts() {
        var d = DashboardState()
        d.holdDurationHintS = 25
        d.apply(sample(0, total: nil), phase: .preheating, events: [.cycleStarted(at: 0)])
        XCTAssertEqual(d.timeRemainingS, 25)
        d.apply(sample(4, total: nil), phase: .active, events: [.reachedTemperature(at: 4, tempC: 300)])
        d.noteBoostSent()
        d.apply(sample(9, total: nil), phase: .active, events: [])
        XCTAssertEqual(d.timeRemainingS, 30)
    }

    func testJoiningAtTemperatureFallsBackToTheDeviceClock() {
        var d = DashboardState()
        d.apply(sample(100, total: 20, elapsed: 6), phase: .active,
                events: [.cycleStarted(at: 100), .reachedTemperature(at: 100, tempC: 300)])
        XCTAssertTrue(d.joinedMidCycle)
        XCTAssertTrue(d.usesDeviceClock)
        XCTAssertEqual(d.timeRemainingS, 14)
    }

    func testNewCycleResetsTheClock() {
        var d = DashboardState()
        d.apply(sample(0), phase: .preheating, events: [.cycleStarted(at: 0)])
        d.apply(sample(5), phase: .active, events: [.reachedTemperature(at: 5, tempC: 300)])
        d.apply(sample(30, total: 0), phase: .idle, events: [])
        XCTAssertTrue(d.usesDeviceClock)
        d.apply(sample(60), phase: .preheating, events: [.cycleStarted(at: 60)])
        XCTAssertTrue(d.usesDeviceClock)
        d.apply(sample(70), phase: .active, events: [.reachedTemperature(at: 70, tempC: 300)])
        d.apply(sample(75), phase: .active, events: [])
        XCTAssertEqual(d.timeRemainingS, 15)
    }

    func testDisconnectClearsTheClock() {
        var d = DashboardState()
        d.apply(sample(0), phase: .preheating, events: [.cycleStarted(at: 0)])
        d.apply(sample(5), phase: .active, events: [.reachedTemperature(at: 5, tempC: 300)])
        d.markDisconnected()
        XCTAssertTrue(d.usesDeviceClock)
    }

    func testMultiDabSessionCountsOnlyTimeAtTemperature() {
        var m = MultiDabSession()
        m.noteCycleStarted(at: 0)
        XCTAssertEqual(m.holdElapsed(at: 8), 0, "heat-up is not session time")
        m.noteHoldStarted(at: 10)
        m.noteHoldStarted(at: 14)                       // first anchor wins
        XCTAssertEqual(m.holdElapsed(at: 25)!, 15, accuracy: 1e-9)
        m.noteCycleEnded(at: 30, counted: true)
        XCTAssertEqual(m.holdElapsed(at: 500)!, 20, accuracy: 1e-9)
        m.noteCycleStarted(at: 60)
        m.noteHoldStarted(at: 70)
        m.noteCycleEnded(at: 80, counted: true)
        XCTAssertEqual(m.holdElapsed(at: 90)!, 30, accuracy: 1e-9)
        m.end()
        XCTAssertNil(m.holdElapsed(at: 90))
    }

    func testHoldStartWithoutARunningCycleIsIgnored() {
        var m = MultiDabSession()
        m.noteHoldStarted(at: 5)
        XCTAssertNil(m.holdElapsed(at: 6))
    }
}

final class R6PullDetectionTests: XCTestCase {

    /// A weak sensor: rest 0.03, pulls lift only `lift`.
    @discardableResult
    private func run(_ n: inout DrawNormalizer, pulls: Int, lift: Double, startT: Double = 0) -> (levelMax: Double, t: Double) {
        var t = startT
        var maxLevel = 0.0
        for _ in 0..<pulls {
            for _ in 0..<10 { _ = n.update(raw: 0.03, time: t); t += 0.2 }
            for i in 0..<8 {
                let v = 0.03 + lift * (i < 4 ? Double(i + 1) / 4 : Double(8 - i) / 4)
                maxLevel = Swift.max(maxLevel, n.update(raw: v, time: t).level); t += 0.2
            }
        }
        for _ in 0..<10 { _ = n.update(raw: 0.03, time: t); t += 0.2 }
        return (maxLevel, t)
    }

    func testLiveConfigRegistersAWeakFirstPullThatTheOldDefaultMisses() {
        var old = DrawNormalizer()
        var live = DrawNormalizer(config: .live)
        run(&old, pulls: 1, lift: 0.05)
        run(&live, pulls: 1, lift: 0.05)
        XCTAssertEqual(old.peaks.count, 0, "0.05 lift is under the old 0.075 first-pull threshold")
        XCTAssertEqual(live.peaks.count, 1)
    }

    func testLiveSpanAdaptsAfterTheFirstPull() {
        var n = DrawNormalizer(config: .live)
        run(&n, pulls: 1, lift: 0.05)
        XCTAssertLessThan(n.span, 0.10)
        let r = run(&n, pulls: 1, lift: 0.05, startT: 100)
        XCTAssertGreaterThanOrEqual(r.levelMax, 0.6, "a weak pull now reaches a high level")
    }

    func testRestingJitterIsNotAPull() {
        var n = DrawNormalizer(config: .live)
        var t = 0.0
        for i in 0..<200 {
            let jitter = (i % 2 == 0 ? 1 : -1) * 0.004
            _ = n.update(raw: 0.03 + jitter, time: t); t += 0.2
        }
        XCTAssertEqual(n.peaks.count, 0)
        XCTAssertFalse(n.inPull)
    }

    func testSlowLongPullIsNotAbsorbedIntoTheBaseline() {
        var live = DrawNormalizer(config: .live)
        var old = DrawNormalizer()
        var t = 0.0
        for _ in 0..<10 { _ = live.update(raw: 0.03, time: t); _ = old.update(raw: 0.03, time: t); t += 0.2 }
        var liveLast = 0.0, oldLast = 0.0
        for _ in 0..<100 {   // 20 s plateau well above rest
            liveLast = live.update(raw: 0.30, time: t).level
            oldLast = old.update(raw: 0.30, time: t).level
            t += 0.2
        }
        XCTAssertTrue(live.inPull)
        XCTAssertGreaterThanOrEqual(liveLast, oldLast)
        XCTAssertEqual(live.baseline!, 0.03, accuracy: 0.005, "baseline stayed at rest")
    }

    func testDefaultConfigStillBehavesAsBefore() {
        let c = DrawNormalizer.Config()
        XCTAssertEqual(c.defaultSpan, 0.25)
        XCTAssertEqual(c.minPeaksForSpan, 3)
        XCTAssertEqual(c.absoluteMinLift, 0)
        XCTAssertFalse(c.freezeBaselineInPull)
    }

    func testRecorderCountsAWeakPull() {
        var rec = CycleRecorder()
        let ctx = CycleContext(profile: .init(slot: 1, name: "t", tempF: 540, timeS: 20),
                               now: Date(timeIntervalSince1970: 1_000), batteryPct: 80, isDemo: true)
        _ = rec.ingest(TelemetrySample(time: 0, tempC: 280, targetC: 282, draw: 0.03),
                       events: [.cycleStarted(at: 0), .reachedTemperature(at: 0, tempC: 280)], context: ctx)
        var t = 0.2
        for i in 0..<30 {
            let raw: Double
            switch i {
            case 10..<14: raw = 0.03 + 0.05 * Double(i - 9) / 4
            case 14..<18: raw = 0.03 + 0.05 * Double(18 - i) / 4
            default: raw = 0.03
            }
            _ = rec.ingest(TelemetrySample(time: t, tempC: 280, targetC: 282, draw: raw), events: [], context: ctx)
            t += 0.2
        }
        XCTAssertEqual(rec.liveDrawCount, 1)
    }

    func testOneThresholdSetIsShared() {
        XCTAssertEqual(PuffCounter().countAt, PullThresholds.markLevel)
        XCTAssertEqual(PuffCounter().rearmAt, PullThresholds.rearmLevel)
        XCTAssertEqual(CycleRecap.drawFloor, PullThresholds.floorLevel)
        XCTAssertLessThan(PullThresholds.floorLevel, PullThresholds.rearmLevel)
        XCTAssertLessThan(PullThresholds.rearmLevel, PullThresholds.markLevel)
    }

    func testMonitorFlagsAFlatSignalOnlyAfterEnoughEvidence() {
        var m = DrawSignalMonitor()
        for i in 0..<10 { m.record(raw: 0.03, time: Double(i) * 0.2) }
        XCTAssertEqual(m.health, .unknown)
        for i in 10..<40 { m.record(raw: 0.03 + (i % 2 == 0 ? 0.0005 : 0), time: Double(i) * 0.2) }
        XCTAssertEqual(m.health, .flat)
        m.record(raw: 0.2, time: 8.2)
        XCTAssertEqual(m.health, .ok)
    }

    func testMonitorIsBoundedIgnoresBadValuesAndExportsCSV() {
        var m = DrawSignalMonitor()
        m.record(raw: .nan, time: 0); m.record(raw: 1, time: .infinity)
        XCTAssertTrue(m.samples.isEmpty)
        for i in 0..<500 { m.record(raw: Double(i) / 1000, time: Double(i)) }
        XCTAssertEqual(m.samples.count, DrawSignalMonitor.capacity)
        XCTAssertEqual(m.csv.split(separator: "\n").count, DrawSignalMonitor.capacity)
        XCTAssertEqual(m.range!.max, 0.499, accuracy: 1e-9)
        m.reset()
        XCTAssertNil(m.range)
        XCTAssertEqual(m.health, .unknown)
    }
}
