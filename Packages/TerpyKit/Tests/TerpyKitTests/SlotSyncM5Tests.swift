import XCTest
@testable import TerpyKit

/// In-memory device slots. Optionally distorts read-backs or refuses writes to test failure paths.
actor FakeSlotIO: SlotIO {
    var slots: [Int: SlotValues]
    var raws: [Int: [SlotField: [UInt8]]]
    var writes: [SlotWriteStep] = []
    var failWrites: Set<SlotField> = []
    var readBackOverride: [SlotField: SlotFieldValue] = [:]
    /// Temperature quantization the "device" applies (e.g. int32/10 °C).
    var tempOffsetF: Double = 0

    struct Refused: Error {}

    init(slots: [Int: SlotValues], raws: [Int: [SlotField: [UInt8]]] = [:]) {
        self.slots = slots
        self.raws = raws
    }

    func setFailWrites(_ f: Set<SlotField>) { failWrites = f }
    func setReadBackOverride(_ o: [SlotField: SlotFieldValue]) { readBackOverride = o }
    func setTempOffset(_ o: Double) { tempOffsetF = o }

    func write(_ step: SlotWriteStep) async throws {
        writes.append(step)
        if failWrites.contains(step.field) { throw Refused() }
        var v = slots[step.slot]!
        switch step.value {
        case .raw(let b):
            raws[step.slot, default: [:]][step.field] = b
        case .logical(let lv):
            raws[step.slot]?[step.field] = nil
            switch (step.field, lv) {
            case (.name, .text(let s)): v.name = s
            case (.temp, .tempF(let f)): v.tempF = f + tempOffsetF
            case (.time, .seconds(let s)): v.timeS = s
            case (.color, .bytes(let b)): v.colorBytes = b
            case (.boostTemp, .tempDeltaF(let d)): v.boostTempF = d
            case (.boostTime, .seconds(let s)): v.boostTimeS = s
            default: throw Refused()
            }
        }
        slots[step.slot] = v
    }

    func readBack(slot: Int, field: SlotField, raw: Bool) async throws -> SlotFieldValue {
        if let o = readBackOverride[field] { return o }
        if raw { return .bytes(raws[slot]?[field] ?? []) }
        return slots[slot]!.value(for: field)
    }
}

final class SlotSyncM5Tests: XCTestCase {

    let oldValues = SlotValues(name: "Factory", tempF: 500, timeS: 30, colorBytes: [0xA1, 0x00], boostTempF: 10, boostTimeS: 15)

    func snapshot(_ slot: Int = 3, raw: Bool = true) -> SlotSnapshot {
        SlotSnapshot(slot: slot, values: oldValues,
                     raw: raw ? [.name: Array("Factory".utf8), .temp: [1, 2, 3, 4], .time: [5, 6, 7, 8],
                                 .color: [0xA1, 0x00], .boostTemp: [9], .boostTime: [10]] : [:])
    }

    func newProfile() -> Profile {
        Profile(id: "new", name: "Balanced", tempF: 510, timeS: 40, boostTempF: 10, boostTimeS: 15)
    }

    // MARK: Planner

    func testDiffContainsOnlyChangedFieldsInWriteOrder() {
        let plan = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: .idleCool)
        XCTAssertTrue(plan.canExecute)
        XCTAssertEqual(plan.changes.map(\.field), [.temp, .time, .name])  // color kept, boost same
        XCTAssertEqual(plan.steps.map(\.field), [.temp, .time, .name])
        XCTAssertEqual(plan.changes[0].old, .tempF(500))
        XCTAssertEqual(plan.changes[0].new, .tempF(510))
        XCTAssertEqual(plan.backup, snapshot())
        XCTAssertEqual(plan.steps.map(\.verify), [.withinCelsius(0.6), .withinSeconds(0.5), .exact])
    }

    func testWriteOrderIsProtocolOrder() {
        XCTAssertEqual(SlotField.writeOrder, [.temp, .time, .name, .color, .boostTemp, .boostTime])
        var p = newProfile()
        p.colorBytes = [0xA2, 1, 2]
        p.boostTempF = 20
        p.boostTimeS = 20
        let plan = SlotSyncPlanner.plan(profile: p, current: snapshot(), context: .idleCool)
        XCTAssertEqual(plan.steps.map(\.field), SlotField.writeOrder)
    }

    func testValuesWithinToleranceAreNotRewritten() {
        var p = newProfile()
        p.tempF = 500.9   // 0.5 °C away: within ±0.6 °C → no flash write
        p.timeS = 30.4
        p.name = "Factory"
        let plan = SlotSyncPlanner.plan(profile: p, current: snapshot(), context: .idleCool)
        XCTAssertTrue(plan.isNoOp)
    }

    func testRollbackUsesRawBackupBytes() {
        let plan = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: .idleCool)
        XCTAssertEqual(plan.rollbackSteps.map(\.field), [.temp, .time, .name])
        XCTAssertEqual(plan.rollbackSteps[0].value, .raw([1, 2, 3, 4]))
        XCTAssertEqual(plan.rollbackSteps[0].verify, .exact)
        let noRaw = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(raw: false), context: .idleCool)
        XCTAssertEqual(noRaw.rollbackSteps[0].value, .logical(.tempF(500)))
    }

    func testClampsAreReportedInPlan() {
        var p = newProfile()
        p.tempF = 640
        p.name = "A very long profile name"
        let plan = SlotSyncPlanner.plan(profile: p, current: snapshot(), context: .idleCool)
        XCTAssertEqual(plan.changes.first { $0.field == .temp }?.new, .tempF(590))
        XCTAssertEqual(plan.changes.first { $0.field == .name }?.new, .text("A very long prof"))
        XCTAssertTrue(plan.adjustments.contains { $0.field == .temp })
        XCTAssertTrue(plan.adjustments.contains { $0.field == .name })
    }

    func testInterlocks() {
        let heating = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: SlotWriteContext(isHeating: true, chamberF: 300))
        XCTAssertEqual(heating.blockers, [.inSession])
        let hot = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: SlotWriteContext(isHeating: false, chamberF: 490))
        XCTAssertEqual(hot.blockers, [.chamberTooHot(chamberF: 490, limitF: 480)])
        let unknown = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: SlotWriteContext(isHeating: false, chamberF: nil))
        XCTAssertEqual(unknown.blockers, [.chamberTemperatureUnknown])
        let bad = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(7), context: .idleCool)
        XCTAssertEqual(bad.blockers, [.slotOutOfRange(7)])
        var nan = newProfile()
        nan.tempF = .nan
        let invalid = SlotSyncPlanner.plan(profile: nan, current: snapshot(), context: .idleCool)
        XCTAssertFalse(invalid.canExecute)
    }

    func testVerifyRules() {
        let c = SlotVerifyRule.withinCelsius(0.6)
        XCTAssertTrue(c.accepts(expected: .tempF(500), actual: .tempF(501)))     // 0.56 °C
        XCTAssertFalse(c.accepts(expected: .tempF(500), actual: .tempF(501.2)))  // 0.67 °C
        XCTAssertFalse(c.accepts(expected: .tempF(500), actual: .tempF(.nan)))
        XCTAssertTrue(c.accepts(expected: .tempDeltaF(10), actual: .tempDeltaF(11)))
        let s = SlotVerifyRule.withinSeconds(0.5)
        XCTAssertTrue(s.accepts(expected: .seconds(40), actual: .seconds(40.5)))
        XCTAssertFalse(s.accepts(expected: .seconds(40), actual: .seconds(40.6)))
        XCTAssertFalse(SlotVerifyRule.exact.accepts(expected: .text("Balanced"), actual: .text("Balance")))
        XCTAssertFalse(s.accepts(expected: .seconds(40), actual: .tempF(40)))   // type mismatch
    }

    // MARK: Executor

    func testExecuteWritesAndVerifies() async {
        let io = FakeSlotIO(slots: [3: oldValues])
        let plan = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: .idleCool)
        let r = await SlotSyncExecutor.execute(plan, io: io)
        XCTAssertEqual(r.outcome, .succeeded)
        XCTAssertTrue(r.results.allSatisfy(\.verified))
        let slot = await io.slots[3]!
        XCTAssertEqual(slot.name, "Balanced")
        XCTAssertEqual(slot.tempF, 510)
        XCTAssertEqual(slot.colorBytes, [0xA1, 0x00])
        XCTAssertTrue(r.rollbackSteps.isEmpty)
    }

    func testSmallDeviceQuantizationStillVerifies() async {
        let io = FakeSlotIO(slots: [3: oldValues])
        await io.setTempOffset(0.18)   // int32/10 °C rounding ≈ 0.1 °C
        let plan = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: .idleCool)
        let r = await SlotSyncExecutor.execute(plan, io: io)
        XCTAssertEqual(r.outcome, .succeeded)
    }

    func testMismatchStopsAndOffersRollbackOfAttemptedFields() async {
        let io = FakeSlotIO(slots: [3: oldValues])
        await io.setReadBackOverride([.time: .seconds(33)])
        let plan = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: .idleCool)
        let r = await SlotSyncExecutor.execute(plan, io: io)
        XCTAssertEqual(r.outcome, .verifyMismatch(field: .time, expected: .seconds(40), actual: .seconds(33)))
        XCTAssertTrue(r.needsRollbackOffer)
        XCTAssertEqual(r.rollbackSteps.map(\.field), [.temp, .time])   // name never attempted
        let writes = await io.writes.map(\.field)
        XCTAssertEqual(writes, [.temp, .time])

        await io.setReadBackOverride([:])
        let rb = await SlotSyncExecutor.rollback(r, io: io)
        XCTAssertEqual(rb.outcome, .succeeded)
        let raws = await io.raws[3]
        XCTAssertEqual(raws?[.temp], [1, 2, 3, 4])
        XCTAssertEqual(raws?[.time], [5, 6, 7, 8])
    }

    func testWriteFailureRetriesOnceThenReports() async {
        let io = FakeSlotIO(slots: [3: oldValues])
        await io.setFailWrites([.temp])
        let plan = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: .idleCool)
        let r = await SlotSyncExecutor.execute(plan, io: io)
        guard case .writeFailed(field: .temp, _) = r.outcome else { return XCTFail("\(r.outcome)") }
        let count = await io.writes.count
        XCTAssertEqual(count, 2)
        XCTAssertEqual(r.rollbackSteps.map(\.field), [.temp])
    }

    func testBlockedPlanNeverTouchesDevice() async {
        let io = FakeSlotIO(slots: [3: oldValues])
        let plan = SlotSyncPlanner.plan(profile: newProfile(), current: snapshot(), context: SlotWriteContext(isHeating: true, chamberF: 400))
        let r = await SlotSyncExecutor.execute(plan, io: io)
        XCTAssertEqual(r.outcome, .blocked([.inSession]))
        let count = await io.writes.count
        XCTAssertEqual(count, 0)
    }

    func testNoOpPlan() async {
        let io = FakeSlotIO(slots: [3: oldValues])
        let p = Profile(id: "same", name: "Factory", tempF: 500, timeS: 30, boostTempF: 10, boostTimeS: 15)
        let r = await SlotSyncExecutor.execute(SlotSyncPlanner.plan(profile: p, current: snapshot(), context: .idleCool), io: io)
        XCTAssertEqual(r.outcome, .nothingToWrite)
        XCTAssertTrue(r.succeeded)
    }

    func testRestoreOriginalsWritesRawBytesAndVerifies() async {
        let original = snapshot()
        let modifiedValues = SlotValues(name: "Balanced", tempF: 510, timeS: 40, colorBytes: [0xA1, 0x00], boostTempF: 10, boostTimeS: 15)
        let current = SlotSnapshot(slot: 3, values: modifiedValues,
                                   raw: [.name: Array("Balanced".utf8), .temp: [9, 9, 9, 9], .time: [8, 8, 8, 8],
                                         .color: [0xA1, 0x00], .boostTemp: [9], .boostTime: [10]])
        let plan = SlotSyncPlanner.restorePlan(backup: original, current: current, context: .idleCool)
        XCTAssertEqual(plan.steps.map(\.field), [.temp, .time, .name])
        XCTAssertTrue(plan.steps.allSatisfy { $0.readsRaw && $0.verify == .exact })
        let io = FakeSlotIO(slots: [3: modifiedValues], raws: [3: current.raw])
        let r = await SlotSyncExecutor.execute(plan, io: io)
        XCTAssertEqual(r.outcome, .succeeded)
        let raws = await io.raws[3]!
        XCTAssertEqual(raws[.temp], [1, 2, 3, 4])
        XCTAssertEqual(raws[.name], Array("Factory".utf8))
    }

    func testSnapshotCodableRoundTrip() throws {
        let s = snapshot()
        let back = try JSONDecoder().decode(SlotSnapshot.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    // MARK: Slot sets

    func testSlotSetCombinedPlanAndExecute() async {
        let a = Profile(id: "a", name: "Daily", tempF: 480, timeS: 30)
        let b = Profile(id: "b", name: "Friends", tempF: 520, timeS: 60)
        let set = SlotSet(id: "s", name: "Daily", assignments: [.init(slot: 1, profileId: "b"), .init(slot: 0, profileId: "a")])
        let snaps = [SlotSnapshot(slot: 0, values: oldValues), SlotSnapshot(slot: 1, values: oldValues)]
        let plan = SlotSetPlanner.plan(set, library: [a, b], current: snaps, context: .idleCool)
        XCTAssertTrue(plan.canExecute)
        XCTAssertEqual(plan.slotPlans.map(\.slot), [0, 1])
        XCTAssertEqual(Set(plan.combinedChanges.map(\.slot)), [0, 1])
        let io = FakeSlotIO(slots: [0: oldValues, 1: oldValues])
        let r = await SlotSetPlanner.execute(plan, io: io)
        XCTAssertTrue(r.succeeded)
        let s0 = await io.slots[0]!, s1 = await io.slots[1]!
        XCTAssertEqual(s0.name, "Daily")
        XCTAssertEqual(s1.tempF, 520)
    }

    func testSlotSetProblems() {
        let a = Profile(id: "a", name: "Daily", tempF: 480, timeS: 30)
        let set = SlotSet(name: "Bad", assignments: [.init(slot: 0, profileId: "a"), .init(slot: 0, profileId: "a"),
                                                   .init(slot: 5, profileId: "a"), .init(slot: 2, profileId: "zzz"),
                                                   .init(slot: 3, profileId: "a")])
        let plan = SlotSetPlanner.plan(set, library: [a], current: [SlotSnapshot(slot: 0, values: oldValues)], context: .idleCool)
        XCTAssertFalse(plan.canExecute)
        XCTAssertTrue(plan.problems.contains(.duplicateSlot(0)))
        XCTAssertTrue(plan.problems.contains(.slotOutOfRange(5)))
        XCTAssertTrue(plan.problems.contains(.missingProfile(id: "zzz")))
        XCTAssertTrue(plan.problems.contains(.missingSnapshot(slot: 3)))
        XCTAssertTrue(SlotSetPlanner.plan(SlotSet(name: "E", assignments: []), library: [], current: [], context: .idleCool).problems.contains(.empty))
    }

    func testSlotSetStopsAtFirstFailedSlot() async {
        let a = Profile(id: "a", name: "Daily", tempF: 480, timeS: 30)
        let set = SlotSet(name: "Two", assignments: [.init(slot: 0, profileId: "a"), .init(slot: 1, profileId: "a")])
        let snaps = [SlotSnapshot(slot: 0, values: oldValues), SlotSnapshot(slot: 1, values: oldValues)]
        let plan = SlotSetPlanner.plan(set, library: [a], current: snaps, context: .idleCool)
        let io = FakeSlotIO(slots: [0: oldValues, 1: oldValues])
        await io.setReadBackOverride([.name: .text("garbled")])
        let r = await SlotSetPlanner.execute(plan, io: io)
        XCTAssertFalse(r.succeeded)
        XCTAssertEqual(r.reports.count, 1)
        XCTAssertEqual(r.rollbackOffers.count, 1)
        let s1 = await io.slots[1]!
        XCTAssertEqual(s1, oldValues)
    }

    func testBlockedSlotSetDoesNothing() async {
        let a = Profile(id: "a", name: "Daily", tempF: 480, timeS: 30)
        let set = SlotSet(name: "One", assignments: [.init(slot: 0, profileId: "a")])
        let plan = SlotSetPlanner.plan(set, library: [a], current: [SlotSnapshot(slot: 0, values: oldValues)],
                                       context: SlotWriteContext(isHeating: true, chamberF: 400))
        let io = FakeSlotIO(slots: [0: oldValues])
        let r = await SlotSetPlanner.execute(plan, io: io)
        XCTAssertTrue(r.blocked)
        let count = await io.writes.count
        XCTAssertEqual(count, 0)
    }
}
