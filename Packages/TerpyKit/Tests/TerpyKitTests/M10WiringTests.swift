import XCTest
@testable import TerpyKit

/// M10 cross-module wiring: Rip Score on the recorded cycle, its history mapping, and the
/// round â†’ cycle link.
final class M10WiringTests: XCTestCase {

    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func cycle(id: String, startOffset: Double, rip: Double? = nil) -> RecordedCycle {
        RecordedCycle(id: id, startedAt: t0.addingTimeInterval(startOffset), durationS: 45, source: .terpy,
                      endReason: .completed, profile: .init(slot: 1, name: "Balanced", tempF: 525, timeS: 45),
                      targetTempF: 525, peakTempF: 527, averageTempF: 520, boostOffsetsS: [], drawCount: 2,
                      batteryStartPct: 80, batteryEndPct: 78, isDemo: false,
                      telemetry: TelemetryBlob.encodeData([CyclePoint(t: 0, tempC: 30)]), ripScore: rip)
    }

    func testRipScoreSurvivesCodableAndDefaultsToNil() throws {
        let c = cycle(id: "a", startOffset: 0, rip: 82.5)
        let back = try JSONDecoder().decode(RecordedCycle.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(back.ripScore, 82.5)
        XCTAssertEqual(back, c)
        XCTAssertNil(cycle(id: "b", startOffset: 0).ripScore)
        XCTAssertNil(cycle(id: "c", startOffset: 0, rip: .nan).ripScore)
    }

    func testOldRecordWithoutRipScoreDecodes() throws {
        let c = cycle(id: "a", startOffset: 0)
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(c)) as? [String: Any])
        obj.removeValue(forKey: "ripScore")
        let data = try JSONSerialization.data(withJSONObject: obj)
        XCTAssertNil(try JSONDecoder().decode(RecordedCycle.self, from: data).ripScore)
    }

    func testHistoryMappingCarriesRipScoreBothWays() {
        let c = cycle(id: "a", startOffset: 0, rip: 71)
        let rec = CycleHistoryMapping.record(c)
        XCTAssertEqual(rec.ripScore, 71)
        XCTAssertEqual(CycleHistoryMapping.record(c, ripScore: 90).ripScore, 90)
        XCTAssertEqual(CycleHistoryMapping.cycle(rec, isDemo: false).ripScore, 71)
        // Restore no-op rule (M8): mapping the restored cycle again gives the same record.
        XCTAssertEqual(CycleHistoryMapping.record(CycleHistoryMapping.cycle(rec, isDemo: false)).ripScore, rec.ripScore)
    }

    func testLinkMatchesTheCycleTheRoundScored() {
        let link = RipScoreLink(score: 77, roundStartedAt: t0, resolvedAt: t0.addingTimeInterval(80))
        XCTAssertTrue(link.matches(cycleStartedAt: t0.addingTimeInterval(-5)))   // started in the countdown
        XCTAssertTrue(link.matches(cycleStartedAt: t0.addingTimeInterval(12)))
        XCTAssertFalse(link.matches(cycleStartedAt: t0.addingTimeInterval(-60)))  // an earlier cycle
        XCTAssertFalse(link.matches(cycleStartedAt: t0.addingTimeInterval(81)))   // after the round
        let picked = link.pick([cycle(id: "old", startOffset: -300), cycle(id: "x", startOffset: 3),
                                cycle(id: "y", startOffset: 20), cycle(id: "late", startOffset: 200)])
        XCTAssertEqual(picked?.id, "y")
        XCTAssertNil(link.pick([cycle(id: "old", startOffset: -300)]))
    }

    func testLinkClampsAndExpires() {
        let link = RipScoreLink(score: 140, roundStartedAt: t0, resolvedAt: t0.addingTimeInterval(-5))
        XCTAssertEqual(link.score, 100)
        XCTAssertEqual(link.resolvedAt, t0)
        XCTAssertEqual(RipScoreLink(score: .infinity, roundStartedAt: t0, resolvedAt: t0).score, 0)
        XCTAssertFalse(link.isExpired(at: t0.addingTimeInterval(599)))
        XCTAssertTrue(link.isExpired(at: t0.addingTimeInterval(601)))
    }
}

/// M10: the owner's never-exceed cap lowers every profile/preset/ramp limit, never raises it.
final class M10NeverExceedTests: XCTestCase {
    func testNeverExceedLowersMaxAndWarn() {
        let l = ProfileLimits.device(warnTempF: 560, neverExceedF: 540)
        XCTAssertEqual(l.maxTempF, 540)
        XCTAssertEqual(l.warnTempF, 540)
        let v = ProfileLimits.device(warnTempF: 520, neverExceedF: 540)
        XCTAssertEqual(v.warnTempF, 520)
    }

    func testNeverExceedCannotRaiseOrBreakLimits() {
        XCTAssertEqual(ProfileLimits.device(warnTempF: 560, neverExceedF: 700).maxTempF, 590)
        XCTAssertEqual(ProfileLimits.device(warnTempF: 560, neverExceedF: .nan).maxTempF, 590)
        XCTAssertEqual(ProfileLimits.device(warnTempF: 560, neverExceedF: 100).maxTempF, 350)
        XCTAssertEqual(ProfileLimits.device(warnTempF: 560).maxTempF, 590)
        XCTAssertEqual(ProfileLimits.device(warnTempF: 560).warnTempF, 560)
    }
}

/// M10 hardening: raw frames sent from outside the session can't bypass the safety floor.
final class M10RawFrameGuardTests: XCTestCase {
    private let policy = SafetyPolicy()

    private func refused(_ op: Opcode, _ payload: [UInt8], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try policy.validateRawFrame(op, payload, timeUnit: .f32), file: file, line: line)
    }

    func testAuthWatchAndHandleWritesAreRefused() {
        for op in [Opcode.seed, .unlock, .ack, .write, .watch, .unwatch, .prune] { refused(op, [0, 0, 0]) }
    }

    func testHardBlockedAndModeWritesAreRefused() {
        refused(.writeShort, Payload.writeShort(path: "/p/app/facr", value: [1]))
        refused(.writeShort, Payload.writeShort(path: "/P//htr/tun/0", value: [1]))
        refused(.writeShort, Payload.writeShort(path: "/p/htn/a", value: [1]))
        refused(.writeShort, Payload.writeShort(path: Paths.mode, value: [10]))
        refused(.writeShort, Payload.writeShort(path: Paths.mode, value: [7]))   // Start never via a raw frame
        refused(.writeShort, Payload.writeShort(path: "/u/app/ui/x", value: [1], offset: 4))
        refused(.readShort, Payload.readShort(path: "/p/app/facr", maxLength: 8))
        refused(.open, Payload.open(path: "/p/htr/tun/1"))
        refused(.statShort, Payload.statShort(path: "/p/htn/x"))
        refused(.writeShort, [0, 0])
    }

    func testOrdinaryReadsPass() throws {
        try policy.validateRawFrame(.readShort, Payload.readShort(path: Paths.mode, maxLength: 4), timeUnit: nil)
        try policy.validateRawFrame(.limits, [], timeUnit: nil)
        try policy.validateRawFrame(.statShort, Payload.statShort(path: "/u/sys/name"), timeUnit: nil)
    }
}
