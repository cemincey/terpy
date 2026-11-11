import XCTest
@testable import TerpyKit

/// M5 integration: `SessionSlotIO` / `SessionRampSink` against MockPuffco through the real
/// `DeviceSession`, `RampCycleDriver`, and the library operations (search, import/export, undo).
final class M5IntegrationTests: XCTestCase {

    private let mockProfiles = [
        MockPuffco.Profile(name: "Flavor", tempC: Temperature.fToC(485), timeS: 45),
        MockPuffco.Profile(name: "Balanced", tempC: Temperature.fToC(525), timeS: 40),
        MockPuffco.Profile(name: "Max Vapor", tempC: Temperature.fToC(565), timeS: 35),
        MockPuffco.Profile(name: "Care", tempC: Temperature.fToC(410), timeS: 30),
    ]

    private func rig(learn: Bool = true) async throws -> Rig {
        let r = try await makeRig(profiles: mockProfiles)
        if learn { try await r.session.learnTimeUnit() }
        _ = try await r.session.poll(includeBattery: true)   // a state, battery and a chamber temperature for the interlocks
        return r
    }

    // MARK: - SlotIO

    func testSlotWriteThroughSessionVerifiesEveryField() async throws {
        let r = try await rig()
        let io = SessionSlotIO(session: r.session)
        let current = try await io.snapshot(slot: 1)
        XCTAssertEqual(current.values.name, "Balanced")
        XCTAssertEqual(current.values.tempF, 525, accuracy: 0.01)
        XCTAssertEqual(current.values.timeS, 40, accuracy: 0.01)

        let p = Profile(name: "Rosin Day", tempF: 470, timeS: 45, boostTempF: 9, boostTimeS: 12)
        let plan = SlotSyncPlanner.plan(profile: p, current: current, context: .idleCool)
        XCTAssertTrue(plan.canExecute)
        let report = await SlotSyncExecutor.execute(plan, io: io)
        XCTAssertEqual(report.outcome, .succeeded)
        XCTAssertTrue(report.results.allSatisfy(\.verified))

        let slot = await r.mock.profiles[1]
        XCTAssertEqual(slot.name, "Rosin Day")
        XCTAssertEqual(Temperature.cToF(slot.tempC), 470, accuracy: 0.1)
        XCTAssertEqual(slot.timeS, 45, accuracy: 0.01)
        XCTAssertEqual(slot.boostDeltaC * 9 / 5, 9, accuracy: 0.01)
        XCTAssertEqual(slot.boostTimeS, 12, accuracy: 0.01)
        // The name went out with the truncate flag (writeShort payload byte 2 = flags).
        let frames = await r.mock.received
        let nameWrite = frames.last { $0.opcode == .writeShort && String(decoding: $0.payload.dropFirst(3), as: UTF8.self).hasPrefix(Paths.profile(1, .name)) }
        XCTAssertEqual(nameWrite.map { $0.payload[2] & WriteFlags.truncate.rawValue }, WriteFlags.truncate.rawValue)
    }

    func testUnprovenTimeUnitStopsTheWriteAtTime() async throws {
        let r = try await rig(learn: false)
        let io = SessionSlotIO(session: r.session)
        let current = try await io.snapshot(slot: 0)
        let p = Profile(name: "New Name", tempF: 500, timeS: 50)
        let report = await SlotSyncExecutor.execute(SlotSyncPlanner.plan(profile: p, current: current, context: .idleCool), io: io)
        guard case .writeFailed(let field, _) = report.outcome else { return XCTFail("expected writeFailed, got \(report.outcome)") }
        XCTAssertEqual(field, .time)
        let slot = await r.mock.profiles[0]
        XCTAssertEqual(slot.name, "Flavor", "nothing after the time field is written")
        XCTAssertEqual(slot.timeS, 45, accuracy: 0.01)
        XCTAssertTrue(report.needsRollbackOffer, "the temp that was written can be rolled back (offered, not run)")
        XCTAssertEqual(Temperature.cToF(slot.tempC), 500, accuracy: 0.1)
    }

    func testSlotWritesRefusedWhileHeating() async throws {
        let r = try await rig()
        try await r.session.startHeatCycle(UserHeatRequest(.tap))
        await r.mock.advance(by: 0.5)
        _ = try await r.session.poll()
        let io = SessionSlotIO(session: r.session)
        let step = SlotWriteStep(slot: 2, field: .temp, value: .logical(.tempF(450)), verify: .withinCelsius(0.6))
        await assertThrowsTerpy(try await io.write(step)) { $0.isInterlock }
        let slot = await r.mock.profiles[2]
        XCTAssertEqual(Temperature.cToF(slot.tempC), 565, accuracy: 0.1)
    }

    func testRestoreOriginalsFromFirstConnectBackupIsByteExact() async throws {
        let r = try await rig()
        let backup = try await r.session.readBackup(deviceID: "TEST", info: DeviceInfo())
        let io = SessionSlotIO(session: r.session)
        let changed = Profile(name: "Changed", tempF: 450, timeS: 60, boostTempF: 0, boostTimeS: 0)
        let first = await SlotSyncExecutor.execute(
            SlotSyncPlanner.plan(profile: changed, current: try await io.snapshot(slot: 0), context: .idleCool), io: io)
        XCTAssertEqual(first.outcome, .succeeded)

        let originals = SlotDecoding.snapshots(from: backup, unit: .f32)
        XCTAssertEqual(originals.count, 4)
        XCTAssertEqual(originals[0].values.name, "Flavor")
        let restore = SlotSyncPlanner.restorePlan(backup: originals[0], current: try await io.snapshot(slot: 0), context: .idleCool)
        XCTAssertFalse(restore.isNoOp)
        XCTAssertTrue(restore.steps.allSatisfy(\.readsRaw), "restore writes the backed-up bytes verbatim")
        let report = await SlotSyncExecutor.execute(restore, io: io)
        XCTAssertEqual(report.outcome, .succeeded)
        let after = try await io.snapshot(slot: 0)
        for f in SlotField.allCases { XCTAssertEqual(after.raw[f], originals[0].raw[f], "\(f)") }
    }

    func testSlotSetWritesTwoSlotsWithOneDiff() async throws {
        let r = try await rig()
        let io = SessionSlotIO(session: r.session)
        let a = Profile(id: "a", name: "Daily A", tempF: 480, timeS: 40)
        let b = Profile(id: "b", name: "Daily B", tempF: 520, timeS: 35)
        let set = SlotSet(name: "Daily", assignments: [.init(slot: 0, profileId: "a"), .init(slot: 3, profileId: "b")])
        let plan = SlotSetPlanner.plan(set, library: [a, b], current: try await io.snapshots(), context: .idleCool)
        XCTAssertTrue(plan.canExecute)
        XCTAssertTrue(plan.combinedChanges.contains { $0.slot == 0 } && plan.combinedChanges.contains { $0.slot == 3 })
        let report = await SlotSetPlanner.execute(plan, io: io)
        XCTAssertTrue(report.succeeded)
        let names = await r.mock.profiles.map(\.name)
        XCTAssertEqual(names, ["Daily A", "Balanced", "Max Vapor", "Daily B"])
    }

    func testDeviceLimitsFromPolicy() {
        let l = ProfileLimits.device(warnTempF: 560)
        XCTAssertEqual(l.maxTempF, 590)
        XCTAssertEqual(l.minTempF, 350)
        XCTAssertEqual(l.rampCeilingF, 560)
        XCTAssertEqual(ProfileLimits.device(warnTempF: 700).rampCeilingF, 590, "never above 590")
    }

    // MARK: - Ramp driver

    func testRampDriverMovesTheLiveTargetAndNeverStartsHeat() async throws {
        let r = try await rig()
        let start = try await r.session.readTargetC().map(Temperature.cToF)   // idle: the active slot's temp
        var refusedIdle = false
        do { try await r.session.setLiveTarget(fahrenheit: 500) } catch { refusedIdle = true }
        XCTAssertTrue(refusedIdle, "the device takes no live writes while idle")

        // Owner starts the cycle (Flavor, 485 °F, 45 s); the ramp only follows it.
        try await r.session.startHeatCycle(UserHeatRequest(.tap))
        let base = try await r.session.readTargetC().map(Temperature.cToF)
        XCTAssertEqual(base ?? 0, start ?? -1, accuracy: 0.1)
        let curve = RampCurve(interpolation: .linear, keyframes: [RampKeyframe(0, 470), RampKeyframe(40, 520)])
        var driver = RampCycleDriver(profileId: "p", profileName: "Ramp", source: .curve(curve),
                                     sessionTargetF: base, limits: .default)
        let sink = SessionRampSink(session: r.session, limits: .default)
        var maxTargetF = 0.0
        var sawPreheatWrite = false
        var t = 0.0
        while t < 120 {
            await r.mock.advance(by: 0.2); r.clock.advance(by: 0.2); t += 0.2
            let (s, _) = try await r.session.poll()
            let heating = s.state?.isHeating ?? false
            let preheat = s.state == .preheat
            let actions = await driver.tick(heating: heating, preheating: preheat, elapsedS: s.elapsedS,
                                            totalS: s.totalS, nowS: r.clock.now, sink: sink)
            if preheat && !actions.isEmpty { sawPreheatWrite = true }
            if let target = try? await r.session.readTargetC() { maxTargetF = max(maxTargetF, Temperature.cToF(target)) }
            if driver.status.isTerminal && !heating { break }
        }
        XCTAssertFalse(sawPreheatWrite, "nothing is written during preheat")
        XCTAssertGreaterThan(driver.writes, 3)
        XCTAssertGreaterThan(maxTargetF, 505, "the live target followed the curve up")
        XCTAssertLessThanOrEqual(maxTargetF, 520.5)
        XCTAssertEqual(driver.status, .finished)
        let modes = await r.mock.modeHistory
        XCTAssertEqual(modes.filter { $0 == 7 }.count, 1, "only the owner's Start; the ramp never starts heat")
        // After the cycle, an idle tick does nothing at all.
        let idle = await driver.tick(heating: false, preheating: false, elapsedS: 0, totalS: 0, nowS: r.clock.now + 5, sink: sink)
        XCTAssertTrue(idle.isEmpty)
    }

    func testRampDriverLinkLossMarksInterruptedAndSafePacing() {
        var d = RampCycleDriver(profileId: "p", profileName: "R", source: .curve(.flat(500, durationS: 30)),
                                sessionTargetF: 500, limits: .default)
        d.linkLost(atS: 3)
        XCTAssertTrue(d.interrupted)
        XCTAssertEqual(d.status, .stopped(.linkLost))
        XCTAssertTrue(d.memory.safeMode, "the next run on this device paces more slowly")
        XCTAssertTrue(d.engine.log.contains { $0.message.contains("interrupted") })
    }

    // MARK: - Library

    func testExportImportRoundTripGivesFreshIdsAndUniqueNames() throws {
        let ramp = RampCurve(interpolation: .easeIn, keyframes: [RampKeyframe(0, 495), RampKeyframe(40, 525)])
        let a = Profile(id: "a", name: "Balanced", tempF: 510, timeS: 40, ramp: ramp, tags: ["daily"], favorite: true)
        let hot = Profile(id: "h", name: "Too Hot", tempF: 700, timeS: 40)
        let bad = Profile(id: "x", name: "Broken", tempF: .nan, timeS: 40)
        let set = SlotSet(id: "s", name: "Daily", assignments: [.init(slot: 0, profileId: "a"), .init(slot: 1, profileId: "x")])
        let data = try ProfileLibraryOps.export([a, hot], slotSets: [set], at: Date(timeIntervalSince1970: 1_000))
        var doc = try ProfileLibraryOps.decode(data)
        XCTAssertEqual(doc.profiles.count, 2)
        XCTAssertEqual(doc.profiles[0].ramp, ramp)
        doc.profiles.append(bad)   // NaN can't travel in JSON; feed it in directly

        var n = 0
        let result = try ProfileLibraryOps.prepareImport(doc, existing: [a], limits: .default, at: Date(),
                                                         makeId: { n += 1; return "new\(n)" })
        XCTAssertEqual(result.profiles.map(\.name), ["Balanced 2", "Too Hot"])
        XCTAssertFalse(result.profiles.contains { $0.id == "a" })
        XCTAssertEqual(result.profiles[1].tempF, 590, "clamped to the device max")
        XCTAssertEqual(result.clampedIds, [result.profiles[1].id])
        XCTAssertEqual(result.rejectedNames, ["Broken"])
        XCTAssertEqual(result.slotSets.first?.assignments, [SlotSet.Assignment(slot: 0, profileId: result.profiles[0].id)])
    }

    func testImportAcceptsBareArrayAndRejectsOtherJSON() throws {
        let one = Profile(id: "1", name: "Solo", tempF: 500, timeS: 30)
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        XCTAssertEqual(try ProfileLibraryOps.decode(try e.encode([one])).profiles.count, 1)
        XCTAssertEqual(try ProfileLibraryOps.decode(try e.encode(one)).profiles.first?.name, "Solo")
        XCTAssertThrowsError(try ProfileLibraryOps.decode(Data(#"{"hello":1}"#.utf8)))
    }

    func testSearchTagsNamesMoveAndUndo() {
        let ps = [
            Profile(id: "1", name: "Terp Sipper", tempF: 455, timeS: 50, tags: ["Flavor", "preset:flavor"], notes: "morning"),
            Profile(id: "2", name: "Cloud Chaser", tempF: 575, timeS: 35, tags: ["clouds"], favorite: true),
            Profile(id: "3", name: "Rosín", tempF: 470, timeS: 45, tags: ["flavor"]),
        ]
        XCTAssertEqual(ProfileLibraryOps.filter(ps, query: "rosin").map(\.id), ["3"])
        XCTAssertEqual(ProfileLibraryOps.filter(ps, query: "MORNING").map(\.id), ["1"])
        XCTAssertEqual(ProfileLibraryOps.filter(ps, query: "", tag: "flavor").map(\.id), ["1", "3"])
        XCTAssertEqual(ProfileLibraryOps.filter(ps, query: "", favoritesOnly: true).map(\.id), ["2"])
        XCTAssertEqual(ProfileLibraryOps.allTags(ps), ["clouds", "Flavor"])
        XCTAssertEqual(ProfileLibraryOps.cleanTags([" a ", "A", "", "b"]), ["a", "b"])

        let long = "Sixteen Bytes Nm"
        let u = ProfileLibraryOps.uniqueName(long, existing: [long])
        XCTAssertLessThanOrEqual(u.utf8.count, 16)
        XCTAssertTrue(u.hasSuffix(" 2"))
        let dup = ProfileLibraryOps.duplicate(ps[1], existing: ps, newId: "4", at: Date())
        XCTAssertEqual(dup.name, "Cloud Chaser 2")
        XCTAssertFalse(dup.favorite)

        XCTAssertEqual(ProfileLibraryOps.move(ps, fromOffsets: IndexSet(integer: 0), toOffset: 3).map(\.id), ["2", "3", "1"])
        XCTAssertEqual(ProfileLibraryOps.move(ps, fromOffsets: IndexSet(integer: 2), toOffset: 0).map(\.id), ["3", "1", "2"])

        let undo = ProfileUndoDelete(profile: ps[1], index: 1)
        let afterDelete = ps.filter { $0.id != "2" }
        XCTAssertEqual(undo.restore(into: afterDelete).map(\.id), ["1", "2", "3"])
        XCTAssertEqual(undo.restore(into: ps).map(\.id), ["1", "2", "3"], "restoring twice is a no-op")
    }
}
