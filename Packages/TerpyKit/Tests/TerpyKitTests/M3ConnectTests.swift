import XCTest
@testable import TerpyKit

/// M3: device info, first-connect backup, profile summaries/select, scan filter, reconnect
/// backoff, dashboard reducer and the diagnostics log.
final class M3ConnectTests: XCTestCase {

    // MARK: Device info

    func testReadDeviceInfoFromMock() async throws {
        let rig = try await makeRig()
        let info = await rig.session.readDeviceInfo()
        XCTAssertEqual(info.name, "Proxy Mock")
        XCTAssertEqual(info.chamber, ChamberType(raw: 4))
        XCTAssertTrue(info.isProxy)
        XCTAssertEqual(info.firmware?.letters, "AV")
        XCTAssertEqual(info.firmware?.isLorax, true)
        XCTAssertEqual(info.firmware?.apiSeries, 3)
        XCTAssertEqual(info.firmware?.apiVersion, 1)
        XCTAssertNil(info.serial)   // mock has no serial path → nil, not a throw
    }

    func testFirmwareDecodeVariants() {
        XCTAssertEqual(FirmwareInfo.decode(version: Array("AV".utf8), api: nil).letters, "AV")
        XCTAssertEqual(FirmwareInfo.decode(version: Array("AV".utf8), api: nil).number, ValueCodec.revisionNumber("AV"))
        let n = ValueCodec.revisionNumber("AB")!
        XCTAssertEqual(FirmwareInfo.decode(version: [UInt8(n)], api: nil).letters, "AB")
        XCTAssertEqual(FirmwareInfo.decode(version: LE.u32(UInt32(n)), api: nil).letters, "AB")
        XCTAssertNil(FirmwareInfo.decode(version: [], api: nil).number)
        XCTAssertEqual(FirmwareInfo.decode(version: [UInt8(n)], api: LE.u32(3 << 16 | 2)).display, "AB (api 3.2)")
        XCTAssertEqual(FirmwareInfo.decode(version: [1], api: nil).isLorax, false)   // "A" < "AB"
    }

    func testChamberLabels() {
        XCTAssertTrue(ChamberType(raw: 5).isProxy)
        XCTAssertFalse(ChamberType(raw: 2).isProxy)
        XCTAssertEqual(ChamberType(raw: 2).label, "3D XL")
        XCTAssertEqual(ChamberType(raw: 9).label, "Unknown (9)")
    }

    // MARK: Backup

    func testFirstConnectBackupIsByteExactAndReadOnly() async throws {
        let rig = try await makeRig()
        let info = await rig.session.readDeviceInfo()
        let modesBefore = await rig.mock.modeHistory
        let backup = try await rig.session.readBackup(deviceID: "TEST-UUID", info: info,
                                                      capturedAt: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(backup.capturedSlots, 4)
        // Byte-exact: slot 1 temp equals what the device stores (f32 of 510 °F in °C).
        XCTAssertEqual(backup.values[Paths.profile(1, .temp)], LE.f32(Float(Temperature.fToC(510))))
        XCTAssertEqual(backup.values[Paths.profile(2, .name)], Array("High".utf8))
        XCTAssertEqual(backup.values[Paths.profile(0, .colr)], [0xA1, 0x61, 0x63, 0x00])
        XCTAssertEqual(backup.values[Paths.brightness], [255, 255, 128, 255])
        // Paths the mock doesn't have are recorded as missing, not fatal.
        XCTAssertNotNil(backup.missing[Paths.profile(0, .intn)])
        XCTAssertTrue(backup.possiblyTruncated.isEmpty)
        // No writes of any kind happened.
        let frames = await rig.mock.received
        XCTAssertFalse(frames.contains { $0.opcode == .writeShort || $0.opcode == .write })
        let modesAfter = await rig.mock.modeHistory
        XCTAssertEqual(modesBefore, modesAfter)

        // Round trip through JSON.
        let decoded = try DeviceBackup.decode(try backup.encoded())
        XCTAssertEqual(decoded, backup)
    }

    func testBackupFailsWhenDisconnected() async throws {
        let rig = try await makeRig()
        await rig.transport.dropLink()
        await eventually("session sees the drop") { await !rig.session.isConnected }
        await assertThrowsTerpy(try await rig.session.readBackup(deviceID: "x", info: DeviceInfo())) {
            if case .notConnected = $0 { return true }
            return false
        }
    }

    // MARK: Profiles

    func testProfileSummariesAndSelect() async throws {
        let rig = try await makeRig()
        let slots = try await rig.session.readProfileSummaries()
        XCTAssertEqual(slots.map(\.name), ["Low", "Medium", "High", "Peak"])
        XCTAssertEqual(Temperature.cToF(slots[3].tempC!), 560, accuracy: 0.05)
        XCTAssertEqual(slots[0].timeS!, 30, accuracy: 0.001)

        try await rig.session.selectProfile(2)
        let active = try await rig.session.readActiveProfile()
        XCTAssertEqual(active, 2)
        let mockSlot = await rig.mock.activeSlot
        XCTAssertEqual(mockSlot, 2)

        await assertThrowsTerpy(try await rig.session.selectProfile(4)) {
            if case .outOfRange = $0 { return true }
            return false
        }
    }

    func testSelectProfileRefusedWhileHeating() async throws {
        let rig = try await makeRig()
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        await rig.mock.advance(by: 0.2)
        _ = try await rig.session.poll()
        await assertThrowsTerpy(try await rig.session.selectProfile(1)) {
            if case .interlock = $0 { return true }
            return false
        }
    }

    // MARK: Scan filter

    func testScanFilter() {
        XCTAssertEqual(PuffcoScanFilter.match(name: nil, serviceUUIDs: [PuffcoUUID.loraxService.uppercased()], manufacturerData: nil), .serviceUUID)
        XCTAssertEqual(PuffcoScanFilter.match(name: "Proxy 12AB", serviceUUIDs: [], manufacturerData: nil), .namePrefix)
        XCTAssertEqual(PuffcoScanFilter.match(name: "PEAK PRO", serviceUUIDs: [], manufacturerData: nil), .namePrefix)
        XCTAssertEqual(PuffcoScanFilter.match(name: "Speaker", serviceUUIDs: [], manufacturerData: [0x03, 0x0C, 0x01]), .manufacturerID)
        XCTAssertNil(PuffcoScanFilter.match(name: "Speaker", serviceUUIDs: ["180a"], manufacturerData: [0x4C, 0x00]))
        XCTAssertNil(PuffcoScanFilter.match(name: "my proxy", serviceUUIDs: [], manufacturerData: nil)) // prefix is case-sensitive per §6.2
        XCTAssertEqual(PuffcoScanFilter.modelGuess(name: "PROXY-1"), "Puffco Proxy")
        XCTAssertTrue(PuffcoScanFilter.isTestedModel(name: "Proxy"))
        XCTAssertFalse(PuffcoScanFilter.isTestedModel(name: "Peak Pro"))
    }

    // MARK: Backoff

    func testReconnectBackoffSchedule() {
        var b = ReconnectBackoff()
        XCTAssertEqual((0..<6).map { _ in b.nextDelay() }, [1, 2, 5, 15, 15, 15])
        b.reset()
        XCTAssertEqual(b.nextDelay(), 1)
    }

    // MARK: Dashboard reducer

    func testDashboardStateFollowsAHeatCycle() async throws {
        let rig = try await makeRig()
        var dash = DashboardState()
        func tick(_ dt: Double, battery: Bool = false) async throws {
            await rig.mock.advance(by: dt)
            rig.clock.advance(by: dt)
            let (s, ev) = try await rig.session.poll(includeBattery: battery)
            let phase = await rig.session.machine.phase
            dash.apply(s, phase: phase, events: ev)
        }
        try await tick(0.1, battery: true)
        XCTAssertEqual(dash.phase, .idle)
        XCTAssertEqual(dash.batteryPct!, 80, accuracy: 0.5)
        XCTAssertEqual(dash.charging, false)
        XCTAssertEqual(dash.progress, 0)

        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        try await tick(0.2)
        XCTAssertEqual(dash.phase, .preheat)
        XCTAssertGreaterThan(dash.progress, 0)
        XCTAssertLessThanOrEqual(dash.progress, 0.25)

        var guardN = 0
        while dash.phase != .active && guardN < 400 { try await tick(0.2); guardN += 1 }
        XCTAssertEqual(dash.phase, .active)
        try await rig.session.boost()
        dash.noteBoostSent()
        try await tick(5)
        XCTAssertEqual(dash.boostCount, 1)
        XCTAssertGreaterThan(dash.timeRemainingS, 0)
        XCTAssertGreaterThan(dash.progress, 0.25)

        dash.markDisconnected()
        XCTAssertEqual(dash.phase, .idle)
        XCTAssertEqual(dash.heatPhase, .disconnected)
    }

    // MARK: Diagnostics log

    func testDiagnosticsLogRingRedactsAndExports() async throws {
        let log = DiagnosticsLog(capacity: 3, now: { Date(timeIntervalSince1970: 0) })
        let key = AccessKey(bytes: [0xde, 0xad, 0xbe, 0xef] + Array(repeating: 0x11, count: 12))!
        log.registerSecret(key)
        log.log(.debug, "TX deadbeef11111111111111111111111111 should not leak")
        log.log(.info, "two")
        log.log(.info, "three")
        log.log(.info, "four")
        XCTAssertEqual(log.count, 3)
        XCTAssertEqual(log.snapshot.first?.message, "two")
        log.log(.debug, "DEADBEEF111111111111111111111111")
        XCTAssertEqual(log.snapshot.last?.message, "<redacted>")
        log.connectionEvent("connected to X")
        let text = log.exportText(header: ["App 0.0.1"])
        XCTAssertTrue(text.contains("## Connection events"))
        XCTAssertTrue(text.contains("connected to X"))
        XCTAssertFalse(text.lowercased().contains("deadbeef"))
    }

    func testSessionFrameLogNeverContainsSeedOrToken() async throws {
        let log = DiagnosticsLog()
        let mock = MockPuffco(key: fixtureKey, seed: 7)
        let transport = MockTransport(device: mock)
        let session = DeviceSession(transport: transport, clock: ManualClock(), log: log, config: testConfig())
        _ = try await session.start(key: fixtureKey)
        let token = await mock.received.first { $0.opcode == .unlock }!.payload
        let tokenHex = Hex.string(token)
        let all = log.snapshot.map(\.message).joined(separator: "\n")
        XCTAssertTrue(all.contains("<redacted 16 B>"))
        XCTAssertFalse(all.contains(tokenHex))
    }

    // MARK: Encodings

    func testPrepareEncodingsPrefersVoteThenFirmwareDefault() async throws {
        // Mock slots are float32 seconds: the vote decides.
        let rig = try await makeRig()
        let info = await rig.session.readDeviceInfo()
        let r = await rig.session.prepareEncodings(info: info)
        XCTAssertNotNil(r.unit)
        XCTAssertTrue(r.learned)

        // Inconclusive vote on a Lorax device → float32 seconds (current firmware), not learned.
        let rig2 = try await makeRig(profiles: (0..<4).map { _ in MockPuffco.Profile(name: "x", tempC: 260, timeS: 0) })
        let lorax = DeviceInfo(firmware: FirmwareInfo.decode(version: Array("AV".utf8), api: nil), isProxy: true)
        let r2 = await rig2.session.prepareEncodings(info: lorax)
        if !r2.learned { XCTAssertEqual(r2.unit, .f32) }
        let unit = await rig2.session.formats.timeUnit
        XCTAssertNotNil(unit)

        // Non-Lorax, inconclusive → unknown; time writes stay disabled.
        let rig3 = try await makeRig(profiles: (0..<4).map { _ in MockPuffco.Profile(name: "x", tempC: 260, timeS: 0) })
        let legacy = DeviceInfo(firmware: FirmwareInfo.decode(version: [1], api: nil), isProxy: false)
        let r3 = await rig3.session.prepareEncodings(info: legacy)
        if !r3.learned { XCTAssertNil(r3.unit) }
    }
}
