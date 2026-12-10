import XCTest
@testable import TerpyKit

/// R16: nudge a running cycle by ±5 °F / ±10 s (owner decision 2026-12-10).
///
/// The device's temperature override (`/p/app/tmpo`) and time override (`/p/app/timo`) are deltas
/// on top of the profile, the way Emberline and the official app use them. Every nudge is clamped
/// so the total can never pass the cap, the offset can never pass the policy limit, and nothing is
/// written outside a running cycle.
final class R16LiveNudgeTests: XCTestCase {

    // MARK: Pure maths

    func testTemperatureOffsetAddsTheStep() {
        let o = LiveNudge.tempOffsetF(baseF: 500, currentOffsetF: 0, deltaF: 5, minF: 350, ceilingF: 590, maxOffsetF: 60)
        XCTAssertEqual(o, 5, accuracy: 0.001)
    }

    func testTemperatureOffsetStacksOnTheCurrentOffset() {
        let o = LiveNudge.tempOffsetF(baseF: 500, currentOffsetF: 10, deltaF: -5, minF: 350, ceilingF: 590, maxOffsetF: 60)
        XCTAssertEqual(o, 5, accuracy: 0.001)
    }

    func testTemperatureOffsetStopsAtTheCeiling() {
        let o = LiveNudge.tempOffsetF(baseF: 555, currentOffsetF: 0, deltaF: 5, minF: 350, ceilingF: 558, maxOffsetF: 60)
        XCTAssertEqual(o, 3, accuracy: 0.001)
    }

    func testTemperatureOffsetNeverRaisesAProfileAlreadyOverTheCeiling() {
        let o = LiveNudge.tempOffsetF(baseF: 570, currentOffsetF: 0, deltaF: 5, minF: 350, ceilingF: 560, maxOffsetF: 60)
        XCTAssertLessThanOrEqual(o, 0)
    }

    func testTemperatureOffsetStopsAtTheFloor() {
        let o = LiveNudge.tempOffsetF(baseF: 352, currentOffsetF: 0, deltaF: -5, minF: 350, ceilingF: 590, maxOffsetF: 60)
        XCTAssertEqual(o, -2, accuracy: 0.001)
    }

    func testTemperatureOffsetStopsAtThePolicyLimit() {
        let up = LiveNudge.tempOffsetF(baseF: 400, currentOffsetF: 58, deltaF: 5, minF: 350, ceilingF: 590, maxOffsetF: 60)
        XCTAssertEqual(up, 60, accuracy: 0.001)
        let down = LiveNudge.tempOffsetF(baseF: 580, currentOffsetF: -58, deltaF: -5, minF: 350, ceilingF: 590, maxOffsetF: 60)
        XCTAssertEqual(down, -60, accuracy: 0.001)
    }

    func testTemperatureOffsetIgnoresNonsense() {
        let o = LiveNudge.tempOffsetF(baseF: 500, currentOffsetF: 5, deltaF: .nan, minF: 350, ceilingF: 590, maxOffsetF: 60)
        XCTAssertEqual(o, 5, accuracy: 0.001)
    }

    func testTimeOffsetAddsAndClamps() {
        XCTAssertEqual(LiveNudge.timeOffsetS(baseS: 30, currentOffsetS: 0, deltaS: 10, minS: 15, maxS: 120), 10, accuracy: 0.001)
        XCTAssertEqual(LiveNudge.timeOffsetS(baseS: 115, currentOffsetS: 0, deltaS: 10, minS: 15, maxS: 120), 5, accuracy: 0.001)
        XCTAssertEqual(LiveNudge.timeOffsetS(baseS: 20, currentOffsetS: 0, deltaS: -10, minS: 15, maxS: 120), -5, accuracy: 0.001)
        XCTAssertEqual(LiveNudge.timeOffsetS(baseS: 30, currentOffsetS: 20, deltaS: -10, minS: 15, maxS: 120), 10, accuracy: 0.001)
    }

    // MARK: Through the session

    private func heating(slot: Int = 0, keepOverride: Bool = false) async throws -> Rig {
        let rig = try await makeRig()
        if keepOverride { await rig.mock.setKeepsOverrideAcrossCycles(true) }
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap), slot: slot)
        try await tick(rig)
        return rig
    }

    private func tick(_ rig: Rig) async throws {
        await rig.mock.advance(by: 0.2)
        rig.clock.advance(by: 0.2)
        _ = try await rig.session.poll()
    }

    private func targetF(_ rig: Rig) async throws -> Double {
        Temperature.cToF(try await rig.session.readTargetC() ?? 0)
    }

    func testNudgeUpRaisesTheTargetByFive() async throws {
        let rig = try await heating()
        let out = try await rig.session.nudgeTemperature(byF: 5)
        XCTAssertEqual(out.total, 495, accuracy: 0.6)
        XCTAssertEqual(out.offset, 5, accuracy: 0.6)
        let f = try await targetF(rig)
        XCTAssertEqual(f, 495, accuracy: 0.6)
    }

    func testNudgesAccumulateAndComeBackDown() async throws {
        let rig = try await heating()
        _ = try await rig.session.nudgeTemperature(byF: 5)
        _ = try await rig.session.nudgeTemperature(byF: 5)
        var f = try await targetF(rig)
        XCTAssertEqual(f, 500, accuracy: 0.6)
        let out = try await rig.session.nudgeTemperature(byF: -5)
        XCTAssertEqual(out.total, 495, accuracy: 0.6)
        f = try await targetF(rig)
        XCTAssertEqual(f, 495, accuracy: 0.6)
    }

    func testNudgeStopsAtTheCeilingTheCallerGives() async throws {
        let rig = try await heating(slot: 3)   // 560 °F
        let out = try await rig.session.nudgeTemperature(byF: 5, ceilingF: 562)
        XCTAssertEqual(out.total, 562, accuracy: 0.6)
        let f = try await targetF(rig)
        XCTAssertLessThanOrEqual(f, 562.6)
    }

    func testNudgeNeverPassesTheDeviceLimitWhateverTheCeiling() async throws {
        let rig = try await heating(slot: 3)   // 560 °F
        for _ in 0..<10 { _ = try await rig.session.nudgeTemperature(byF: 5, ceilingF: 10_000) }
        let f = try await targetF(rig)
        XCTAssertLessThanOrEqual(f, 590.6)
    }

    func testNudgeIsRefusedWhenNothingIsHeating() async throws {
        let rig = try await makeRig()
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        await assertThrowsTerpy(try await rig.session.nudgeTemperature(byF: 5)) { $0.isInterlock }
        await assertThrowsTerpy(try await rig.session.nudgeTime(byS: 10)) { $0.isInterlock }
        let frames = await rig.mock.received
        XCTAssertFalse(frames.contains { $0.opcode == .writeShort && String(decoding: $0.payload, as: UTF8.self).contains("tmpo") })
        XCTAssertFalse(frames.contains { $0.opcode == .writeShort && String(decoding: $0.payload, as: UTF8.self).contains("timo") })
    }

    func testNudgeIsRefusedAfterStopWasSent() async throws {
        let rig = try await heating()
        _ = try await rig.session.stopHeatCycle()
        await assertThrowsTerpy(try await rig.session.nudgeTemperature(byF: 5)) { $0.isInterlock }
    }

    func testTimeNudgeExtendsTheCycle() async throws {
        let rig = try await heating()          // 30 s profile
        _ = try await rig.session.learnTimeUnit()
        let out = try await rig.session.nudgeTime(byS: 10)
        XCTAssertEqual(out.total, 40, accuracy: 0.6)
        let total = try await rig.session.readTimeS(Paths.total)
        XCTAssertEqual(total ?? 0, 40, accuracy: 0.6)
    }

    func testTimeNudgeStaysInsideTheLimits() async throws {
        let rig = try await heating()          // 30 s profile
        _ = try await rig.session.learnTimeUnit()
        for _ in 0..<12 { _ = try await rig.session.nudgeTime(byS: 10) }
        var total = try await rig.session.readTimeS(Paths.total)
        XCTAssertEqual(total ?? 0, 120, accuracy: 0.6)
        for _ in 0..<14 { _ = try await rig.session.nudgeTime(byS: -10) }
        total = try await rig.session.readTimeS(Paths.total)
        XCTAssertEqual(total ?? 0, 15, accuracy: 0.6)
    }

    // MARK: A leftover override must not shift the next cycle

    func testStartClearsAnOverrideLeftByAnEarlierCycleOrAnotherApp() async throws {
        let rig = try await makeRig()
        await rig.mock.setKeepsOverrideAcrossCycles(true)
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        // Another app nudged +9 °F and left it behind.
        try await rig.session.writeShort(Paths.boostOverride, LE.f32(5))

        try await rig.session.startHeatCycle(UserHeatRequest(.tap), slot: 0)

        let f = try await targetF(rig)
        XCTAssertEqual(f, 490, accuracy: 0.6, "the cycle started with another session's offset still applied")
    }

    // MARK: The write gate knows both encodings

    func testOverrideWritesAreCheckedInBothEncodings() throws {
        let policy = SafetyPolicy()
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.boostOverride, value: LE.f32(2.8), timeUnit: nil))
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.boostOverride, value: LE.i32(28), timeUnit: nil))
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.boostOverride, value: LE.i32(-28), timeUnit: nil))
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.boostOverride, value: [0, 0, 0, 0], timeUnit: nil))
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.boostOverride, value: LE.f32(40), timeUnit: nil))   // +72 °F
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.boostOverride, value: LE.i32(400), timeUnit: nil))  // +72 °F in tenths
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.boostOverride, value: LE.i32(-400), timeUnit: nil))
    }

    func testTimeOverrideWritesNeedAProvenUnitAndStayInRange() throws {
        let policy = SafetyPolicy()
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.timeOverride, value: LE.f32(10), timeUnit: nil))
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.timeOverride, value: LE.f32(10), timeUnit: .f32))
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.timeOverride, value: LE.i32(-2000), timeUnit: .t5))   // −10 s
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.timeOverride, value: LE.f32(200), timeUnit: .f32))
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.timeOverride, value: LE.i32(40_000), timeUnit: .t5)) // +200 s
    }
}
