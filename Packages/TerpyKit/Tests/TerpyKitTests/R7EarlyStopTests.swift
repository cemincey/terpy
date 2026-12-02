import XCTest
@testable import TerpyKit

/// R7: early-stop fixes (stale-temperature confirm, link-aware limit, queued stop, stop source,
/// timing capture, link-lost hold).
final class R7EarlyStopTests: XCTestCase {

    private func sample(_ t: Double, _ state: UInt8, _ tempF: Double?, targetF: Double? = nil) -> TelemetrySample {
        var s = TelemetrySample(time: t)
        s.state = OperatingState(raw: state)
        s.tempC = tempF.map(Temperature.fToC)
        s.targetC = targetF.map(Temperature.fToC)
        return s
    }

    // MARK: Cause 2 - stale confirm

    /// Start a cycle on the mock and poll a few ticks so there is a good temperature on record.
    private func heatingRig() async throws -> Rig {
        let rig = try await makeRig()
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        for _ in 0..<5 {
            await rig.mock.advance(by: 0.2); rig.clock.advance(by: 0.2)
            _ = try await rig.session.poll()
        }
        return rig
    }

    /// One-second ticks whose samples carry no temperature (a read that failed in the poll loop),
    /// until the machine raises its stale alarm (the session then runs the confirm) or `maxS` pass.
    private func silentTicks(_ rig: Rig, maxS: Int = 8) async throws -> [HeatEvent] {
        var all: [HeatEvent] = []
        for _ in 0..<maxS {
            await rig.mock.advance(by: 1); rig.clock.advance(by: 1)
            var s = TelemetrySample(time: rig.clock.now)
            s.state = .preheat
            let ev = try await rig.session.ingest(s)
            all += ev
            let d = await rig.session.diagnostics
            if d.staleConfirms > 0 { break }
        }
        return all
    }

    func testStaleAlarmWithGoodConfirmReadDoesNotStop() async throws {
        let rig = try await heatingRig()
        let ev = try await silentTicks(rig)
        XCTAssertFalse(ev.contains(.emergencyStop(.staleTemperature)))
        let modes = await rig.mock.modeHistory
        XCTAssertEqual(modes, [7], "no Stop was sent")
        let d = await rig.session.diagnostics
        XCTAssertEqual(d.staleConfirms, 1)
        XCTAssertEqual(d.staleConfirmsCleared, 1)
        XCTAssertEqual(d.emergencyStops, 0)
    }

    func testStaleAlarmStillStopsWhenConfirmReadFails() async throws {
        let rig = try await heatingRig()
        var f = MockPuffco.Faults(); f.temperatureSilent = true
        await rig.mock.setFaults(f)
        let ev = try await silentTicks(rig)
        XCTAssertTrue(ev.contains(.emergencyStop(.staleTemperature)))
        let modes = await rig.mock.modeHistory
        XCTAssertEqual(modes, [7, 8, 8, 8])
        let d = await rig.session.diagnostics
        XCTAssertEqual(d.staleConfirms, 1)
        XCTAssertEqual(d.staleConfirmsCleared, 0)
        XCTAssertEqual(d.emergencyStops, 1)
    }

    func testConfirmEndsCycleWhenDeviceIsNoLongerHeating() async throws {
        let rig = try await heatingRig()
        await rig.mock.pressButton()   // the device stops itself
        let ev = try await silentTicks(rig)
        XCTAssertFalse(ev.contains(.emergencyStop(.staleTemperature)))
        XCTAssertTrue(ev.contains { if case .cycleEnded = $0 { true } else { false } }, "confirm read reports the end")
        let modes = await rig.mock.modeHistory
        XCTAssertFalse(modes.contains(8), "Terpy sent no Stop")
    }

    func testOverTemperatureAndTargetLimitUnchangedAfterThrottleReset() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 8, 500))
        XCTAssertEqual(m.ingest(sample(1, 8, 600)), [.emergencyStop(.overTemperature)])
        m.resetEmergencyThrottle()
        XCTAssertEqual(m.ingest(sample(1.5, 8, 610)), [.emergencyStop(.overTemperature)])
        var t = HeatStateMachine()
        _ = t.ingest(sample(0, 7, 300))
        XCTAssertEqual(t.ingest(sample(1, 7, 320, targetF: 596)), [.emergencyStop(.targetAboveLimit)])
    }

    func testStaleLimitLongerWhileLinkTroubled() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 7, 300))
        m.setLinkTrouble(true)
        for t in 1...8 { XCTAssertEqual(m.ingest(sample(Double(t), 7, nil)), [], "no stale stop at \(t) s while reads are timing out") }
        XCTAssertEqual(m.ingest(sample(8.2, 7, nil)), [.emergencyStop(.staleTemperature)], "still stops past the longer limit")
        m.setLinkTrouble(false)
        XCTAssertFalse(m.linkTrouble)
    }

    func testSlowTickDoesNotCountAsSilentSensor() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 7, 300))
        // The app slept 30 s (background wake) and the first sample back has no temperature.
        XCTAssertEqual(m.ingest(sample(30, 7, nil)), [], "gap is the wake, not the sensor")
        XCTAssertEqual(m.ingest(sample(33, 7, nil)), [])
        XCTAssertEqual(m.ingest(sample(34.5, 7, nil)), [.emergencyStop(.staleTemperature)], "4 s of real silence after the wake still stops")
    }

    // MARK: Cause 4 - queued stop, stop source

    func testQueuedStopSentWhenSameCycleStillRunning() {
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: 10, deviceIsHeating: true, cycleStartedAfterTap: false, deviceElapsedS: 40), .send)
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: 10, deviceIsHeating: true, cycleStartedAfterTap: false, deviceElapsedS: nil), .send)
    }

    func testQueuedStopDroppedForNewCycle() {
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: 20, deviceIsHeating: true, cycleStartedAfterTap: true, deviceElapsedS: 40), .dropNewCycle)
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: 20, deviceIsHeating: true, cycleStartedAfterTap: false, deviceElapsedS: 4),
                       .dropNewCycle, "device cycle is younger than the tap")
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: 20, deviceIsHeating: true, cycleStartedAfterTap: false, deviceElapsedS: 18),
                       .send, "within slack")
    }

    func testQueuedStopDroppedWhenExpiredOrNotHeating() {
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: 61, deviceIsHeating: true, cycleStartedAfterTap: false, deviceElapsedS: 90), .dropExpired)
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: -1, deviceIsHeating: true, cycleStartedAfterTap: false, deviceElapsedS: nil), .dropExpired)
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: .nan, deviceIsHeating: true, cycleStartedAfterTap: false, deviceElapsedS: nil), .dropExpired)
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: 5, deviceIsHeating: false, cycleStartedAfterTap: false, deviceElapsedS: nil), .dropNotHeating)
        XCTAssertEqual(QueuedStopPolicy.decide(sinceTapS: 5000, deviceIsHeating: true, cycleStartedAfterTap: false, deviceElapsedS: nil, windowS: 9999), .dropExpired,
                       "window is clamped to 300 s")
    }

    private func recorded(source: StopSource?, emergency: Bool = false) -> RecordedCycle? {
        var rec = CycleRecorder()
        let ctx = CycleContext(profile: .init(slot: 0, name: "Low", tempF: 500, timeS: 30), now: Date(timeIntervalSince1970: 1_000), batteryPct: 80, isDemo: false)
        var s = sample(0, 7, 400)
        _ = rec.ingest(s, events: [.cycleStarted(at: 0)], context: ctx)
        if let source { rec.noteTerpyStop(at: 5, source: source) }
        s = sample(6, 5, 300)
        var evs: [HeatEvent] = []
        if emergency { evs.append(.emergencyStop(.staleTemperature)) }
        evs.append(.cycleEnded(CycleSummary(startedAt: 0, endedAt: 6, peakTempC: 220)))
        return rec.ingest(s, events: evs, context: ctx)
    }

    func testStopSourceRecordedWithCycle() {
        for src in StopSource.allCases where src != .safety {
            XCTAssertEqual(recorded(source: src)?.stopSource, src)
            XCTAssertEqual(recorded(source: src)?.endReason, .stoppedFromTerpy)
        }
        XCTAssertNil(recorded(source: nil)?.stopSource, "a cycle nobody stopped has no stop source")
        XCTAssertEqual(recorded(source: .userCard, emergency: true)?.stopSource, .safety, "safety wins")
    }

    func testStopSourceSurvivesCodableAndOldRecordsDecode() throws {
        let r = try XCTUnwrap(recorded(source: .liveActivity))
        let data = try JSONEncoder().encode(r)
        XCTAssertEqual(try JSONDecoder().decode(RecordedCycle.self, from: data).stopSource, .liveActivity)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        obj.removeValue(forKey: "stopSource")
        let old = try JSONSerialization.data(withJSONObject: obj)
        XCTAssertNil(try JSONDecoder().decode(RecordedCycle.self, from: old).stopSource)
    }

    // MARK: Capture

    func testTimingCaptureRecordsOncePerSecondAndExportsCSV() {
        var c = CycleTimingCapture()
        XCTAssertFalse(c.record(at: 0, state: "x", elapsedS: 0, totalS: 30, holdRemainingS: nil, tempC: 20), "not recording yet")
        c.begin(at: 100)
        XCTAssertTrue(c.record(at: 100, state: "preheat", elapsedS: 0.4, totalS: 30, holdRemainingS: nil, tempC: 25))
        XCTAssertFalse(c.record(at: 100.4, state: "preheat", elapsedS: 0.8, totalS: 30, holdRemainingS: nil, tempC: 26))
        XCTAssertTrue(c.record(at: 101.2, state: "active", elapsedS: 20, totalS: 30, holdRemainingS: 30, tempC: 260))
        XCTAssertEqual(c.rows.count, 2)
        XCTAssertEqual(c.rows[1].deviceRemainingS, 10)
        let lines = c.csv.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines[0], CycleTimingCapture.header)
        XCTAssertEqual(lines.count, 3)
        XCTAssertTrue(lines[2].hasPrefix("1.2,active,20.0,30.0,10.0,30,"))
        c.stop()
        XCTAssertFalse(c.record(at: 200, state: "x", elapsedS: nil, totalS: nil, holdRemainingS: nil, tempC: nil))
    }

    func testTimingCaptureClampsRowsAndRejectsNonFinite() {
        var c = CycleTimingCapture()
        c.begin(at: 0)
        for i in 0..<(CycleTimingCapture.maxRows + 50) { c.record(at: Double(i) * 1.1, state: "a", elapsedS: nil, totalS: nil, holdRemainingS: nil, tempC: nil) }
        XCTAssertEqual(c.rows.count, CycleTimingCapture.maxRows)
        var d = CycleTimingCapture()
        d.begin(at: 0)
        d.record(at: 1, state: "a", elapsedS: .infinity, totalS: .nan, holdRemainingS: nil, tempC: .nan)
        XCTAssertNil(d.rows[0].deviceElapsedS); XCTAssertNil(d.rows[0].tempF)
        var bad = CycleTimingCapture(); bad.begin(at: .nan)
        XCTAssertFalse(bad.recording)
    }

    func testTimingDisagreementThreshold() {
        XCTAssertEqual(TimingDisagreement.deviceRemainingS(elapsedS: 12.2, totalS: 30), 18)
        XCTAssertNil(TimingDisagreement.deviceRemainingS(elapsedS: nil, totalS: 30))
        XCTAssertEqual(TimingDisagreement.deviceRemainingS(elapsedS: 40, totalS: 30), 0)
        XCTAssertFalse(TimingDisagreement.differs(terpyRemainingS: 20, deviceRemainingS: 15))
        XCTAssertTrue(TimingDisagreement.differs(terpyRemainingS: 20, deviceRemainingS: 14))
        XCTAssertTrue(TimingDisagreement.differs(terpyRemainingS: 10, deviceRemainingS: 20))
        XCTAssertFalse(TimingDisagreement.differs(terpyRemainingS: 10, deviceRemainingS: nil))
    }

    func testDashboardShowsDisagreementWhenDeviceClockIncludesHeatUp() {
        var d = DashboardState()
        d.holdDurationHintS = 30
        var s = sample(10, 8, 500); s.elapsedS = 25; s.totalS = 30   // device is 15 s into a 30 s clock
        d.apply(s, phase: .active, events: [.cycleStarted(at: 0), .reachedTemperature(at: 10, tempC: 260)])
        // joined mid-cycle: only the device clock exists, so no disagreement is possible
        XCTAssertFalse(d.timingDisagrees)
        var e = DashboardState()
        var p = sample(0, 7, 300); p.elapsedS = 0; p.totalS = 30
        e.apply(p, phase: .preheating, events: [.cycleStarted(at: 0)])
        var r = sample(12, 8, 500); r.elapsedS = 12; r.totalS = 30
        e.apply(r, phase: .active, events: [.reachedTemperature(at: 12, tempC: 260)])
        var m = sample(24, 8, 500); m.elapsedS = 24; m.totalS = 30
        e.apply(m, phase: .active, events: [])
        XCTAssertEqual(e.timeRemainingS, 18)
        XCTAssertEqual(e.deviceRemainingS, 6)
        XCTAssertTrue(e.timingDisagrees)
    }

    // MARK: Cause 3 - link lost keeps the hold clock

    private func runningDashboard() -> DashboardState {
        var d = DashboardState()
        d.holdDurationHintS = 40
        var p = sample(0, 7, 300)
        d.apply(p, phase: .preheating, events: [.cycleStarted(at: 0)])
        p = sample(10, 8, 500)
        d.apply(p, phase: .active, events: [.reachedTemperature(at: 10, tempC: 260)])
        return d
    }

    func testLinkLostKeepsPhaseAndHoldRunning() {
        var d = runningDashboard()
        d.markLinkLost(at: 20)
        XCTAssertTrue(d.linkLost)
        XCTAssertEqual(d.phase, .active)
        XCTAssertEqual(d.timeRemainingS, 30)
        d.advance(to: 30)
        XCTAssertEqual(d.timeRemainingS, 20, "clock keeps counting with no samples")
    }

    func testLinkLostWhenIdleBehavesLikeDisconnect() {
        var d = DashboardState()
        d.markLinkLost(at: 5)
        XCTAssertFalse(d.linkLost)
        XCTAssertEqual(d.heatPhase, .disconnected)
    }

    func testReconnectAdoptsRunningHoldClock() {
        var d = runningDashboard()
        d.markLinkLost(at: 20)
        // New session at t=45: device still heating, state machine reports a joined cycle.
        let s = sample(45, 8, 500)
        d.apply(s, phase: .active, events: [.cycleStarted(at: 45), .reachedTemperature(at: 45, tempC: 260)])
        XCTAssertFalse(d.linkLost)
        XCTAssertFalse(d.joinedMidCycle, "adopted, not re-joined")
        XCTAssertEqual(d.timeRemainingS, 5, "hold still anchored at t=10 (40 s hold, 35 s elapsed)")
    }

    func testLateReconnectDoesNotAdoptAndLongLossExpires() {
        var d = runningDashboard()
        d.markLinkLost(at: 20)
        d.apply(sample(200, 8, 500), phase: .active, events: [.cycleStarted(at: 200), .reachedTemperature(at: 200, tempC: 260)])
        XCTAssertTrue(d.joinedMidCycle, "past the adopt window the device's own clock takes over")
        var e = runningDashboard()
        e.markLinkLost(at: 20)
        XCTAssertFalse(e.advance(to: 20 + DashboardState.linkLostMaxS + 1))
        XCTAssertFalse(e.linkLost)
        XCTAssertEqual(e.heatPhase, .disconnected)
    }

    func testReconnectToIdleDeviceClearsLinkLost() {
        var d = runningDashboard()
        d.markLinkLost(at: 20)
        d.apply(sample(40, 5, 300), phase: .cooldown, events: [])
        XCTAssertFalse(d.linkLost)
        d.apply(sample(41, 3, 100), phase: .idle, events: [])
        XCTAssertEqual(d.timeRemainingS, 0)
    }
}
