import XCTest
@testable import TerpyKit

/// v1.0.1 (N1) stability fixes that live in TerpyKit: draw decoding (§2.1 A), one live consumer per
/// transport (S1), link-lost vs unsupported (S3), the stop guard (S4) and Start after a select (S5).
final class N1StabilityTests: XCTestCase {

    // MARK: §2.1 A — draw decoder

    func testIntegerDrawValuesDecode() {
        // Every small integer is also a denormal float; before v1.0.1 these all decoded nil.
        for raw: Int32 in [1, 41, 123, 410, 1229, 4096, 8191, 32767] {
            let d = ValueCodec.draw(LE.i32(raw))
            XCTAssertEqual(d?.format, .i32Scaled, "raw \(raw)")
            XCTAssertEqual(d?.value ?? -1, Double(raw) / 4096, accuracy: 1e-12)
        }
        // Negative integers (a sensor below its zero) are NaN as floats: still integer.
        XCTAssertEqual(ValueCodec.draw(LE.i32(-200))?.value ?? 0, -200 / 4096, accuracy: 1e-12)
        // Out of range either way → nil.
        XCTAssertNil(ValueCodec.draw(LE.i32(40_000)))
    }

    func testFloatDrawValuesStillDecode() {
        for v: Float in [0.03, 0.12, 0.3, 1.0, 2.5, -0.1] {
            let d = ValueCodec.draw(LE.f32(v))
            XCTAssertEqual(d?.format, .f32, "float \(v)")
            XCTAssertEqual(d?.value ?? -9, Double(v), accuracy: 1e-6)
        }
        XCTAssertEqual(ValueCodec.draw(LE.f32(0)), Decoded(value: 0, format: .i32Scaled))
    }

    func testKnownFormatDecodesTheSameWay() {
        // A tiny real float (below the meaningful threshold) decodes once the path is known to be f32.
        XCTAssertNil(ValueCodec.draw(LE.f32(1e-8)))
        XCTAssertEqual(ValueCodec.draw(LE.f32(1e-8), known: .f32)?.format, .f32)
        // Zero takes the known format.
        XCTAssertEqual(ValueCodec.draw(LE.i32(0), known: .f32), Decoded(value: 0, format: .f32))
        // A known int path never flips to float.
        XCTAssertEqual(ValueCodec.draw(LE.i32(410), known: .i32Scaled)?.value ?? 0, 410 / 4096, accuracy: 1e-12)
        XCTAssertNil(ValueCodec.draw(LE.f32(0.5), known: .i32Scaled))
    }

    func testBoostDeltaIntegerEncodingDecodes() {
        // Same bug on `btmp` (boost °C delta, int tenths): 10.0 °C = 100 used to decode nil (delta 0).
        XCTAssertEqual(ValueCodec.dual(LE.i32(100), scale: 10, plausible: 0...60), Decoded(value: 10, format: .i32Scaled))
    }

    func testSessionLearnsIntegerDrawFormat() async throws {
        let rig = try await makeRig()
        await rig.mock.setDrawEncoding(.i32Scaled)
        let rest = try await rig.session.readDraw()
        XCTAssertEqual(rest, 0)
        var formats = await rig.session.formats
        XCTAssertNil(formats.numberFormats[Paths.drawSensor], "zero must not fix the format")

        await rig.mock.simulateDraw(intensity: 0.3, seconds: 2)
        let pull = try await rig.session.readDraw()
        XCTAssertEqual(pull ?? 0, (0.3 * 4096).rounded() / 4096, accuracy: 1e-9)
        formats = await rig.session.formats
        XCTAssertEqual(formats.numberFormats[Paths.drawSensor], .i32Scaled)

        let reading = await rig.session.lastDrawReading
        XCTAssertEqual(reading?.raw, LE.i32(1229))
        XCTAssertEqual(reading?.format, .i32Scaled)
        XCTAssertNil(reading?.error)
        let count = await rig.session.drawReadCount
        XCTAssertEqual(count, 2)
    }

    func testPollCarriesIntegerDraw() async throws {
        let rig = try await makeRig()
        await rig.mock.setDrawEncoding(.i32Scaled)
        await rig.mock.simulateDraw(intensity: 0.2, seconds: 2)
        let (sample, _) = try await rig.session.poll()
        XCTAssertNotNil(sample.draw)
        XCTAssertGreaterThan(sample.draw ?? 0, 0.1)
    }

    func testUndecodableDrawIsRecorded() async throws {
        let rig = try await makeRig()
        _ = await rig.session.noteDrawBytes([1, 2])
        let r = await rig.session.lastDrawReading
        XCTAssertNil(r?.value)
        XCTAssertNotNil(r?.error)
    }

    // MARK: S1 — one live consumer per transport

    func testReconnectFiveTimesOnOneTransport() async throws {
        let mock = MockPuffco(key: fixtureKey, seed: 7)
        let transport = MockTransport(device: mock)
        let clock = ManualClock()
        let previous = WeakSession()
        for round in 1...5 {
            var session: DeviceSession? = DeviceSession(transport: transport, clock: clock, config: testConfig())
            _ = try await session!.start(key: fixtureKey)
            // Every reply reaches the live session: a burst of reads all succeed, no timeouts.
            for _ in 0..<10 { _ = try await session!.readState() }
            let d = await session!.diagnostics
            XCTAssertEqual(d.timeouts, 0, "round \(round)")
            XCTAssertEqual(d.lateReplies, 0, "round \(round)")
            if let p = previous.value { let pumping = await p.isPumping; XCTAssertFalse(pumping) }
            // Drop the link, then the store tears the session down (as DeviceStore does).
            await transport.dropLink()
            await session!.disconnect()
            let pumping = await session!.isPumping
            XCTAssertFalse(pumping, "pump must exit on disconnect")
            previous.value = session
            session = nil
            await eventually("session \(round) deallocates") { previous.value == nil }
        }
        XCTAssertEqual(transport.hub.streamsMade, 5)
    }

    func testStaleSessionCannotStealReplies() async throws {
        // A session that was never torn down must not split replies with its successor.
        let mock = MockPuffco(key: fixtureKey, seed: 8)
        let transport = MockTransport(device: mock)
        let clock = ManualClock()
        let old = DeviceSession(transport: transport, clock: clock, config: testConfig())
        _ = try await old.start(key: fixtureKey)
        let live = DeviceSession(transport: transport, clock: clock, config: testConfig())
        _ = try await live.start(key: fixtureKey)
        for _ in 0..<20 { _ = try await live.readState() }
        let d = await live.diagnostics
        XCTAssertEqual(d.timeouts, 0)
        let oldLate = await old.diagnostics.lateReplies
        XCTAssertEqual(oldLate, 0, "the stale session saw none of the live session's replies")
    }

    // MARK: S3 — link lost vs unsupported

    func testMissingLoraxIsUnsupported() async throws {
        let rig = try await makeRig(start: false)
        rig.transport.discoverResult = []
        await assertThrowsTerpy(try await rig.session.start(key: fixtureKey)) {
            if case .notSupported = $0 { true } else { false }
        }
        let unsupported = await rig.session.discoveredUnsupported
        XCTAssertTrue(unsupported)
    }

    func testDropDuringUnlockIsLinkLost() async throws {
        let rig = try await makeRig(start: false)
        await rig.mock.setHoldReplies(true)
        let session = rig.session
        let t = Task { try await session.start(key: fixtureKey) }
        await eventually("seed sent") { await rig.mock.received.count >= 1 }
        await rig.transport.dropLink()
        do {
            _ = try await t.value
            XCTFail("start should fail after the drop")
        } catch let e as TerpyError {
            if case .notSupported = e { XCTFail("a drop must not read as unsupported firmware: \(e)") }
        }
        let unsupported = await session.discoveredUnsupported
        XCTAssertFalse(unsupported)
    }

    // MARK: S4 — stop guard

    private func sample(_ t: Double, _ raw: UInt8, _ f: Double) -> TelemetrySample {
        TelemetrySample(time: t, state: OperatingState(raw: raw), tempC: Temperature.fToC(f))
    }

    func testDeviceStillHeatingAfterGuardIsTheSameCycle() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 5, 100))
        XCTAssertTrue(m.ingest(sample(1, 7, 200)).contains(.cycleStarted(at: 1)))
        m.noteStopSent(at: 10)
        let during = m.ingest(sample(10.5, 8, 500))
        XCTAssertEqual(m.phase, .cooldown, "the guard shows cooldown at once")
        XCTAssertFalse(during.contains { if case .cycleEnded = $0 { true } else { false } },
                       "the cycle only ends when the device stops heating")
        XCTAssertTrue(m.stopPending(at: 10.5))
        // Guard runs out and the device is still heating (the Stop didn't take).
        let after = m.ingest(sample(13, 8, 500))
        XCTAssertEqual(m.phase, .active)
        XCTAssertFalse(after.contains { if case .cycleStarted = $0 { true } else { false } }, "no new device-button cycle")
        let end = m.ingest(sample(20, 11, 420))
        XCTAssertTrue(end.contains { if case .cycleEnded(let s) = $0 { s.startedAt == 1 } else { false } })
    }

    func testSafetyChecksRunDuringTheGuard() {
        var m = HeatStateMachine()
        _ = m.ingest(sample(0, 8, 500))
        m.noteStopSent(at: 1)
        let ev = m.ingest(sample(1.2, 8, 605))
        XCTAssertTrue(ev.contains(.emergencyStop(.overTemperature)))
    }

    func testFailedStopDoesNotArmTheGuard() async throws {
        let rig = try await makeRig()
        await rig.mock.setTemperature(Temperature.fToC(80))
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        _ = try await rig.session.poll()
        var f = MockPuffco.Faults()
        f.failNext = 3
        await rig.mock.setFaults(f)
        let outcome = try await rig.session.stopHeatCycle()
        XCTAssertEqual(outcome, .failedPressDeviceButton)
        let pending = await rig.session.stopRequested
        XCTAssertFalse(pending, "a Stop that failed must not be recorded as stopped")
        let (_, events) = try await rig.session.poll()
        XCTAssertFalse(events.contains { if case .cycleEnded = $0 { true } else { false } })
        let phase = await rig.session.machine.phase
        XCTAssertNotEqual(phase, .cooldown)
    }

    func testAcknowledgedStopArmsTheGuard() async throws {
        let rig = try await makeRig()
        await rig.mock.setTemperature(Temperature.fToC(80))
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        _ = try await rig.session.poll()
        let outcome = try await rig.session.stopHeatCycle()
        XCTAssertEqual(outcome, .sent(acceptedWrites: 3))
        let pending = await rig.session.stopRequested
        XCTAssertTrue(pending)
    }

    // MARK: S5 — Start waits for a pending slot select

    func testStartWaitsForPendingSelect() async throws {
        let rig = try await makeRig()
        await rig.mock.setTemperature(Temperature.fToC(80))
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        let base = await rig.mock.received.count
        await rig.mock.setHoldReplies(true)
        let session = rig.session
        // Hold a read so the select queues behind it, then tap Start (high lane).
        let blocker = Task { try await session.readState() }
        await eventually("blocker sent") { await rig.mock.received.count == base + 1 }
        let select = Task { try await session.selectProfile(2) }
        await eventually("select queued") { await session.pendingSelectCount == 1 }
        let start = Task { try await session.startHeatCycle(UserHeatRequest(.tap)) }
        await rig.mock.setHoldReplies(false)
        while await rig.mock.heldCount > 0 { await rig.mock.releaseHeldReply() }
        _ = try await blocker.value
        try await select.value
        let slot = try await start.value
        XCTAssertEqual(slot, 2, "Start reports the slot that is actually heating")
        let w = writes(Array(await rig.mock.received.dropFirst(base)))
        let selectAt = w.firstIndex { $0.path == Paths.activeProfile }
        let startAt = w.firstIndex { $0.path == Paths.mode && $0.value == [7] }
        XCTAssertNotNil(selectAt)
        XCTAssertNotNil(startAt)
        XCTAssertLessThan(selectAt ?? 99, startAt ?? -1, "the select must land before Start")
    }
}

private final class WeakSession: @unchecked Sendable {
    weak var value: DeviceSession?
}

/// N1 B6: a reconnect that finds the device still heating resumes the same record.
final class N1RecorderResumeTests: XCTestCase {
    private let ctx = CycleContext(profile: .init(slot: 0, name: "Low", tempF: 490, timeS: 30),
                                   now: Date(timeIntervalSince1970: 1_000_000), batteryPct: 80, isDemo: false)

    private func heat(_ t: Double, _ f: Double, raw: UInt8 = 8) -> TelemetrySample {
        TelemetrySample(time: t, state: OperatingState(raw: raw), tempC: Temperature.fToC(f))
    }

    func testReconnectWhileHeatingResumesTheRecord() {
        var rec = CycleRecorder()
        var m1 = HeatStateMachine()
        for (t, f, raw) in [(0.0, 90.0, UInt8(5)), (1, 200, 7), (10, 480, 7), (14, 500, 8)] {
            let s = heat(t, f, raw: raw)
            XCTAssertNil(rec.ingest(s, events: m1.ingest(s), context: ctx))
        }
        rec.suspend()                 // link dropped at t = 14
        XCTAssertTrue(rec.hasParkedCycle)
        rec.linkStarted()
        var m2 = HeatStateMachine()   // the new session's machine sees a running cycle first
        let first = heat(20, 505)
        XCTAssertNil(rec.ingest(first, events: m2.ingest(first), context: ctx))
        XCTAssertTrue(rec.resumedLastTick)
        XCTAssertFalse(rec.hasParkedCycle)
        let end = heat(40, 470, raw: 11)
        let r = try! XCTUnwrap(rec.ingest(end, events: m2.ingest(end), context: ctx))
        XCTAssertEqual(r.durationS, 39, accuracy: 0.01, "one record from the first start")
        XCTAssertNotEqual(r.endReason, .linkLost)
        XCTAssertEqual(r.peakTempF, 505, accuracy: 0.5)
    }

    func testReconnectAfterTheCycleClosesItAsLinkLost() {
        var rec = CycleRecorder()
        var m1 = HeatStateMachine()
        for (t, f, raw) in [(0.0, 90.0, UInt8(5)), (1, 200, 7), (14, 500, 8)] {
            let s = heat(t, f, raw: raw)
            _ = rec.ingest(s, events: m1.ingest(s), context: ctx)
        }
        rec.suspend()
        var m2 = HeatStateMachine()
        let idle = heat(30, 300, raw: 5)
        let r = try! XCTUnwrap(rec.ingest(idle, events: m2.ingest(idle), context: ctx))
        XCTAssertEqual(r.endReason, .linkLost)
        XCTAssertEqual(r.durationS, 13, accuracy: 0.01)
    }

    func testLateReconnectStartsANewRecord() {
        var rec = CycleRecorder()
        var m1 = HeatStateMachine()
        for (t, f, raw) in [(0.0, 90.0, UInt8(5)), (1, 200, 7), (14, 500, 8)] {
            let s = heat(t, f, raw: raw)
            _ = rec.ingest(s, events: m1.ingest(s), context: ctx)
        }
        rec.suspend()
        var m2 = HeatStateMachine()
        let late = heat(200, 500)
        let r = rec.ingest(late, events: m2.ingest(late), context: ctx)
        XCTAssertEqual(r?.endReason, .linkLost)
        XCTAssertFalse(rec.resumedLastTick)
        XCTAssertTrue(rec.isRecording, "a new record for what the device is doing now")
    }

    func testAbandonAllClosesParkedAndRunning() {
        var rec = CycleRecorder()
        var m = HeatStateMachine()
        for (t, f, raw) in [(0.0, 90.0, UInt8(5)), (1, 200, 7), (5, 300, 7)] {
            let s = heat(t, f, raw: raw)
            _ = rec.ingest(s, events: m.ingest(s), context: ctx)
        }
        rec.suspend()
        XCTAssertEqual(rec.abandonAll().count, 1)
        XCTAssertFalse(rec.hasParkedCycle)
    }
}

/// N1 B10 (backup round-trip) and S7 (restore interlock).
final class N1BackupTests: XCTestCase {
    private func firstConnect() -> DeviceBackup {
        let long = [UInt8](repeating: 0xA5, count: Int(DeviceSession.backupReadWindow))
        return DeviceBackup(
            deviceID: "D1A6F0C2-0000-4000-8000-000000000001", capturedAt: Date(timeIntervalSinceReferenceDate: 800_000_000.25),
            info: DeviceInfo(name: "Proxy", serial: "PX-1234", isProxy: true),
            values: [Paths.profile(0, .name): Array("Low".utf8), Paths.profile(0, .colr): long,
                     Paths.profile(0, .intn): [3], Paths.brightness: [255, 255, 128, 255]],
            missing: [Paths.profile(3, .btim): "path not found"],
            possiblyTruncated: [Paths.profile(0, .colr)])
    }

    func testDeviceBackupRoundTripsByteExact() throws {
        let original = firstConnect()
        let entry = DeviceSlotBackup.firstConnect(original)
        let doc = TerpyBackup(createdAt: Date(timeIntervalSinceReferenceDate: 800_000_100), deviceSlotBackups: [entry])
        let back = try BackupCodec.standard.decode(try BackupCodec.standard.encode(doc))
        let restored = try XCTUnwrap(back.deviceSlotBackups.first).deviceBackup
        XCTAssertEqual(restored, original)
        XCTAssertEqual(restored.info.serial, "PX-1234")
        XCTAssertEqual(restored.possiblyTruncated, [Paths.profile(0, .colr)])
        XCTAssertEqual(restored.values[Paths.profile(0, .intn)], [3])
        XCTAssertEqual(restored.values[Paths.brightness], [255, 255, 128, 255])
        XCTAssertEqual(restored.missing.count, 1)
    }

    func testFormatOneBackupMigratesAndFlagsFullWindowValues() throws {
        // A format-1 file: slot entries without `device`.
        var entry = DeviceSlotBackup.firstConnect(firstConnect())
        entry.device = nil
        var doc = TerpyBackup(createdAt: Date(timeIntervalSinceReferenceDate: 1), deviceSlotBackups: [entry])
        doc.schemaVersion = 1
        let v1 = try BackupCodec(currentVersion: 1, migrations: []).encode(doc)
        XCTAssertEqual(try BackupCodec.standard.version(of: v1), 1)
        XCTAssertEqual(try BackupCodec.standard.migrationPath(from: 1).count, TerpyBackup.currentSchemaVersion - 1)
        let back = try BackupCodec.standard.decode(v1)
        XCTAssertEqual(back.schemaVersion, TerpyBackup.currentSchemaVersion)
        let rebuilt = try XCTUnwrap(back.deviceSlotBackups.first).deviceBackup
        XCTAssertTrue(rebuilt.possiblyTruncated.contains(Paths.profile(0, .colr)),
                      "a colour blob that filled the read window must never be written back as complete")
    }

    func testRestoreInterlockBlocksUnknownTemperature() {
        XCTAssertThrowsError(try Interlocks.checkSlotRestore(state: .idle(5), lastTempC: nil))
        XCTAssertThrowsError(try Interlocks.checkSlotRestore(state: nil, lastTempC: 25))
        XCTAssertThrowsError(try Interlocks.checkSlotRestore(state: .preheat, lastTempC: 25))
        XCTAssertThrowsError(try Interlocks.checkSlotRestore(state: .idle(5), lastTempC: Temperature.fToC(481)))
        XCTAssertNoThrow(try Interlocks.checkSlotRestore(state: .idle(5), lastTempC: 25))
    }
}

/// N1 B2: a due cleaning or part reminder notifies once per due episode, not on every app open.
final class N1ReminderTests: XCTestCase {
    func testDueCleaningNotifiesOncePerEpisode() {
        let rule = CleaningReminderRule(everyDabs: 20, everyDays: 7)
        var care = CareState(reminderRule: rule, cleaningBaseline: CleaningBaseline(lastCleanedAt: m8Day(0), dabCountAtCleaning: 0))
        var input = ReminderScheduler.Input(now: m8Day(2), calendar: m8UTC, care: care, dabCount: 25)
        let first = ReminderScheduler.plan(input)
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(first[0].trigger, .now)
        var delivered = ReminderScheduler.delivered(after: first, input: input)

        // The app opens again (foreground re-plan), nothing logged: no second notification.
        input.now = m8Day(2, hour: 18)
        input.delivered = delivered
        XCTAssertTrue(ReminderScheduler.plan(input).isEmpty)
        input.now = m8Day(4)
        XCTAssertTrue(ReminderScheduler.plan(input).isEmpty)

        // A clean is logged: a new episode; when it is due again it notifies again.
        care.record(MaintenanceLogEntry(date: m8Day(5), action: .qtipClean, dabCount: 25))
        input.care = care
        input.now = m8Day(6)
        let notDue = ReminderScheduler.plan(input)
        XCTAssertNotEqual(notDue.first?.trigger, .now)
        delivered = ReminderScheduler.delivered(after: notDue, input: input)
        XCTAssertNil(delivered["cleaning@\(Int(m8Day(0).timeIntervalSinceReferenceDate))"], "the old episode key is dropped")
        input.delivered = delivered
        input.dabCount = 50
        XCTAssertEqual(ReminderScheduler.plan(input).first?.trigger, .now)
    }

    func testDatedReminderDeliveredByIOSIsNotRepeated() {
        // Scheduled for day 7 at 10:00; the owner opens the app on day 8 (iOS already delivered it).
        let rule = CleaningReminderRule(everyDays: 7)
        let care = CareState(reminderRule: rule, cleaningBaseline: CleaningBaseline(lastCleanedAt: m8Day(0), dabCountAtCleaning: 0))
        var input = ReminderScheduler.Input(now: m8Day(2), calendar: m8UTC, care: care, dabCount: 0)
        let dated = ReminderScheduler.plan(input)
        XCTAssertEqual(dated.first?.trigger, .at(m8Day(7, hour: 10)))
        input.delivered = ReminderScheduler.delivered(after: dated, input: input)
        input.now = m8Day(8)
        XCTAssertTrue(ReminderScheduler.plan(input).isEmpty, "no second notification for the same due episode")
    }

    func testDuePartNotifiesOnceUntilReplaced() {
        var care = CareState()
        let part = TrackedPart(kind: .chamber, label: "Chamber", installedAt: m8Day(0), dabCountAtInstall: 0, replaceAfterDabs: 10)
        care.parts = [part]
        var input = ReminderScheduler.Input(now: m8Day(3), calendar: m8UTC, care: care, dabCount: 12)
        let first = ReminderScheduler.plan(input).filter { $0.identifier == ReminderScheduler.partID(part.id) }
        XCTAssertEqual(first.count, 1)
        input.delivered = ReminderScheduler.delivered(after: first, input: input)
        XCTAssertTrue(ReminderScheduler.plan(input).filter { $0.identifier == ReminderScheduler.partID(part.id) }.isEmpty)
    }
}
