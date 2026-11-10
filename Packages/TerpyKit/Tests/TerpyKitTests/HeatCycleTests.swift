import XCTest
@testable import TerpyKit

/// MockPuffco end to end: connect → unlock → user start → preheat → active (with a draw dip)
/// → fade → cooldown → idle, all through DeviceSession on virtual time.
final class HeatCycleTests: XCTestCase {

    private struct Run {
        var events: [HeatEvent] = []
        var samples: [TelemetrySample] = []
    }

    /// Advance mock + clock in `dt` steps and poll each step until `until` or `maxS`.
    private func run(_ rig: Rig, dt: Double = 0.2, maxS: Double, onTick: ((TelemetrySample, inout Run) async -> Void)? = nil,
                     until: (Run) -> Bool) async throws -> Run {
        var r = Run()
        var t = 0.0
        var tick = 0
        while t < maxS {
            await rig.mock.advance(by: dt)
            rig.clock.advance(by: dt)
            t += dt
            let (s, ev) = try await rig.session.poll(includeTarget: tick % 4 == 0)
            tick += 1
            r.samples.append(s)
            r.events += ev
            await onTick?(s, &r)
            if until(r) { break }
        }
        return r
    }

    private func ended(_ r: Run) -> CycleSummary? {
        for e in r.events { if case .cycleEnded(let s) = e { return s } }
        return nil
    }

    func testFullSimulatedHeatCycle() async throws {
        let rig = try await makeRig()
        let s = rig.session
        _ = try await s.readBattery()
        _ = try await s.poll()
        let startBattery = await rig.mock.batteryPct
        let targetC = Temperature.fToC(490)  // slot 0 "Low"

        try await s.startHeatCycle(UserHeatRequest(.tap))

        var drawFrom: Double?
        var tempBeforeDraw = 0.0
        let r = try await run(rig, maxS: 180, onTick: { sample, run in
            let reached = run.events.contains { if case .reachedTemperature = $0 { true } else { false } }
            if reached, drawFrom == nil, sample.state == .active, let t = sample.tempC, sample.time > 0 {
                // Let it settle on target for a few seconds, then take a 2 s draw.
                if let at = run.events.compactMap({ if case .reachedTemperature(let at, _) = $0 { at } else { nil } }).first,
                   sample.time - at >= 5 {
                    drawFrom = sample.time
                    tempBeforeDraw = t
                    await rig.mock.simulateDraw(intensity: 1.0, seconds: 2)
                }
            }
        }, until: { [self] run in ended(run) != nil && run.samples.last?.state.map { if case .idle = $0 { true } else { false } } == true })

        // Lifecycle
        XCTAssertTrue(r.events.contains { if case .cycleStarted = $0 { true } else { false } }, "no cycleStarted")
        guard case .reachedTemperature(let readyAt, let readyC)? = r.events.first(where: { if case .reachedTemperature = $0 { true } else { false } }) else {
            return XCTFail("never reached temperature")
        }
        XCTAssertEqual(readyC, targetC, accuracy: 3.5)
        XCTAssertLessThan(readyAt, 60, "preheat took too long")
        let phases = r.events.compactMap { if case .phaseChanged(_, let to) = $0 { to } else { nil } }
        XCTAssertEqual(phases, [.preheating, .active, .fading, .cooldown, .idle])

        // Draw dips the chamber temperature, then the heater recovers.
        let drawStart = try XCTUnwrap(drawFrom)
        let duringDraw = r.samples.filter { $0.time > drawStart && $0.time <= drawStart + 2.2 }
        XCTAssertTrue(duringDraw.contains { ($0.draw ?? 0) > 0.5 }, "draw sensor should read the inhale")
        let dip = duringDraw.compactMap(\.tempC).min() ?? .infinity
        XCTAssertLessThan(dip, tempBeforeDraw - 10, "a draw should pull heat")
        let recovered = r.samples.filter { $0.time > drawStart + 8 && $0.state == .active }.compactMap(\.tempC)
        if let back = recovered.last { XCTAssertEqual(back, targetC, accuracy: 4) }

        // Summary + quality gate
        let summary = try XCTUnwrap(ended(r))
        XCTAssertTrue(summary.counted)
        XCTAssertGreaterThanOrEqual(summary.durationS, 30)
        XCTAssertLessThan(Temperature.cToF(summary.peakTempC), HeatLimits.hardCutoffF)
        XCTAssertGreaterThanOrEqual(Temperature.cToF(summary.peakTempC), 450)

        // Safety + side effects
        XCTAssertFalse(r.events.contains { if case .emergencyStop = $0 { true } else { false } })
        let modes = await rig.mock.modeHistory
        XCTAssertEqual(modes, [7], "exactly one start, nothing else")
        let endBattery = await rig.mock.batteryPct
        XCTAssertLessThan(endBattery, startBattery)
        let phase = await s.machine.phase
        XCTAssertEqual(phase, .idle)
        let elapsedSeen = r.samples.compactMap(\.elapsedS).max() ?? 0
        XCTAssertEqual(elapsedSeen, 30, accuracy: 0.5)
    }

    func testCycleIsDeterministic() async throws {
        func once() async throws -> [Double] {
            let rig = try await makeRig(seed: 9)
            _ = try await rig.session.readBattery()
            _ = try await rig.session.poll()
            try await rig.session.startHeatCycle(UserHeatRequest(.tap))
            let r = try await run(rig, maxS: 20, until: { _ in false })
            return r.samples.compactMap(\.tempC)
        }
        let a = try await once()
        let b = try await once()
        XCTAssertEqual(a, b)
    }

    func testBoostRaisesTargetAndTime() async throws {
        let rig = try await makeRig()
        let s = rig.session
        _ = try await s.readBattery()
        _ = try await s.poll()
        await assertThrowsTerpy(try await s.boost()) { $0.isInterlock }  // not heating
        try await s.startHeatCycle(UserHeatRequest(.tap))
        _ = try await run(rig, maxS: 60, until: { $0.samples.last?.state == .active })
        let before = try await s.readTargetC()!
        try await s.boost()
        let after = try await s.readTargetC()!
        XCTAssertEqual(after - before, 5, accuracy: 0.01)
        let total = try await s.readTimeS(Paths.total)!
        XCTAssertEqual(total, 45, accuracy: 0.01)
        let modes = await rig.mock.modeHistory
        XCTAssertEqual(modes, [7, 9])
    }

    func testOverTemperatureTriggersEmergencyStop() async throws {
        let rig = try await makeRig()
        await rig.mock.setActiveSlot(3)  // 560 °F
        var f = MockPuffco.Faults()
        f.runawayCPerS = 10
        await rig.mock.setFaults(f)
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))

        let r = try await run(rig, maxS: 90, until: { run in
            run.events.contains(.emergencyStop(.overTemperature))
        })
        XCTAssertTrue(r.events.contains(.emergencyStop(.overTemperature)))
        let modes = await rig.mock.modeHistory
        XCTAssertEqual(modes, [7, 8, 8, 8])
        let state = await rig.mock.state
        XCTAssertEqual(state, .cooldown)
        let d = await rig.session.diagnostics
        XCTAssertEqual(d.emergencyStops, 1)
        let peakF = Temperature.cToF(r.samples.compactMap(\.tempC).max()!)
        XCTAssertLessThan(peakF, 605, "stopped within one tick of crossing 600 °F")
    }

    func testStaleTemperatureTriggersEmergencyStop() async throws {
        let rig = try await makeRig()
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        _ = try await run(rig, maxS: 5, until: { _ in false })
        var f = MockPuffco.Faults()
        f.temperatureSilent = true
        await rig.mock.setFaults(f)
        let r = try await run(rig, maxS: 10, until: { $0.events.contains(.emergencyStop(.staleTemperature)) })
        XCTAssertTrue(r.events.contains(.emergencyStop(.staleTemperature)))
        let firstNil = try XCTUnwrap(r.samples.first { $0.tempC == nil }?.time)
        let stopAt = try XCTUnwrap(r.samples.last?.time)
        // Last good reading was one tick (0.2 s) before the first nil; the stop fires once > 4 s have passed.
        XCTAssertEqual(stopAt - firstNil, 4.0, accuracy: 0.21, "stale stop fires just past 4 s")
        let state = await rig.mock.state
        XCTAssertEqual(state, .cooldown)
    }

    func testDeviceButtonCycleIsSeen() async throws {
        let rig = try await makeRig()
        _ = try await rig.session.poll()
        await rig.mock.pressButton()
        let r = try await run(rig, maxS: 3, until: { _ in false })
        XCTAssertTrue(r.events.contains { if case .cycleStarted = $0 { true } else { false } })
        let modes = await rig.mock.modeHistory
        XCTAssertEqual(modes, [], "Terpy sent nothing — the cycle came from the button")
    }
}
