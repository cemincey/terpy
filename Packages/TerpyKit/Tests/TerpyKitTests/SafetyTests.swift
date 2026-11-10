import XCTest
@testable import TerpyKit

/// §12.1: hard-blocked paths, mode-code allowlist, temperature/time clamps — enforced in
/// TerpyKit before the write queue.
final class SafetyTests: XCTestCase {
    let policy = SafetyPolicy()

    func testHardBlockedPaths() {
        for p in ["/p/app/facr", "/p/htr/tun/bcc", "/p/htr/tun/tcr", "/p/htn/atr", "/p/htn/udt",
                  "/p/htn", "/p/htr/tun", "/P/HTN/atr", "/p//htn/atr", "/p/app/facr/"] {
            XCTAssertTrue(SafetyPolicy.isHardBlocked(p), p)
            XCTAssertThrowsError(try policy.validateWrite(path: p, value: [1], timeUnit: .f32)) {
                XCTAssertTrue(($0 as? TerpyError)?.isUnsafe == true)
            }
        }
        for p in [Paths.stealth, Paths.htrRes, "/p/htr/temp", "/p/htrx"] { XCTAssertFalse(SafetyPolicy.isHardBlocked(p), p) }
    }

    func testModeCodes() {
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.mode, value: [8], timeUnit: nil))  // raw mode writes refused
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.mode, value: [10], timeUnit: nil, allowModeWrite: true))
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.mode, value: [11], timeUnit: nil, allowModeWrite: true))
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.mode, value: [7, 7], timeUnit: nil, allowModeWrite: true))
        for c in ModeCommand.allCases {
            XCTAssertNoThrow(try policy.validateWrite(path: Paths.mode, value: [c.rawValue], timeUnit: nil, allowModeWrite: true))
        }
        XCTAssertNil(ModeCommand(rawValue: 10), "factory test must not be expressible")
    }

    func testTemperatureLimits() throws {
        let path = Paths.profile(0, .temp)
        func f32(_ f: Double) -> [UInt8] { LE.f32(Float(Temperature.fToC(f))) }
        XCTAssertNoThrow(try policy.validateWrite(path: path, value: f32(500), timeUnit: nil))
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.live(.temp), value: ValueCodec.encodeTemp(celsius: Temperature.fToC(450), format: .i32Scaled)!, timeUnit: nil))
        XCTAssertThrowsError(try policy.validateWrite(path: path, value: f32(600), timeUnit: nil)) { XCTAssertTrue(($0 as? TerpyError)?.isUnsafe == true) }
        XCTAssertThrowsError(try policy.validateWrite(path: path, value: f32(595), timeUnit: nil)) { XCTAssertTrue(($0 as? TerpyError)?.isOutOfRange == true) }
        XCTAssertThrowsError(try policy.validateWrite(path: path, value: f32(320), timeUnit: nil))
        XCTAssertThrowsError(try policy.validateWrite(path: path, value: LE.f32(.nan), timeUnit: nil))

        XCTAssertEqual(try policy.clampTemperatureF(700), 590)
        XCTAssertEqual(try policy.clampTemperatureF(100), 350)
        XCTAssertThrowsError(try policy.clampTemperatureF(.nan))
        XCTAssertThrowsError(try policy.clampTemperatureF(.infinity))
    }

    func testTimeLimitsAndUnprovenUnit() {
        let path = Paths.profile(1, .time)
        XCTAssertThrowsError(try policy.validateWrite(path: path, value: LE.f32(30), timeUnit: nil)) {
            XCTAssertTrue(($0 as? TerpyError)?.isUnsafe == true, "never write a time in an unproven unit")
        }
        XCTAssertNoThrow(try policy.validateWrite(path: path, value: LE.f32(30), timeUnit: .f32))
        XCTAssertNoThrow(try policy.validateWrite(path: path, value: TimeUnit.t5.encode(seconds: 45)!, timeUnit: .t5))
        XCTAssertThrowsError(try policy.validateWrite(path: path, value: LE.f32(200), timeUnit: .f32))
        XCTAssertThrowsError(try policy.validateWrite(path: path, value: LE.f32(5), timeUnit: .f32))
        XCTAssertEqual(try policy.clampTimeS(300), 120)
        XCTAssertEqual(try policy.clampTimeS(1), 15)
    }

    func testBoostAndOverrideLimits() {
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.profile(0, .btmp), value: LE.f32(10), timeUnit: nil))  // 18 °F
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.profile(0, .btmp), value: LE.f32(30), timeUnit: nil))  // 54 °F
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.profile(0, .btim), value: LE.f32(20), timeUnit: nil))
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.profile(0, .btim), value: LE.f32(90), timeUnit: nil))
        XCTAssertNoThrow(try policy.validateWrite(path: Paths.boostOverride, value: LE.f32(-20), timeUnit: nil))
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.boostOverride, value: LE.f32(50), timeUnit: nil))
        XCTAssertThrowsError(try policy.validateWrite(path: Paths.chargeLimit, value: LE.f32(30), timeUnit: nil))
    }

    func testSessionNeverSendsBlockedWrites() async throws {
        let rig = try await makeRig()
        let s = rig.session
        await assertThrowsTerpy(try await s.writeShort(Paths.factoryReset, [1])) { $0.isUnsafe }
        await assertThrowsTerpy(try await s.writeShort("/p/htr/tun/bcc", LE.f32(1))) { $0.isUnsafe }
        await assertThrowsTerpy(try await s.writeShort("/p/htn/atr", LE.f32(1))) { $0.isUnsafe }
        await assertThrowsTerpy(try await s.writeShort(Paths.mode, [10])) { $0.isUnsafe }
        await assertThrowsTerpy(try await s.writeShort(Paths.mode, [7])) { $0.isUnsafe }
        await assertThrowsTerpy(try await s.send(.start)) { $0.isUnsafe }
        let w = writes(await rig.mock.received)
        XCTAssertTrue(w.isEmpty, "nothing may reach the device: \(w.map(\.path))")
        let blocked = await rig.mock.blockedWriteAttempts
        XCTAssertTrue(blocked.isEmpty)
    }

    func testStartInterlocks() async throws {
        // No telemetry yet → refused.
        let rig = try await makeRig()
        await assertThrowsTerpy(try await rig.session.startHeatCycle(UserHeatRequest(.tap))) { $0.isInterlock }

        // Low battery → refused.
        await rig.mock.setBattery(5)
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        await assertThrowsTerpy(try await rig.session.startHeatCycle(UserHeatRequest(.tap))) { $0.isInterlock }

        // Hot chamber → refused.
        await rig.mock.setBattery(80)
        _ = try await rig.session.readBattery()
        await rig.mock.setTemperature(Temperature.fToC(500))
        _ = try await rig.session.poll()
        await assertThrowsTerpy(try await rig.session.startHeatCycle(UserHeatRequest(.tap))) { $0.isInterlock }

        let modes = await rig.mock.modeHistory
        XCTAssertEqual(modes, [], "no start may be sent while an interlock holds")

        // Cool + charged → allowed.
        await rig.mock.setTemperature(25)
        _ = try await rig.session.poll()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        let after = await rig.mock.modeHistory
        XCTAssertEqual(after, [7])
    }

    func testLiveTargetClampsAndRejectsNaN() async throws {
        let rig = try await makeRig()
        let s = rig.session
        _ = try await s.readBattery()
        _ = try await s.poll()
        try await s.startHeatCycle(UserHeatRequest(.tap))
        try await s.setLiveTarget(fahrenheit: 700)  // clamped to 590
        let liveC = ValueCodec.profileTemp(try await s.readShort(Paths.live(.temp), maxLength: 4))!.value
        XCTAssertEqual(Temperature.cToF(liveC), 590, accuracy: 0.1)
        await assertThrowsTerpy(try await s.setLiveTarget(fahrenheit: .nan)) { $0.isOutOfRange }
    }

    func testProfileWritesAreInterlockedAndVerified() async throws {
        let rig = try await makeRig()
        let s = rig.session
        _ = try await s.poll()
        // Time unit not learned yet → refused.
        await assertThrowsTerpy(try await s.setProfileTime(slot: 0, seconds: 45)) { $0.isUnsafe }
        let unit = try await s.learnTimeUnit()
        XCTAssertEqual(unit, .f32)
        try await s.setProfileTime(slot: 0, seconds: 45)
        try await s.setProfileTemperature(slot: 0, fahrenheit: 520)
        let p = await rig.mock.profiles[0]
        XCTAssertEqual(p.timeS, 45, accuracy: 0.01)
        XCTAssertEqual(Temperature.cToF(p.tempC), 520, accuracy: 0.1)
        await assertThrowsTerpy(try await s.setProfileTemperature(slot: 4, fahrenheit: 500)) { $0.isOutOfRange }
    }
}

private extension Paths { static let htrRes = Paths.coilOhms }
