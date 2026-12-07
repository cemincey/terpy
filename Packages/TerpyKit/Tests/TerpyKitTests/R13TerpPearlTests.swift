import XCTest
@testable import TerpyKit

/// R13: terp pearls widen the direct draw detector's windows. They never touch heat.
final class R13TerpPearlTests: XCTestCase {

    func testPearlTuningMovesOnlyTheDrawWindows() {
        for size in TerpPearlSize.allCases {
            let config = InhaleMeter.Config(pearls: size)
            XCTAssertEqual(config.pearls, size)
            XCTAssertEqual(config.startConfirmS, size.startConfirmS)
            XCTAssertEqual(config.mergeGapS, size.mergeGapS)
            XCTAssertEqual(config.startRise, size.startRise)
            // Heat/reporting constants are shared by every pearl size.
            XCTAssertEqual(config.minStartLevel, InhaleMeter.Config().minStartLevel)
            XCTAssertEqual(config.minPullS, InhaleMeter.Config().minPullS)
            XCTAssertEqual(config.postHoldS, InhaleMeter.Config().postHoldS)
            XCTAssertEqual(config.maxPullS, InhaleMeter.Config().maxPullS)
        }
        XCTAssertEqual(InhaleMeter.Config().pearls, .none)
        XCTAssertEqual(InhaleMeter.Config().startConfirmS, TerpPearlSize.none.startConfirmS)
    }

    func testBiggerPearlWidensConfirmationAndMerge() {
        let none = InhaleMeter.Config(pearls: .none)
        let small = InhaleMeter.Config(pearls: .mm3)
        let big = InhaleMeter.Config(pearls: .mm6)
        XCTAssertLessThan(none.startConfirmS, small.startConfirmS)
        XCTAssertLessThan(small.startConfirmS, big.startConfirmS)
        XCTAssertLessThan(none.mergeGapS, big.mergeGapS)
        XCTAssertGreaterThan(none.startRise, big.startRise)
    }

    func testPearlChatterMidPullStaysOneRip() {
        var meter = InhaleMeter(config: .init(pearls: .mm5))
        var t = 0.0
        for _ in 0..<5 { _ = meter.update(raw: 0.1, time: t); t += 0.06 }
        // A 1.2 s pull with three-sample pearl dips. The dip is deep relative to the peak but
        // comes straight back, so the merge window keeps it inside the same rip.
        for i in 0..<20 {
            let value = (i % 6 == 3) ? 0.62 : 1.0
            _ = meter.update(raw: value, time: t)
            t += 0.06
        }
        XCTAssertTrue(meter.inPull, "the pearl dips must not close the pull")
        for _ in 0..<12 { _ = meter.update(raw: 0.0, time: t); t += 0.06 }
        XCTAssertFalse(meter.inPull)
        XCTAssertEqual(meter.puffs, 1, "one rip is one pull even with pearl chatter")
        XCTAssertGreaterThanOrEqual(meter.lastPullS, 0.35)
    }

    func testPearlRattleAtRestIsNotAPull() {
        var meter = InhaleMeter(config: .init(pearls: .mm6))
        var t = 0.0
        for _ in 0..<5 { _ = meter.update(raw: 0.1, time: t); t += 0.06 }
        // A single-sample knock to the pin, then back to rest. startConfirmS rejects it.
        _ = meter.update(raw: 1.0, time: t); t += 0.06
        for _ in 0..<10 { _ = meter.update(raw: 0.12, time: t); t += 0.06 }
        XCTAssertFalse(meter.inPull)
        XCTAssertEqual(meter.puffs, 0)
    }

    func testRecorderKeepsThePearlChoiceAcrossDetectorSwitches() {
        var recorder = CycleRecorder()
        recorder.setDrawSensorMode(.direct01)
        recorder.setTerpPearls(.mm4)
        XCTAssertEqual(recorder.terpPearls, .mm4)
        recorder.setDrawSensorMode(.adaptive)
        XCTAssertEqual(recorder.terpPearls, .mm4, "switching detectors must not forget the pearl")
        recorder.setDrawSensorMode(.direct01)
        XCTAssertEqual(recorder.terpPearls, .mm4)
    }
}
