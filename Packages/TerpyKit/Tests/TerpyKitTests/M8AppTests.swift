import XCTest
@testable import TerpyKit

/// M8 integration logic: the cycle ↔ history mapping and the Advanced console guard.
final class M8AppTests: XCTestCase {

    private func cycle(name: String = "Flavor", slot: Int? = 1, duration: Double = 45, peak: Double = 520,
                       end: RecordedCycle.EndReason = .completed, boosts: [Double] = [12]) -> RecordedCycle {
        let pts = [CyclePoint(t: 0, tempC: 30), CyclePoint(t: 10, tempC: 250, draw: 0.6), CyclePoint(t: 20, tempC: nil)]
        return RecordedCycle(id: "c1", startedAt: Date(timeIntervalSinceReferenceDate: 800_000_000.25), durationS: duration,
                             source: .deviceButton, endReason: end,
                             profile: .init(slot: slot, name: name, tempF: 515, timeS: 40, colorHex: 0xFF8800),
                             targetTempF: 518, peakTempF: peak, averageTempF: 512, boostOffsetsS: boosts, drawCount: 3,
                             batteryStartPct: 80, batteryEndPct: 77, isDemo: false, telemetry: TelemetryBlob.encodeData(pts))
    }

    // MARK: Mapping

    func testCycleMapsToHistoryRecord() {
        let r = CycleHistoryMapping.record(cycle(), ripScore: 88)
        XCTAssertEqual(r.id, "c1")
        XCTAssertEqual(r.source, .deviceButton)
        XCTAssertEqual(r.profileID, "slot-1")
        XCTAssertEqual(r.profileName, "Flavor")
        XCTAssertEqual(r.targetTempF, 518)
        XCTAssertEqual(r.boostCount, 1)
        XCTAssertEqual(r.drawCount, 3)
        XCTAssertEqual(r.ripScore, 88)
        XCTAssertTrue(r.counted)
        XCTAssertFalse(r.isCare)
        XCTAssertEqual(r.batteryUsedPercent ?? -1, 3, accuracy: 0.001)
        XCTAssertEqual(r.telemetry.count, 2, "points without a temperature are dropped")
        XCTAssertEqual(r.telemetry[1].tempF, Temperature.cToF(250), accuracy: 1e-9)
        XCTAssertEqual(r.telemetry[1].draw ?? 0, 0.6, accuracy: 0.01, "blob quantizes draw")
        XCTAssertEqual(r.notes, "")
    }

    func testGateAndCareCarryOver() {
        let short = CycleHistoryMapping.record(cycle(duration: 12))
        XCTAssertFalse(short.counted)
        XCTAssertEqual(short.notCountedReasons, [.tooShort])
        let care = CycleHistoryMapping.record(cycle(name: "Warm Q-tip"))
        XCTAssertTrue(care.isCare)
        XCTAssertFalse(care.counted, "care cycles never count")
    }

    func testRoundTripKeepsWhatTheRecordCarries() {
        let original = cycle(end: .stoppedFromTerpy, boosts: [10, 20])
        let r = CycleHistoryMapping.record(original)
        XCTAssertEqual(r.notes, "end: stoppedFromTerpy")
        let back = CycleHistoryMapping.cycle(r, isDemo: true)
        XCTAssertEqual(back.id, original.id)
        XCTAssertEqual(back.startedAt, original.startedAt)
        XCTAssertEqual(back.endReason, .stoppedFromTerpy)
        XCTAssertEqual(back.boostCount, 2)
        XCTAssertEqual(back.profile.slot, 1)
        XCTAssertTrue(back.isDemo)
        XCTAssertEqual(back.points.count, 2)
        XCTAssertEqual(back.points[1].tempC ?? 0, 250, accuracy: 0.01)
        let again = CycleHistoryMapping.record(back)
        XCTAssertEqual(again.counted, r.counted)
        XCTAssertEqual(again.boostCount, r.boostCount)
        XCTAssertEqual(again.notes, r.notes)
    }

    func testSlotIDParsing() {
        XCTAssertEqual(CycleHistoryMapping.slot(fromID: "slot-3"), 3)
        XCTAssertNil(CycleHistoryMapping.slot(fromID: "p-flavor"))
        XCTAssertNil(CycleHistoryMapping.slot(fromID: nil))
    }

    // MARK: Advanced console

    func testBrowserHidesHardBlockedPaths() {
        XCTAssertFalse(AdvancedConsolePolicy.browsablePaths.contains { SafetyPolicy.isHardBlocked($0.path) })
        XCTAssertFalse(AdvancedConsolePolicy.browsablePaths.isEmpty)
    }

    func testReadsRefuseHardBlockedPaths() {
        for p in ["/p/app/facr", "/p/htr/tun/kp", "/P//HTN/x", "/p/htn"] {
            XCTAssertThrowsError(try AdvancedConsolePolicy.checkRead(p), p)
        }
        XCTAssertNoThrow(try AdvancedConsolePolicy.checkRead(Paths.battery))
        XCTAssertThrowsError(try AdvancedConsolePolicy.checkRead("p/no/slash"))
    }

    func testAllowlistedWritesOnly() throws {
        XCTAssertNoThrow(try AdvancedConsolePolicy.checkWrite(path: Paths.stealth, value: [1], timeUnit: nil))
        XCTAssertThrowsError(try AdvancedConsolePolicy.checkWrite(path: Paths.mode, value: [7], timeUnit: nil)) {
            XCTAssertEqual($0 as? AdvancedConsolePolicy.Refusal, .modePath)
        }
        XCTAssertThrowsError(try AdvancedConsolePolicy.checkWrite(path: Paths.deleteBonds, value: [1], timeUnit: nil))
        XCTAssertThrowsError(try AdvancedConsolePolicy.checkWrite(path: "/p/app/facr", value: [1], timeUnit: nil)) {
            XCTAssertEqual($0 as? AdvancedConsolePolicy.Refusal, .hardBlocked("/p/app/facr"))
        }
        // Allowlisted but outside the safety floor.
        XCTAssertThrowsError(try AdvancedConsolePolicy.checkWrite(path: Paths.chargeLimit, value: LE.f32(20), timeUnit: nil))
        let hot = LE.f32(Float(Temperature.fToC(640)))
        XCTAssertThrowsError(try AdvancedConsolePolicy.checkWrite(path: Paths.profile(0, .temp), value: hot, timeUnit: nil))
        XCTAssertThrowsError(try AdvancedConsolePolicy.checkWrite(path: Paths.profile(0, .time), value: LE.f32(30), timeUnit: nil),
                             "time writes need a proven unit")
    }

    func testRawConsoleBlocksDangerousFrames() {
        let unit = TimeUnit.f32
        func check(_ op: Opcode, _ payload: [UInt8]) throws -> Opcode {
            try AdvancedConsolePolicy.checkRaw(opcode: op.rawValue, payload: payload, timeUnit: unit)
        }
        // Mode 10 (factory test), mode 7 (start) and any mode write: refused.
        for code: UInt8 in [10, 7, 1, 11] {
            XCTAssertThrowsError(try check(.writeShort, Payload.writeShort(path: Paths.mode, value: [code])), "mode \(code)")
        }
        XCTAssertThrowsError(try check(.writeShort, Payload.writeShort(path: "/p/app/facr", value: [1])))
        XCTAssertThrowsError(try check(.writeShort, Payload.writeShort(path: "/p/htr/tun/p", value: [1, 2, 3, 4])))
        XCTAssertThrowsError(try check(.writeShort, Payload.writeShort(path: Paths.deleteBonds, value: [1])))
        XCTAssertThrowsError(try check(.readShort, Payload.readShort(path: "/p/htn/a", maxLength: 8)))
        XCTAssertThrowsError(try check(.open, Payload.open(path: "/p/app/facr")))
        // Offset (splice) writes can't sneak a partial temperature past the floor.
        XCTAssertThrowsError(try check(.writeShort, Payload.writeShort(path: Paths.stealth, value: [1], offset: 2))) {
            XCTAssertEqual($0 as? AdvancedConsolePolicy.Refusal, .offsetWrite)
        }
        // Handle writes, auth and watch opcodes are not offered at all.
        for op in [Opcode.write, .seed, .unlock, .watch, .unwatch, .ack, .prune] {
            XCTAssertThrowsError(try check(op, [0, 0, 1]), "\(op)")
        }
        XCTAssertThrowsError(try AdvancedConsolePolicy.checkRaw(opcode: 0x99, payload: [], timeUnit: unit))
        // Temperatures still clamp even unlocked.
        let hot = LE.f32(Float(Temperature.fToC(620)))
        XCTAssertThrowsError(try check(.writeShort, Payload.writeShort(path: Paths.profile(1, .temp), value: hot)))
        // Ordinary frames pass.
        XCTAssertEqual(try? check(.readShort, Payload.readShort(path: Paths.battery, maxLength: 8)), .readShort)
        XCTAssertEqual(try? check(.writeShort, Payload.writeShort(path: Paths.stealth, value: [1])), .writeShort)
        XCTAssertEqual(try? check(.writeShort, Payload.writeShort(path: "/u/app/custom", value: [1])), .writeShort,
                       "unlocked raw writes reach non-allowlisted, non-blocked paths")
        XCTAssertEqual(try? check(.limits, []), .limits)
    }

    func testUnlockWordAndHex() {
        XCTAssertTrue(AdvancedConsolePolicy.unlockAccepted(" TERPY "))
        XCTAssertFalse(AdvancedConsolePolicy.unlockAccepted("terpy"))
        XCTAssertEqual(AdvancedConsolePolicy.parseHex("0x01, 2a FF"), [0x01, 0x2A, 0xFF])
        XCTAssertNil(AdvancedConsolePolicy.parseHex("abc"))
        XCTAssertNil(AdvancedConsolePolicy.parseHex("zz"))
        XCTAssertEqual(AdvancedConsolePolicy.hexString([0, 171]), "00 ab")
        XCTAssertTrue(AdvancedConsolePolicy.interpretations(Array("Proxy".utf8)).contains("text: \"Proxy\""))
    }
}
