import XCTest
@testable import TerpyKit

/// R9: the semantic feedback table. One event, one plan; no event may fall through silently where
/// the owner needs confirmation, and emergency/warning moments must carry a banner.
final class R9FeedbackTests: XCTestCase {
    func testEveryEventHasAPlan() {
        let events: [FeedbackEvent] = [
            .touchDown, .dialStep, .firmTouch, .holdProgress(0.3), .confirmed,
            .startSent, .startConfirmed, .ready, .stop,
            .emergencyStop, .boost, .refused, .linkLost, .cycleSaved, .matchRoundStart,
            .matchWin, .matchLoss, .error,
        ]
        for e in events {
            let plan = FeedbackPlanner.plan(for: e)
            if plan.haptic == .none {
                XCTFail("\(e) has no haptic")
            }
            if FeedbackPlanner.isBanner(plan) {
                XCTAssertNotNil(plan.title, "\(e) banner needs a title")
                XCTAssertNotNil(plan.message, "\(e) banner needs a message")
            }
        }
    }

    func testReadyHasTheReadyPatternAndChime() {
        let plan = FeedbackPlanner.plan(for: .ready)
        XCTAssertEqual(plan.haptic, .ready)
        XCTAssertEqual(plan.sound, .readyChime)
        XCTAssertNil(plan.tone)
    }

    func testStartAndStopAreDistinct() {
        XCTAssertEqual(FeedbackPlanner.plan(for: .startSent).haptic, .firm)
        XCTAssertEqual(FeedbackPlanner.plan(for: .stop).haptic, .thud)
        XCTAssertNotEqual(FeedbackPlanner.plan(for: .startSent).haptic,
                          FeedbackPlanner.plan(for: .stop).haptic)
    }

    func testEmergencyIsTheOnlyEmergencyBanner() {
        let emergencies = [FeedbackEvent.touchDown, .startSent, .ready, .stop, .boost, .refused,
                           .linkLost, .cycleSaved, .matchRoundStart, .matchWin, .matchLoss, .error]
            .filter { FeedbackPlanner.plan(for: $0).tone == .emergency }
        XCTAssertTrue(emergencies.isEmpty)
        XCTAssertEqual(FeedbackPlanner.plan(for: .emergencyStop).tone, .emergency)
    }

    func testRefusalAndLinkLossWarn() {
        XCTAssertEqual(FeedbackPlanner.plan(for: .refused).tone, .warning)
        XCTAssertEqual(FeedbackPlanner.plan(for: .linkLost).tone, .warning)
    }

    func testCycleSavedPlaysTheDoneCue() {
        let plan = FeedbackPlanner.plan(for: .cycleSaved)
        XCTAssertEqual(plan.sound, .cycleDone)
        XCTAssertEqual(plan.haptic, .softTick)
    }

    func testHoldProgressStepsThroughFourDetents() {
        XCTAssertEqual(FeedbackPlanner.plan(for: .holdProgress(0)).haptic, .tick)
        XCTAssertEqual(FeedbackPlanner.plan(for: .holdProgress(0.25)).haptic, .tick)
        XCTAssertEqual(FeedbackPlanner.plan(for: .holdProgress(0.5)).haptic, .tick)
        XCTAssertEqual(FeedbackPlanner.plan(for: .holdProgress(0.75)).haptic, .tick)
        XCTAssertEqual(FeedbackPlanner.plan(for: .holdProgress(1)).haptic, .firm)
        // Out-of-range values are clamped, never crash.
        XCTAssertEqual(FeedbackPlanner.plan(for: .holdProgress(-3)).haptic, .tick)
        XCTAssertEqual(FeedbackPlanner.plan(for: .holdProgress(9)).haptic, .firm)
    }

    func testQuietLocalConfirmationsStayQuiet() {
        let confirmed = FeedbackPlanner.plan(for: .confirmed)
        XCTAssertEqual(confirmed.haptic, .softTick)
        XCTAssertNil(confirmed.sound, "a local save should not chime")
        XCTAssertNil(confirmed.tone, "a local save should not raise a banner")
        XCTAssertEqual(FeedbackPlanner.plan(for: .dialStep).haptic, .tick)
        XCTAssertEqual(FeedbackPlanner.plan(for: .firmTouch).haptic, .firm)
    }

    func testMatchResultsUseDifferentCues() {
        XCTAssertEqual(FeedbackPlanner.plan(for: .matchWin).sound, .matchWin)
        XCTAssertEqual(FeedbackPlanner.plan(for: .matchLoss).sound, .roundLoss)
        XCTAssertNotEqual(FeedbackPlanner.plan(for: .matchWin).haptic,
                          FeedbackPlanner.plan(for: .matchLoss).haptic)
    }

    func testBannerEventsAlwaysHaveTextForVoiceOver() {
        let events: [FeedbackEvent] = [.emergencyStop, .refused, .linkLost, .error]
        for e in events {
            let plan = FeedbackPlanner.plan(for: e)
            XCTAssertTrue(FeedbackPlanner.isBanner(plan))
            XCTAssertFalse((plan.title ?? "").isEmpty)
            XCTAssertFalse((plan.message ?? "").isEmpty)
        }
    }
}
