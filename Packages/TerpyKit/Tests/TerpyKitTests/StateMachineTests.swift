import XCTest
@testable import TerpyKit

final class StateMachineTests: XCTestCase {

    private func sample(_ t: Double, _ raw: UInt8?, _ f: Double?, targetF: Double? = nil) -> TelemetrySample {
        TelemetrySample(time: t, state: raw.map(OperatingState.init(raw:)), tempC: f.map(Temperature.fToC),
                        targetC: targetF.map(Temperature.fToC))
    }

    func testOperatingStateMapping() {
        XCTAssertEqual(OperatingState(raw: 0), .idle(0))
        XCTAssertEqual(OperatingState(raw: 13), .idle(13))
        XCTAssertEqual(OperatingState(raw: 4), .unknown(4), "state 4 is undefined — never assumed")
        for raw: UInt8 in 0...20 { XCTAssertEqual(OperatingState(raw: raw).raw, raw) }
        XCTAssertEqual([7, 8, 9, 10].map { OperatingState(raw: $0).isHeating }, [true, true, true, true])
        XCTAssertEqual([0, 1, 2, 3, 5, 6, 11, 12, 13].map { OperatingState(raw: $0).isHeating }, Array(repeating: false, count: 9))
        XCTAssertTrue(OperatingState(raw: 11).blocksStart)
        XCTAssertTrue(OperatingState(raw: 4).blocksStart)
        XCTAssertFalse(OperatingState(raw: 5).blocksStart)
    }

    func testFullCycleEvents() {
        var m = HeatStateMachine()
        var ev: [HeatEvent] = []
        ev += m.ingest(sample(0, 5, 75))
        ev += m.ingest(sample(1, 7, 100))
        ev += m.ingest(sample(10, 7, 400))
        ev += m.ingest(sample(20, 8, 490))
        ev += m.ingest(sample(50, 9, 495))
        ev += m.ingest(sample(53, 11, 470))
        ev += m.ingest(sample(70, 5, 300))

        XCTAssertEqual(ev.filter { if case .phaseChanged = $0 { true } else { false } }.count, 6)
        XCTAssertTrue(ev.contains(.cycleStarted(at: 1)))
        XCTAssertTrue(ev.contains { if case .reachedTemperature(let at, _) = $0 { at == 20 } else { false } })
        guard case .cycleEnded(let summary)? = ev.first(where: { if case .cycleEnded = $0 { true } else { false } }) else {
            return XCTFail("no cycleEnded")
        }
        XCTAssertEqual(summary.durationS, 52)
        XCTAssertEqual(Temperature.cToF(summary.peakTempC), 495, accuracy: 1e-6)
        XCTAssertTrue(summary.counted)
        XCTAssertEqual(m.phase, .idle)
        XCTAssertFalse(ev.contains { if case .emergencyStop = $0 { true } else { false } })
    }

    func testShortOrCoolCyclesAreNotCounted() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 5, 75))
        _ = m.ingest(sample(1, 7, 300))
        let ev = m.ingest(sample(10, 11, 400))
        guard case .cycleEnded(let s)? = ev.last else { return XCTFail() }
        XCTAssertFalse(s.counted)
    }

    func testOverTemperatureEmergencyIsRateLimited() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 8, 500))
        XCTAssertEqual(m.ingest(sample(1, 8, 600)), [.emergencyStop(.overTemperature)])
        XCTAssertEqual(m.ingest(sample(2, 8, 610)), [], "at most once per 3 s")
        XCTAssertEqual(m.ingest(sample(4, 8, 610)), [.emergencyStop(.overTemperature)])
        // Not heating → no emergency even if hot.
        var idle = HeatStateMachine()
        XCTAssertFalse(idle.ingest(sample(0, 5, 650)).contains(.emergencyStop(.overTemperature)))
    }

    func testStaleTemperatureEmergency() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 7, 300))
        XCTAssertEqual(m.ingest(sample(4, 7, nil)), [])
        XCTAssertEqual(m.ingest(sample(4.2, 7, nil)), [.emergencyStop(.staleTemperature)])
    }

    func testTargetAboveLimitEmergency() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 7, 300))
        XCTAssertEqual(m.ingest(sample(0.5, 7, 310, targetF: 594)), [])
        XCTAssertEqual(m.ingest(sample(1, 7, 320, targetF: 596)), [.emergencyStop(.targetAboveLimit)])
    }

    func testStopGuardIgnoresHeatingStates() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 8, 500))
        m.noteStopSent(at: 1)
        let ev = m.ingest(sample(1.5, 8, 500))  // device still says active: shown as cooldown
        XCTAssertEqual(m.phase, .cooldown)
        // v1.0.1 (N1 S4): the cycle ends when the device stops heating, not when the guard relabels it.
        XCTAssertFalse(ev.contains { if case .cycleEnded = $0 { true } else { false } })
        let end = m.ingest(sample(2, 11, 480))
        XCTAssertTrue(end.contains { if case .cycleEnded = $0 { true } else { false } })
        _ = m.ingest(sample(4, 5, 400))
        XCTAssertEqual(m.phase, .idle)
    }

    func testDeviceButtonCycleIsTrackedToo() {
        // The machine doesn't care who started the cycle: a device-button start is logged the same way.
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 5, 75))
        XCTAssertTrue(m.ingest(sample(1, 7, 90)).contains(.cycleStarted(at: 1)))
    }

    func testInterlockMessages() {
        XCTAssertThrowsError(try Interlocks.checkStart(StartConditions(state: nil, lastTempC: 25, batteryPct: 80, charging: false)))
        XCTAssertThrowsError(try Interlocks.checkStart(StartConditions(state: .idle(5), lastTempC: nil, batteryPct: 80, charging: false)))
        XCTAssertThrowsError(try Interlocks.checkStart(StartConditions(state: .cooldown, lastTempC: 25, batteryPct: 80, charging: false)))
        XCTAssertThrowsError(try Interlocks.checkStart(StartConditions(state: .preheat, lastTempC: 25, batteryPct: 80, charging: false)))
        XCTAssertThrowsError(try Interlocks.checkStart(StartConditions(state: .idle(5), lastTempC: 25, batteryPct: 11, charging: false)))
        XCTAssertNoThrow(try Interlocks.checkStart(StartConditions(state: .idle(5), lastTempC: 25, batteryPct: 11, charging: true)))
        XCTAssertNoThrow(try Interlocks.checkStart(StartConditions(state: .idle(0), lastTempC: Temperature.fToC(480), batteryPct: 12, charging: false)))
        XCTAssertThrowsError(try Interlocks.checkStart(StartConditions(state: .idle(5), lastTempC: Temperature.fToC(481), batteryPct: 80, charging: false)))
        XCTAssertFalse(TerpyError.interlock("x").userMessage.isEmpty)
    }

    func testClockAndRNGAreDeterministic() async throws {
        var a = SeededRNG(seed: 7), b = SeededRNG(seed: 7), c = SeededRNG(seed: 8)
        let x = (0..<5).map { _ in a.next() }
        XCTAssertEqual(x, (0..<5).map { _ in b.next() })
        XCTAssertNotEqual(x, (0..<5).map { _ in c.next() })

        let clock = ManualClock()
        let t = Task { try await clock.sleep(seconds: 1); return clock.now }
        await eventually("sleeper") { clock.sleeperCount == 1 }
        clock.advance(by: 0.5)
        XCTAssertEqual(clock.sleeperCount, 1)
        clock.advance(by: 0.5)
        let woke = try await t.value
        XCTAssertEqual(woke, 1)

        let cancelled = Task { try await clock.sleep(seconds: 10) }
        await eventually("sleeper 2") { clock.sleeperCount == 1 }
        cancelled.cancel()
        do { try await cancelled.value; XCTFail("should throw") } catch is CancellationError {}
        XCTAssertEqual(clock.sleeperCount, 0)
    }
}
