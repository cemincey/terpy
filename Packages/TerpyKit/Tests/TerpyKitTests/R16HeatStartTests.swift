import XCTest
@testable import TerpyKit

/// R16: Start heats the profile the app shows.
///
/// The owner's report: heat "will usually heat to some random or older temperature". Terpy sent the
/// start command alone, so the device heated whatever it had latched at its last slot select: a slot
/// picked with the device button or another app ("random"), or the values from before an edit
/// ("older"). The official app, Emberline and puffsn0w all select the slot right before Start and
/// re-select after an edit. These tests pin the same sequence.
final class R16HeatStartTests: XCTestCase {

    private func primed() async throws -> Rig {
        let rig = try await makeRig()
        _ = try await rig.session.readBattery()
        _ = try await rig.session.poll()
        return rig
    }

    private func isWrite(_ f: CommandFrame, _ path: String) -> Bool {
        guard f.opcode == .writeShort, f.payload.count > 3 else { return false }
        return Array(f.payload.dropFirst(3)).starts(with: Array(path.utf8) + [0])
    }

    private func targetF(_ rig: Rig) async throws -> Double {
        Temperature.cToF(try await rig.session.readTargetC() ?? 0)
    }

    // MARK: Select before Start

    func testStartHeatsTheSlotTheAppAskedForAfterTheDeviceButtonMovedIt() async throws {
        let rig = try await primed()
        await rig.mock.setActiveSlot(3)   // 560 °F "Peak", picked on the device behind the app's back

        let slot = try await rig.session.startHeatCycle(UserHeatRequest(.tap), slot: 0)

        XCTAssertEqual(slot, 0)
        let active = await rig.mock.activeSlot
        XCTAssertEqual(active, 0, "the device must be on the slot the app showed")
        let f = try await targetF(rig)
        XCTAssertEqual(f, 490, accuracy: 1, "heated the device's slot, not the one on screen")
    }

    func testSelectIsOnTheWireBeforeStart() async throws {
        let rig = try await primed()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap), slot: 2)

        let frames = await rig.mock.received
        let select = frames.lastIndex { isWrite($0, Paths.activeProfile) }
        let start = frames.lastIndex { isWrite($0, Paths.mode) && $0.payload.last == ModeCommand.start.rawValue }
        XCTAssertNotNil(select, "no slot select was sent")
        XCTAssertNotNil(start, "no start was sent")
        if let select, let start { XCTAssertLessThan(select, start, "select must reach the device before start") }
        XCTAssertEqual(frames[select ?? 0].payload.last, 2)
    }

    func testStartUsesAnEditedTemperatureEvenIfNothingReselectedAfterTheEdit() async throws {
        let rig = try await primed()
        // A raw slot write with no re-select: the device still holds the old 490 °F latched.
        try await rig.session.writeShort(Paths.profile(0, .temp), LE.f32(Float(Temperature.fToC(530))))

        try await rig.session.startHeatCycle(UserHeatRequest(.tap), slot: 0)

        let f = try await targetF(rig)
        XCTAssertEqual(f, 530, accuracy: 1, "heated the temperature from before the edit")
    }

    func testStartWithoutASlotStillSendsOnlyStart() async throws {
        let rig = try await primed()
        try await rig.session.startHeatCycle(UserHeatRequest(.tap))
        let frames = await rig.mock.received
        XCTAssertFalse(frames.contains { isWrite($0, Paths.activeProfile) })
        let modes = await rig.mock.modeHistory
        XCTAssertEqual(modes, [ModeCommand.start.rawValue])
    }

    // MARK: A select the device will not take

    func testStartIsRefusedWhenTheDeviceStaysOnAnotherSlot() async throws {
        let rig = try await primed()
        await rig.mock.setActiveSlot(3)
        await rig.mock.setRefusesSelect(true)

        await assertThrowsTerpy(try await rig.session.startHeatCycle(UserHeatRequest(.tap), slot: 0)) { $0.isInterlock }

        let modes = await rig.mock.modeHistory
        XCTAssertFalse(modes.contains(ModeCommand.start.rawValue), "heat started on a profile the app was not showing")
    }

    func testStartGoesAheadWhenTheSelectIsRefusedButTheDeviceIsAlreadyOnThatSlot() async throws {
        let rig = try await primed()
        await rig.mock.setActiveSlot(1)
        await rig.mock.setRefusesSelect(true)

        let slot = try await rig.session.startHeatCycle(UserHeatRequest(.tap), slot: 1)

        XCTAssertEqual(slot, 1)
        let f = try await targetF(rig)
        XCTAssertEqual(f, 510, accuracy: 1)
    }

    func testStartRejectsASlotOutsideTheDevice() async throws {
        let rig = try await primed()
        await assertThrowsTerpy(try await rig.session.startHeatCycle(UserHeatRequest(.tap), slot: 4)) { _ in true }
        let modes = await rig.mock.modeHistory
        XCTAssertTrue(modes.isEmpty)
    }

    // MARK: Re-select after an edit (device-button starts)

    func testAVerifiedTemperatureWriteToTheActiveSlotIsWhatTheDeviceButtonHeats() async throws {
        let rig = try await primed()
        try await rig.session.setProfileTemperature(slot: 0, fahrenheit: 530)

        await rig.mock.pressButton()

        let f = try await targetF(rig)
        XCTAssertEqual(f, 530, accuracy: 1, "the device button heated the temperature from before the edit")
    }

    func testSlotSyncReselectsTheActiveSlotWhenItFinishes() async throws {
        let rig = try await primed()
        try await rig.session.writeShort(Paths.profile(0, .temp), LE.f32(Float(Temperature.fToC(540))))

        await SessionSlotIO(session: rig.session).finish(slot: 0)
        await rig.mock.pressButton()

        let f = try await targetF(rig)
        XCTAssertEqual(f, 540, accuracy: 1)
    }

    func testSlotSyncLeavesTheSelectionAloneForAnotherSlot() async throws {
        let rig = try await primed()
        await rig.mock.setActiveSlot(2)

        await SessionSlotIO(session: rig.session).finish(slot: 0)

        let active = await rig.mock.activeSlot
        XCTAssertEqual(active, 2)
        let frames = await rig.mock.received
        XCTAssertFalse(frames.contains { isWrite($0, Paths.activeProfile) }, "an edit to another slot must not switch profiles")
    }

    // MARK: A selection Terpy does not know

    func testASelectionOutsideTheFourSlotsIsNotReportedAsSlotFour() async throws {
        let rig = try await primed()
        await rig.mock.setReportedSelection(4)

        await assertThrowsTerpy(try await rig.session.readActiveProfile()) { _ in true }
    }

    func testAKnownSelectionStillReads() async throws {
        let rig = try await primed()
        await rig.mock.setActiveSlot(3)
        let slot = try await rig.session.readActiveProfile()
        XCTAssertEqual(slot, 3)
    }
}
