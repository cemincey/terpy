import XCTest
@testable import TerpyKit

/// R15 M3/M5/M6/M7: coach levers, history digest, ghost replay, one-cycle arm policy and the
/// diagnostics next step. All read recorded values; none of them touch heat or the device.
final class R15CoachGhostArmTests: XCTestCase {

    private func record(_ points: [(Double, Double, Double?)],
                        target: Double = 500,
                        draws: Int = 2,
                        peak: Double? = nil,
                        duration: Double = 60,
                        startedAt: Date = Date(timeIntervalSince1970: 1_000),
                        name: String = "Alchemy",
                        care: Bool = false,
                        rip: Double? = nil) -> SessionHistoryRecord {
        let telemetry = points.map { SessionHistoryRecord.TelemetryPoint(t: $0.0, tempF: $0.1, draw: $0.2) }
        return SessionHistoryRecord(startedAt: startedAt, durationS: duration,
                                    source: .terpy, profileName: name,
                                    targetTempF: target,
                                    peakTempF: peak ?? (points.map(\.1).max() ?? 0),
                                    drawCount: draws, ripScore: rip,
                                    isCare: care, telemetry: telemetry)
    }

    // MARK: Coach

    func testCoachNamesTheMostFrequentLever() {
        // Three cycles with an early pull, one clean cycle.
        let early = [(0.0, 80.0, nil), (5.0, 200.0, 0.6), (20.0, 492.0, 0.2), (40.0, 505.0, 0.1)] as [(Double, Double, Double?)]
        let clean = [(0.0, 80.0, nil), (20.0, 495.0, 0.1), (22.0, 500.0, 0.7), (40.0, 502.0, 0.2)] as [(Double, Double, Double?)]
        let records = [record(early), record(early), record(early), record(clean)]
        let report = CoachReport.make(from: records)
        XCTAssertEqual(report.cycles, 4)
        XCTAssertEqual(report.levers.first?.kind, .earlyPull)
        XCTAssertEqual(report.levers.first?.count, 3)
        XCTAssertTrue(report.headline?.contains("3 of your last 4") ?? false)
        XCTAssertNotNil(report.nextStep)
    }

    func testCoachSaysNothingWhenCyclesAreSteady() {
        let clean = [(0.0, 80.0, nil), (20.0, 495.0, 0.1), (22.0, 500.0, 0.7), (40.0, 502.0, 0.2)] as [(Double, Double, Double?)]
        let report = CoachReport.make(from: [record(clean), record(clean)])
        XCTAssertEqual(report.cycles, 2)
        XCTAssertTrue(report.levers.isEmpty)
        XCTAssertNil(report.headline)
    }

    func testCoachIgnoresCareAndShortCycles() {
        let early = [(0.0, 80.0, nil), (5.0, 200.0, 0.6), (20.0, 492.0, 0.2)] as [(Double, Double, Double?)]
        let report = CoachReport.make(from: [record(early, care: true),
                                              record(early, duration: 5)])
        XCTAssertEqual(report.cycles, 0)
        XCTAssertNil(report.headline)
    }

    func testHotPeakLever() {
        let hot = [(0.0, 80.0, nil), (20.0, 495.0, 0.1), (40.0, 540.0, 0.3)] as [(Double, Double, Double?)]
        let report = CoachReport.make(from: [record(hot, peak: 540)])
        XCTAssertEqual(report.levers.first?.kind, .hotPeak)
        XCTAssertTrue(report.headline?.contains("above target") ?? false)
    }

    // MARK: History digest

    func testDigestBucketsAndBests() {
        let a = record([(0.0, 80.0, nil), (40.0, 505.0, 0.2)], peak: 505, duration: 45, rip: 88)
        let b = record([(0.0, 80.0, nil), (40.0, 610.0, 0.2)], peak: 610, duration: 90, rip: 70)
        let care = record([(0.0, 80.0, nil), (40.0, 505.0, 0.2)], peak: 505, care: true)
        let digest = HistoryDigest.make(from: [a, b, care], now: Date(timeIntervalSince1970: 2_000))
        XCTAssertEqual(digest.buckets.first { $0.count > 0 }?.lowerF, 500)
        XCTAssertEqual(digest.buckets.first { $0.count > 0 }?.count, 1)
        XCTAssertEqual(digest.buckets[8].count, 1)      // 600–625
        XCTAssertEqual(digest.bestPeakF, 610)
        XCTAssertEqual(digest.bestRipScore ?? 0, 88, accuracy: 0.001)
        XCTAssertEqual(digest.longestCycleS ?? 0, 90, accuracy: 0.001)
        XCTAssertEqual(digest.weeklyHeatS, 135, accuracy: 0.001) // both counted, care excluded
    }

    func testDigestWeeklyWindow() {
        let old = record([(0.0, 80.0, nil)], peak: 500, duration: 30,
                         startedAt: Date(timeIntervalSince1970: 1_000))
        let digest = HistoryDigest.make(from: [old], now: Date(timeIntervalSince1970: 1_000 + 8 * 86_400))
        XCTAssertEqual(digest.weeklyHeatS, 0)
        XCTAssertEqual(digest.bestPeakF, 500)
    }

    // MARK: Ghost

    func testGhostInterpolatesAndPicksTheBest() {
        let weak = record([(0.0, 80.0, nil), (30.0, 500.0, 0.2), (60.0, 500.0, 0.2)],
                          peak: 500, duration: 60, startedAt: Date(timeIntervalSince1970: 1))
        let strong = record([(0.0, 80.0, nil), (20.0, 500.0, 0.2), (60.0, 500.0, 0.2)],
                            peak: 500, duration: 60, startedAt: Date(timeIntervalSince1970: 2))
        let ghost = GhostRace.best(in: [weak, strong])
        XCTAssertEqual(ghost?.points.count, 3)
        XCTAssertEqual(ghost?.timeAtTempS ?? 0, 40, accuracy: 0.001) // strong holds for 40 s
        XCTAssertEqual(ghost?.ghostTemp(at: 10) ?? 0, 290, accuracy: 0.001) // 80 → 500 over 20 s
    }

    func testGhostStanding() {
        let r = record([(0.0, 80.0, nil), (20.0, 500.0, nil), (60.0, 500.0, nil)], peak: 500, duration: 60)
        guard let ghost = GhostRace(record: r) else { return XCTFail("ghost") }
        XCTAssertEqual(ghost.standing(liveTempF: 510, elapsedS: 20), .ahead(10))
        XCTAssertEqual(ghost.standing(liveTempF: 480, elapsedS: 20), .behind(20))
        XCTAssertEqual(ghost.standing(liveTempF: 502, elapsedS: 20), .level)
        XCTAssertEqual(ghost.standing(liveTempF: nil, elapsedS: 20), .level)
    }

    // MARK: One-cycle arm

    func testArmRunsOnceThenWouldClear() {
        let arm = OneCycleRampArm(profileID: "p1", profileName: "Alchemy",
                                  curve: RampCurve(keyframes: [RampKeyframe(0, 480), RampKeyframe(60, 560)]),
                                  slot: 0)
        XCTAssertEqual(OneCycleArmPolicy.decide(arm: arm, isFaceoff: false, slot: 0), .run(arm))
    }

    func testArmNeverLeaksIntoAFaceoffRound() {
        let arm = OneCycleRampArm(profileID: "p1", profileName: "Alchemy",
                                  curve: RampCurve(keyframes: [RampKeyframe(0, 480)]))
        XCTAssertEqual(OneCycleArmPolicy.decide(arm: arm, isFaceoff: true, slot: 0), .dropFaceoff)
    }

    func testArmExpiresAndWaitsForItsSlot() {
        let old = OneCycleRampArm(profileID: "p1", profileName: "Alchemy",
                                  curve: RampCurve(keyframes: [RampKeyframe(0, 480)]),
                                  armedAt: Date(timeIntervalSince1970: 0), slot: 0)
        XCTAssertEqual(OneCycleArmPolicy.decide(arm: old, now: Date(timeIntervalSince1970: 13 * 3_600),
                                                isFaceoff: false, slot: 0), .dropExpired)
        let fresh = OneCycleRampArm(profileID: "p1", profileName: "Alchemy",
                                    curve: RampCurve(keyframes: [RampKeyframe(0, 480)]), slot: 0)
        XCTAssertEqual(OneCycleArmPolicy.decide(arm: fresh, isFaceoff: false, slot: 2), .waitForSlot)
        XCTAssertEqual(OneCycleArmPolicy.decide(arm: nil, isFaceoff: false, slot: 0), .none)
    }

    // MARK: Diagnostics advice

    func testNextStepPrefersTheFailedStage() {
        let facts = ConnectionFacts(bluetoothOn: true, deviceFound: false)
        let step = ConnectionCheck.nextStep(ConnectionCheck.evaluate(facts))
        XCTAssertEqual(step.tone, .act)
        XCTAssertEqual(step.headline, ConnectionStageID.deviceFound.title)
        XCTAssertTrue(step.detail.contains("Wake the device"))
    }

    func testNextStepWatchesTheDrawReading() {
        let facts = ConnectionFacts(bluetoothOn: true, deviceFound: true, connected: true,
                                    unlocked: true, stateReadable: true, temperatureReadable: true,
                                    drawReadingPresent: false)
        let step = ConnectionCheck.nextStep(ConnectionCheck.evaluate(facts))
        XCTAssertEqual(step.tone, .watch)
        XCTAssertEqual(step.headline, "Draw reading not seen yet")
    }

    func testNextStepDoneWhenEverythingPasses() {
        let facts = ConnectionFacts(bluetoothOn: true, deviceFound: true, connected: true,
                                    unlocked: true, stateReadable: true, temperatureReadable: true,
                                    drawReadingPresent: true)
        let step = ConnectionCheck.nextStep(ConnectionCheck.evaluate(facts))
        XCTAssertEqual(step.tone, .done)
    }

    // MARK: Chamber setup (M6 accessory model)

    func testBareChamberMatchesPearlOnlyConfig() {
        let a = InhaleMeter.Config(setup: ChamberSetup())
        let b = InhaleMeter.Config(pearls: .none)
        XCTAssertEqual(a.startConfirmS, b.startConfirmS, accuracy: 0.0001)
        XCTAssertEqual(a.mergeGapS, b.mergeGapS, accuracy: 0.0001)
        XCTAssertEqual(a.startRise, b.startRise, accuracy: 0.0001)
        XCTAssertEqual(a.pearls, .none)
    }

    func testChamberSetupWidensForAccessoriesAndStaysClamped() {
        let big = ChamberSetup(pearls: .mm6, glass: .xl, cap: .spinner)
        let config = InhaleMeter.Config(setup: big)
        XCTAssertGreaterThan(config.startConfirmS, InhaleMeter.Config(pearls: .mm6).startConfirmS)
        XCTAssertLessThanOrEqual(config.startConfirmS, ChamberSetup.confirmRange.upperBound)
        XCTAssertLessThanOrEqual(config.mergeGapS, ChamberSetup.mergeRange.upperBound)
        XCTAssertGreaterThanOrEqual(config.startRise, ChamberSetup.riseRange.lowerBound)
        XCTAssertEqual(config.pearls, .mm6)
        XCTAssertTrue(big.label.contains("6 mm pearl"))
        XCTAssertTrue(big.label.contains("spinner cap"))
    }

    func testChamberSetupNeverTouchesHeatValues() {
        // The setup only produces detector windows; there is no temperature or time in it at all.
        let setup = ChamberSetup(pearls: .mm4, glass: .dry, cap: .ball)
        XCTAssertEqual(setup.startConfirmS, 0.16 * 0.90 * 1.05, accuracy: 0.0001)
        XCTAssertEqual(setup.mergeGapS, 0.9 * 0.95 * 1.05, accuracy: 0.0001)
        XCTAssertEqual(setup.startRise, 0.08 * 1.05 * 0.98, accuracy: 0.0001)
        XCTAssertFalse(setup.isDefault)
    }
}
