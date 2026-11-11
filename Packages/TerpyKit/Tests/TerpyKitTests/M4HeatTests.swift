import XCTest
@testable import TerpyKit

/// M4: heat-control rules, optimistic UI, recorder (incl. device-button cycles), telemetry blob,
/// timers and notification planning.
final class M4HeatTests: XCTestCase {

    // MARK: - Helpers

    private let profile = RecordedCycle.ProfileSnapshot(slot: 0, name: "Low", tempF: 490, timeS: 30, colorHex: 0x7FE3FF)
    private let wallStart = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func context(_ t: Double, battery: Double? = 80) -> CycleContext {
        CycleContext(profile: profile, now: wallStart.addingTimeInterval(t), batteryPct: battery, isDemo: false)
    }

    /// Drive mock + clock, poll, feed the recorder; stop when a record comes out or at `maxS`.
    private func record(_ rig: Rig, recorder: inout CycleRecorder, dt: Double = 0.2, maxS: Double,
                        onTick: ((Double) async -> Void)? = nil) async throws -> RecordedCycle? {
        var t = 0.0
        var tick = 0
        while t < maxS {
            await rig.mock.advance(by: dt)
            rig.clock.advance(by: dt)
            t += dt
            let (s, ev) = try await rig.session.poll(includeTarget: tick % 4 == 0)
            tick += 1
            if let r = recorder.ingest(s, events: ev, context: context(s.time)) { return r }
            await onTick?(s.time)
        }
        return nil
    }

    // MARK: - Rules

    func testStartBlockReasons() {
        let ok = StartConditions(state: .idle(5), lastTempC: 25, batteryPct: 80, charging: false)
        XCTAssertNil(HeatControlRules.startBlockReason(ok))
        var c = ok; c.state = nil
        XCTAssertNotNil(HeatControlRules.startBlockReason(c))
        c = ok; c.state = .cooldown
        XCTAssertTrue(HeatControlRules.startBlockReason(c)!.contains("Cooling"))
        c = ok; c.state = .preheat
        XCTAssertNotNil(HeatControlRules.startBlockReason(c))
        c = ok; c.state = .unknown(4)
        XCTAssertNotNil(HeatControlRules.startBlockReason(c))
        c = ok; c.lastTempC = nil
        XCTAssertNotNil(HeatControlRules.startBlockReason(c))
        c = ok; c.lastTempC = Temperature.fToC(481)
        XCTAssertTrue(HeatControlRules.startBlockReason(c)!.contains("hot"))
        c = ok; c.batteryPct = 11
        XCTAssertTrue(HeatControlRules.startBlockReason(c)!.contains("Battery"))
        c.charging = true
        XCTAssertNil(HeatControlRules.startBlockReason(c), "charging overrides the battery floor")
        // Agrees with the session's interlock for every case above.
        for st in [OperatingState.idle(0), .cooldown, .error, .off, .booting, .ready, .unknown(4)] {
            var x = ok; x.state = st
            let blocked = HeatControlRules.startBlockReason(x) != nil
            let thrown = (try? Interlocks.checkStart(x)) == nil
            XCTAssertEqual(blocked, thrown, "\(st)")
        }
    }

    func testBoostBlockReason() {
        XCTAssertNotNil(HeatControlRules.boostBlockReason(state: .idle(5), targetF: 500, boostDeltaF: 9))
        XCTAssertNil(HeatControlRules.boostBlockReason(state: .active, targetF: 500, boostDeltaF: 9))
        XCTAssertNil(HeatControlRules.boostBlockReason(state: .active, targetF: 551, boostDeltaF: 9), "560 exactly is allowed")
        XCTAssertNotNil(HeatControlRules.boostBlockReason(state: .active, targetF: 552, boostDeltaF: 9))
        XCTAssertNil(HeatControlRules.boostBlockReason(state: .active, targetF: 552, boostDeltaF: nil), "unknown delta: session decides")
    }

    func testSessionBoostHonoursWarnLimit() async throws {
        // Slot 0 = 490 °F target, boost delta 5 °C (9 °F) by default.
        let rig = try await makeRig()
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        await rig.mock.advance(by: 0.5)
        _ = try await rig.session.poll()
        await assertThrowsTerpy(try await rig.session.boost(warnLimitF: 495)) { $0.isInterlock }
        let result = try await rig.session.boost(warnLimitF: 560)
        XCTAssertEqual(result, 499, accuracy: 0.6)
        let delta = await rig.session.readBoostDeltaF()
        XCTAssertEqual(delta ?? 0, 9, accuracy: 0.01)
    }

    func testHoldToStartGate() {
        var g = HoldToStartGate()
        XCTAssertEqual(g.requiredS, 0.7)
        g.press(at: 10)
        XCTAssertFalse(g.tick(at: 10.5))
        XCTAssertEqual(g.progress(at: 10.35), 0.5, accuracy: 1e-9)
        XCTAssertFalse(g.release(at: 10.6), "released early: no start")
        g.press(at: 20)
        XCTAssertTrue(g.tick(at: 20.7))
        XCTAssertFalse(g.tick(at: 21), "fires once per press")
        XCTAssertFalse(g.release(at: 21.2))
        g.press(at: 30)
        XCTAssertTrue(g.release(at: 30.8), "a release past the hold completes it")
    }

    func testOptimisticStartConfirmAndRevert() {
        var o = OptimisticHeat()
        o.begin(.start, at: 0)
        XCTAssertEqual(o.displayPhase(actual: .idle), .preheat)
        XCTAssertEqual(o.observe(state: .idle(5), at: 1), .none)
        XCTAssertEqual(o.observe(state: .preheat, at: 1.4), .confirmed(.start))
        XCTAssertEqual(o.displayPhase(actual: .idle), .idle)

        o.begin(.start, at: 10)
        if case .reverted(.start, _) = o.observe(state: .idle(5), at: 14.1) {} else { XCTFail("timeout reverts") }

        o.begin(.start, at: 20)
        if case .reverted(.start, let why) = o.refused(reason: "battery low") { XCTAssertEqual(why, "battery low") } else { XCTFail() }
        XCTAssertNil(o.pending)

        o.begin(.stop, at: 30)
        XCTAssertEqual(o.displayPhase(actual: .active), .cooldown)
        XCTAssertEqual(o.observe(state: .cooldown, at: 30.4), .confirmed(.stop))
    }

    // MARK: - Telemetry blob

    func testTelemetryBlobRoundTrip() {
        let pts = [CyclePoint(t: 0, tempC: 24.3, draw: nil),
                   CyclePoint(t: 0.5, tempC: 100.06, draw: 0),
                   CyclePoint(t: 12.3, tempC: nil, draw: 1),
                   CyclePoint(t: 40, tempC: 290.4, draw: 0.5)]
        let bytes = TelemetryBlob.encode(pts)
        XCTAssertEqual(bytes.count, TelemetryBlob.headerSize + 4 * TelemetryBlob.pointSize)
        XCTAssertEqual(Array(bytes.prefix(5)), [0x54, 0x42, 0x01, 0x04, 0x00])
        let back = TelemetryBlob.decode(bytes)!
        XCTAssertEqual(back.count, 4)
        for (a, b) in zip(pts, back) {
            XCTAssertEqual(a.t, b.t, accuracy: 0.05)
            if let x = a.tempC { XCTAssertEqual(x, b.tempC!, accuracy: 0.05) } else { XCTAssertNil(b.tempC) }
            if let x = a.draw { XCTAssertEqual(x, b.draw!, accuracy: 0.004) } else { XCTAssertNil(b.draw) }
        }
        XCTAssertNil(TelemetryBlob.decode(Array(bytes.dropLast())), "truncated")
        XCTAssertNil(TelemetryBlob.decode([0x54, 0x42, 0x02, 0, 0]), "unknown version")
        XCTAssertEqual(TelemetryBlob.decode(TelemetryBlob.encode([]))!, [])
        // Clamping: negative/huge/NaN never trap.
        let odd = TelemetryBlob.decode(TelemetryBlob.encode([CyclePoint(t: -5, tempC: .nan, draw: 7), CyclePoint(t: 1e9, tempC: 1e9, draw: -1)]))!
        XCTAssertEqual(odd[0].t, 0); XCTAssertNil(odd[0].tempC); XCTAssertEqual(odd[0].draw, 1)
        XCTAssertEqual(odd[1].t, 6553.5); XCTAssertEqual(odd[1].tempC!, 3276.7, accuracy: 0.01); XCTAssertEqual(odd[1].draw, 0)
    }

    // MARK: - Recorder (with MockPuffco through DeviceSession)

    func testRecordsTerpyStartedCycleCounted() async throws {
        let rig = try await makeRig()
        var rec = CycleRecorder()
        _ = try await rig.session.readBattery()
        let (s0, e0) = try await rig.session.poll()
        XCTAssertNil(rec.ingest(s0, events: e0, context: context(s0.time)))

        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        rec.noteTerpyStart(at: rig.session.now)
        var drew = false
        let r = try await record(rig, recorder: &rec, maxS: 240) { t in
            if !drew, t > 25 { drew = true; await rig.mock.simulateDraw(intensity: 1, seconds: 2) }
        }
        let cycle = try XCTUnwrap(r)
        XCTAssertEqual(cycle.source, .terpy)
        XCTAssertEqual(cycle.endReason, .completed)
        XCTAssertTrue(cycle.counted, "\(cycle.durationS) s, peak \(cycle.peakTempF)")
        XCTAssertNil(cycle.notCountedText)
        XCTAssertGreaterThanOrEqual(cycle.durationS, 30)
        XCTAssertEqual(cycle.peakTempF, 490, accuracy: 8)
        XCTAssertNotNil(cycle.averageTempF)
        XCTAssertEqual(cycle.profile.name, "Low")
        XCTAssertGreaterThanOrEqual(cycle.drawCount, 1, "the 2 s draw is detected")
        XCTAssertEqual(cycle.batteryStartPct, 80)
        let pts = cycle.points
        XCTAssertGreaterThan(pts.count, 40)
        XCTAssertLessThanOrEqual(pts.count, CycleRecorder.Config().maxPoints)
        XCTAssertEqual(pts.first?.t, 0)
        // Points are ≥ 0.5 s apart (downsampled from 200 ms polls) and in order.
        for (a, b) in zip(pts, pts.dropFirst()) { XCTAssertGreaterThanOrEqual(b.t - a.t, 0.49) }
        XCTAssertEqual(cycle.startedAt.timeIntervalSince(wallStart), 0.2, accuracy: 1.0)
        XCTAssertFalse(rec.isRecording)
    }

    func testRecordsDeviceButtonCycle() async throws {
        let rig = try await makeRig()
        var rec = CycleRecorder()
        let (s0, e0) = try await rig.session.poll()
        _ = rec.ingest(s0, events: e0, context: context(s0.time))
        await rig.mock.pressButton()     // the owner's finger on the device, not Terpy
        let r = try await record(rig, recorder: &rec, maxS: 240)
        let cycle = try XCTUnwrap(r)
        XCTAssertEqual(cycle.source, .deviceButton)
        XCTAssertTrue(cycle.counted)
    }

    func testJoinedMidCycleIsUnknownSource() async throws {
        let rig = try await makeRig()
        await rig.mock.pressButton()
        await rig.mock.advance(by: 2)
        var rec = CycleRecorder()
        rec.linkStarted()
        let r = try await record(rig, recorder: &rec, maxS: 240)
        XCTAssertEqual(try XCTUnwrap(r).source, .unknown)
    }

    func testShortStoppedCycleIsLoggedNotCounted() async throws {
        let rig = try await makeRig()
        var rec = CycleRecorder()
        _ = try await rig.session.readBattery()
        let (s0, e0) = try await rig.session.poll()
        _ = rec.ingest(s0, events: e0, context: context(s0.time))
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        rec.noteTerpyStart(at: rig.session.now)
        var stopped = false
        var out: RecordedCycle?
        var t = 0.0
        while t < 30, out == nil {
            await rig.mock.advance(by: 0.2); rig.clock.advance(by: 0.2); t += 0.2
            let (s, ev) = try await rig.session.poll()
            out = rec.ingest(s, events: ev, context: context(s.time))
            if !stopped, t >= 6 {
                stopped = true
                rec.noteBoost(at: rig.session.now)
                rec.noteTerpyStop(at: rig.session.now)
                _ = try await rig.session.stopHeatCycle()
            }
        }
        let cycle = try XCTUnwrap(out)
        XCTAssertEqual(cycle.endReason, .stoppedFromTerpy)
        XCTAssertFalse(cycle.counted)
        XCTAssertEqual(cycle.notCountedReasons.first, .tooShort)
        XCTAssertTrue(cycle.notCountedText!.contains("under 20 s"))
        XCTAssertEqual(cycle.boostCount, 1)
        XCTAssertLessThan(cycle.durationS, 20)
    }

    func testAbandonOnLinkLoss() {
        var rec = CycleRecorder()
        _ = rec.ingest(TelemetrySample(time: 0, state: .idle(5), tempC: 25), events: [], context: context(0))
        var m = HeatStateMachine()
        _ = m.ingest(TelemetrySample(time: 0, state: .idle(5), tempC: 25))
        var t = 0.0
        for _ in 0..<50 {
            t += 0.5
            let s = TelemetrySample(time: t, state: .active, tempC: 250)
            _ = rec.ingest(s, events: m.ingest(s), context: context(t))
        }
        XCTAssertTrue(rec.isRecording)
        XCTAssertEqual(rec.elapsed(at: 25) ?? 0, 24.5, accuracy: 1e-9)
        let r = try! XCTUnwrap(rec.abandon())
        XCTAssertEqual(r.endReason, .linkLost)
        XCTAssertEqual(r.durationS, 24.5, accuracy: 1e-9)
        XCTAssertTrue(r.counted)
        XCTAssertNil(rec.abandon())
    }

    func testEmergencyStopEndsRecordWithReason() {
        var rec = CycleRecorder()
        var m = HeatStateMachine()
        func feed(_ s: TelemetrySample) -> RecordedCycle? { rec.ingest(s, events: m.ingest(s), context: context(s.time)) }
        _ = feed(TelemetrySample(time: 0, state: .idle(5), tempC: 25))
        _ = feed(TelemetrySample(time: 1, state: .preheat, tempC: 100))
        _ = feed(TelemetrySample(time: 2, state: .active, tempC: Temperature.fToC(601)))   // ≥ 600 °F
        let r = feed(TelemetrySample(time: 3, state: .cooldown, tempC: 250))
        let cycle = try! XCTUnwrap(r)
        XCTAssertEqual(cycle.endReason, .emergencyStop)
        XCTAssertEqual(cycle.emergencyReason, .overTemperature)
    }

    func testRecordCodableRoundTrip() throws {
        let r = RecordedCycle(startedAt: wallStart, durationS: 42, source: .deviceButton, endReason: .completed,
                              profile: profile, targetTempF: 490, peakTempF: 493, averageTempF: 488,
                              boostOffsetsS: [22.5], drawCount: 3, batteryStartPct: 80, batteryEndPct: 78,
                              isDemo: true, telemetry: TelemetryBlob.encodeData([CyclePoint(t: 0, tempC: 30)]))
        let back = try JSONDecoder().decode(RecordedCycle.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back, r)
        XCTAssertEqual(back.points.count, 1)
        XCTAssertTrue(back.counted)
    }

    // MARK: - Timers

    func testReloadCountdown() {
        var r = ReloadCountdown(durationS: 5)
        XCTAssertEqual(r.durationS, 10, "clamped to ≥ 10 s")
        r = ReloadCountdown(durationS: 60)
        XCTAssertNil(r.remaining(at: 0))
        r.start(at: 100)
        XCTAssertEqual(r.remaining(at: 100), 60)
        XCTAssertEqual(r.remaining(at: 130.2), 30)
        XCTAssertEqual(r.progress(at: 130), 0.5, accuracy: 1e-9)
        XCTAssertNil(r.remaining(at: 160))
        XCTAssertFalse(r.isRunning(at: 160))
        r.start(at: 200); r.cancel()
        XCTAssertNil(r.remaining(at: 201))
    }

    func testMultiDabSession() {
        var s = MultiDabSession(idleGapS: 600)
        XCTAssertNil(s.elapsed(at: 0))
        s.noteCycleStarted(at: 0)
        s.noteCycleEnded(at: 50, counted: true)
        s.noteCycleStarted(at: 200)
        s.noteCycleEnded(at: 210, counted: false)
        XCTAssertTrue(s.isActive(at: 700))
        XCTAssertEqual(s.cycles, 2)
        XCTAssertEqual(s.countedDabs, 1)
        XCTAssertEqual(s.elapsed(at: 300)!, 300, accuracy: 1e-9)
        XCTAssertFalse(s.isActive(at: 811))
        XCTAssertEqual(s.elapsed(at: 2000)!, 210, accuracy: 1e-9, "frozen at the last activity once idle")
        s.noteCycleStarted(at: 3000)   // a new session
        XCTAssertEqual(s.cycles, 1)
        XCTAssertEqual(s.startedAt, 3000)
        XCTAssertTrue(s.isActive(at: 9000), "a running cycle keeps the session alive")
        s.end()
        XCTAssertNil(s.startedAt)
        XCTAssertEqual(DurationText.clock(65), "1:05")
        XCTAssertEqual(DurationText.clock(3723), "1:02:03")
    }

    // MARK: - Notices

    func testNoticesOnlyWhenBackgroundedOncePerCycle() {
        var p = HeatNoticePlanner()
        let ready = HeatEvent.reachedTemperature(at: 10, tempC: Temperature.fToC(490))
        XCTAssertEqual(p.notices(for: [.cycleStarted(at: 0), ready], appActive: true, profileName: "Low"), [])
        var n = p.notices(for: [ready], appActive: false, profileName: "Low")
        XCTAssertEqual(n.count, 1)
        XCTAssertEqual(n.first?.kind, .ready)
        XCTAssertEqual(n.first?.id, HeatNotice.readyID)
        XCTAssertTrue(n.first!.body.contains("490 °F"))
        XCTAssertEqual(p.notices(for: [ready], appActive: false, profileName: "Low"), [], "once per cycle")
        let summary = CycleSummary(startedAt: 0, endedAt: 12, peakTempC: Temperature.fToC(470))
        n = p.notices(for: [.cycleEnded(summary)], appActive: false, profileName: "Low")
        XCTAssertEqual(n.first?.kind, .cycleDone)
        XCTAssertTrue(n.first!.body.contains("12 s"))
        // Next cycle re-arms.
        n = p.notices(for: [.cycleStarted(at: 100), ready], appActive: false, profileName: "Low", useCelsius: true)
        XCTAssertTrue(n.first!.body.contains("°C"))
        n = p.notices(for: [.emergencyStop(.staleTemperature)], appActive: false, profileName: "Low")
        XCTAssertEqual(n.first?.kind, .emergencyStop)
    }

    // MARK: - Safety: recorder and planners never produce heat commands

    func testRecorderNeverStartsHeat() async throws {
        let rig = try await makeRig()
        var rec = CycleRecorder()
        rec.linkStarted()
        _ = try await record(rig, recorder: &rec, maxS: 10)
        let starts = await rig.mock.received.filter { f in
            f.opcode == .writeShort && f.payload.suffix(1) == [ModeCommand.start.rawValue]
                && String(decoding: f.payload, as: UTF8.self).contains(Paths.mode)
        }
        XCTAssertTrue(starts.isEmpty)
        let state = await rig.mock.state
        XCTAssertFalse(state.isHeating)
    }
}
