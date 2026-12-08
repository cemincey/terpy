import XCTest
@testable import TerpyKit

/// R15 M2/M4: the chamber check grades one recorded cycle, drift compares two, Compare averages a
/// profile. All of it reads recorded telemetry; none of it touches heat or the device.
final class R15ChamberCheckTests: XCTestCase {

    private func record(points: [(Double, Double, Double?)],
                        target: Double = 500, draws: Int = 2) -> SessionHistoryRecord {
        let telemetry = points.map { SessionHistoryRecord.TelemetryPoint(t: $0.0, tempF: $0.1, draw: $0.2) }
        return SessionHistoryRecord(startedAt: Date(timeIntervalSince1970: 1_000),
                                    durationS: 45, profileName: "Alchemy",
                                    targetTempF: target,
                                    peakTempF: points.map(\.1).max() ?? 0,
                                    drawCount: draws, telemetry: telemetry)
    }

    func testHeatUpIsTheFirstSampleInsideTheBand() {
        let r = record(points: [(0, 80, nil), (10, 300, nil), (20, 492, nil), (30, 480, nil), (40, 505, nil)])
        let check = ChamberCheckRecord.make(from: r)
        // Ready band is 10 °F, so 492 is the first sample inside a 500 °F target; 480 is not.
        XCTAssertEqual(check.heatUpS, 20)
        XCTAssertEqual(check.peakF, 505)
        XCTAssertTrue(check.hasData)
        XCTAssertEqual(check.sampleCount, 5)
    }

    func testOvershootAndGrade() {
        let quick = ChamberCheckRecord(at: Date(), targetF: 500, peakF: 506, heatUpS: 30, sampleCount: 4)
        XCTAssertEqual(quick.overshootF, 6, accuracy: 0.001)
        XCTAssertEqual(quick.grade, .a)

        let slow = ChamberCheckRecord(at: Date(), targetF: 500, peakF: 540, heatUpS: 120, sampleCount: 4)
        XCTAssertEqual(slow.grade, .d)

        let unknown = ChamberCheckRecord(at: Date(), targetF: 500, peakF: 500, heatUpS: nil, sampleCount: 0)
        XCTAssertNil(unknown.grade)
        XCTAssertFalse(unknown.hasData)
    }

    func testDrawSpanUsesRestAndPeakPercentiles() {
        // 10 draws: 8 at rest 0.05, one 0.6, one 0.9. Rest p20 = 0.05, peak p95 = 0.9.
        var pts: [(Double, Double, Double?)] = []
        for i in 0..<8 { pts.append((Double(i), 400, 0.05)) }
        pts.append((9, 400, 0.6))
        pts.append((10, 400, 0.9))
        let check = ChamberCheckRecord.make(from: record(points: pts))
        XCTAssertEqual(check.drawRest ?? -1, 0.05, accuracy: 0.001)
        XCTAssertEqual(check.drawPeak ?? -1, 0.9, accuracy: 0.001)
        XCTAssertEqual(check.drawSpan ?? -1, 0.85, accuracy: 0.001)
    }

    func testNoDrawsMeansNoSpan() {
        let check = ChamberCheckRecord.make(from: record(points: [(0, 90, nil), (30, 500, nil)]))
        XCTAssertNil(check.drawSpan)
    }

    func testDriftNamesSlowerHeatAndWeakerPulls() {
        let previous = ChamberCheckRecord(at: Date(timeIntervalSince1970: 1), targetF: 500, peakF: 505,
                                          heatUpS: 30, drawRest: 0.05, drawPeak: 0.85, sampleCount: 10)
        let now = ChamberCheckRecord(at: Date(timeIntervalSince1970: 2), targetF: 500, peakF: 505,
                                     heatUpS: 45, drawRest: 0.05, drawPeak: 0.35, sampleCount: 10)
        let drift = ChamberCheckRecord.drift(now: now, previous: previous)
        XCTAssertEqual(drift.heatUpRatio ?? 0, 1.5, accuracy: 0.001)
        XCTAssertTrue(drift.isWorse)
        XCTAssertEqual(drift.notes.count, 2)
        XCTAssertTrue(drift.notes[0].contains("50 % slower"))
        XCTAssertTrue(drift.notes[1].contains("weaker"))
    }

    func testDriftSaysNothingForSmallChanges() {
        let previous = ChamberCheckRecord(at: Date(timeIntervalSince1970: 1), targetF: 500, peakF: 505,
                                          heatUpS: 30, drawRest: 0.05, drawPeak: 0.8, sampleCount: 10)
        let now = ChamberCheckRecord(at: Date(timeIntervalSince1970: 2), targetF: 500, peakF: 505,
                                     heatUpS: 31, drawRest: 0.05, drawPeak: 0.78, sampleCount: 10)
        let drift = ChamberCheckRecord.drift(now: now, previous: previous)
        XCTAssertFalse(drift.hasAnythingToSay)
        XCTAssertFalse(drift.isWorse)
    }

    func testCompareAveragesOnlyCountedSessions() {
        let a = record(points: [(0, 470, nil)], target: 480, draws: 4)
        let b = record(points: [(0, 470, nil)], target: 480, draws: 2)
        var care = record(points: [(0, 470, nil)], target: 480, draws: 99)
        care.isCare = true
        let stats = SessionCompare.stats(name: "Alchemy", records: [a, b, care])
        XCTAssertEqual(stats?.sessions, 2)
        XCTAssertEqual(stats?.avgDraws ?? 0, 3, accuracy: 0.001)
        XCTAssertEqual(stats?.avgPeakF ?? 0, 470, accuracy: 0.001)
        XCTAssertEqual(SessionCompare.names(in: [a, b, care]), ["Alchemy"])
    }

    func testCompareNeedsACountedSession() {
        var care = record(points: [(0, 400, nil)])
        care.isCare = true
        XCTAssertNil(SessionCompare.stats(name: "Alchemy", records: [care]))
        XCTAssertTrue(SessionCompare.names(in: [care]).isEmpty)
    }
}
