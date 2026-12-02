import XCTest
@testable import TerpyKit

final class CycleAnalyzerTests: XCTestCase {
    /// Linear ramp from `startF` to `targetF` over `heatS`, then hold with optional pulls (temperature dips).
    private func points(heatS: Double, startF: Double = 200, targetF: Double = 500, holdS: Double = 30,
                        pulls: [Double] = []) -> [CyclePoint] {
        var out: [CyclePoint] = []
        var t = 0.0
        while t < heatS {
            let f = startF + (targetF - startF) * (t / heatS)
            out.append(CyclePoint(t: t, tempC: Temperature.fToC(f)))
            t += 0.5
        }
        let end = heatS + holdS
        while t <= end {
            var f = targetF
            for p in pulls where t >= p && t < p + 4 {
                let x = t - p
                f = targetF - 25 * (x < 2 ? x / 2 : (4 - x) / 2)   // down then back up
            }
            out.append(CyclePoint(t: t, tempC: Temperature.fToC(f)))
            t += 0.5
        }
        return out
    }

    private func samples(_ heat: [Double], target: Double = 500, start: Double? = 200) -> [HeatUpSample] {
        heat.map { HeatUpSample(targetF: target, startTempF: start, heatUpS: $0) }
    }

    func testHeatUpAndTimeAtTemp() {
        let a = CycleAnalyzer.analyze(points: points(heatS: 20), targetF: 500)
        // Ready band is 10 F: threshold 490 F, reached at 96.7% of 20 s.
        XCTAssertEqual(a.heatUpS ?? 0, 19.5, accuracy: 0.6)
        XCTAssertEqual(a.timeAtTempS, 30.5, accuracy: 1.5)
        XCTAssertEqual(a.startTempF ?? 0, 200, accuracy: 0.2)
    }

    func testNeverReached() {
        let a = CycleAnalyzer.analyze(points: points(heatS: 20, targetF: 400, holdS: 5), targetF: 500)
        XCTAssertNil(a.heatUpS)
        XCTAssertEqual(a.timeAtTempS, 0)
        XCTAssertFalse(a.health.isGraded)
    }

    func testNoTargetAndEmpty() {
        let a = CycleAnalyzer.analyze(points: [], targetF: nil)
        XCTAssertNil(a.heatUpS)
        XCTAssertEqual(a.pullCount, 0)
        XCTAssertFalse(a.health.isGraded)
        XCTAssertTrue(a.health.reason.contains("no target"))
    }

    func testPullCountFromDips() {
        let p = points(heatS: 20, holdS: 60, pulls: [30, 45, 60])
        let a = CycleAnalyzer.analyze(points: p, targetF: 500)
        XCTAssertEqual(a.pullCount, 3)
        XCTAssertEqual(CycleAnalyzer.analyze(points: points(heatS: 20, holdS: 60), targetF: 500).pullCount, 0)
    }

    func testTimeAtTempDropsWhenDippingBelowBand() {
        let steady = CycleAnalyzer.analyze(points: points(heatS: 20, holdS: 60), targetF: 500)
        let dipped = CycleAnalyzer.analyze(points: points(heatS: 20, holdS: 60, pulls: [30]), targetF: 500)
        XCTAssertLessThan(dipped.timeAtTempS, steady.timeAtTempS)
    }

    func testNotEnoughDataUnderThreeCycles() {
        for n in 0..<3 {
            let h = CycleAnalyzer.grade(heatUpS: 20, targetF: 500, startTempF: 200, baseline: samples(Array(repeating: 20, count: n)))
            XCTAssertNil(h.grade)
            XCTAssertEqual(h.baselineCount, n)
            XCTAssertEqual(h.shortText, "Not enough data")
            XCTAssertTrue(h.reason.contains("Needs \(3 - n) more"))
        }
    }

    func testGradeBands() {
        let base = samples([20, 20, 20, 20])
        func g(_ s: Double) -> ChamberHealth.Grade? { CycleAnalyzer.grade(heatUpS: s, targetF: 500, startTempF: 200, baseline: base).grade }
        XCTAssertEqual(g(16), .a)
        XCTAssertEqual(g(22), .a)
        XCTAssertEqual(g(24), .b)
        XCTAssertEqual(g(28), .c)
        XCTAssertEqual(g(40), .d)
        let d = CycleAnalyzer.grade(heatUpS: 40, targetF: 500, startTempF: 200, baseline: base)
        XCTAssertEqual(d.ratio ?? 0, 2, accuracy: 1e-9)
        XCTAssertTrue(d.reason.contains("100% slower"))
        XCTAssertEqual(d.shortText, "D (estimate)")
    }

    func testBaselineOnlyUsesSimilarTargetAndStart() {
        let far = samples([10, 10, 10], target: 420)
        let warm = samples([10, 10, 10], start: 400)
        let h = CycleAnalyzer.grade(heatUpS: 30, targetF: 500, startTempF: 200, baseline: far + warm)
        XCTAssertNil(h.grade, "different target or warm start must not count")
        XCTAssertEqual(h.baselineCount, 0)
        let near = samples([20, 20, 20], target: 515)
        XCTAssertNotNil(CycleAnalyzer.grade(heatUpS: 20, targetF: 500, startTempF: 200, baseline: far + near).grade)
    }

    func testRollingWindowUsesRecentTen() {
        let old = samples(Array(repeating: 60, count: 20))
        let recent = samples(Array(repeating: 20, count: 10))
        let h = CycleAnalyzer.grade(heatUpS: 20, targetF: 500, startTempF: 200, baseline: old + recent)
        XCTAssertEqual(h.grade, .a)
        XCTAssertEqual(h.baselineCount, 10)
    }

    func testNeverReachedWithBaselineHasNoGrade() {
        let h = CycleAnalyzer.grade(heatUpS: nil, targetF: 500, startTempF: 200, baseline: samples([20, 20, 20]))
        XCTAssertNil(h.grade)
        XCTAssertTrue(h.reason.contains("never reached"))
    }

    // MARK: with recorded cycles

    private func cycle(id: String, day: Double, heatS: Double, demo: Bool = false, end: RecordedCycle.EndReason = .completed) -> RecordedCycle {
        let pts = points(heatS: heatS)
        return RecordedCycle(id: id, startedAt: Date(timeIntervalSince1970: 1_700_000_000 + day * 86_400), durationS: heatS + 30,
                             source: .terpy, endReason: end,
                             profile: .init(slot: 0, name: "x", tempF: 500, timeS: 45), targetTempF: 500, peakTempF: 500,
                             averageTempF: 500, boostOffsetsS: [], drawCount: 0, batteryStartPct: nil, batteryEndPct: nil,
                             isDemo: demo, telemetry: TelemetryBlob.encodeData(pts))
    }

    func testAnalyzeCycleGradesAgainstEarlierOnly() {
        let prior = [cycle(id: "a", day: 0, heatS: 20), cycle(id: "b", day: 1, heatS: 21), cycle(id: "c", day: 2, heatS: 19),
                     cycle(id: "later", day: 9, heatS: 5)]
        let now = cycle(id: "n", day: 3, heatS: 40)
        let a = CycleAnalyzer.analyze(cycle: now, prior: prior)
        XCTAssertEqual(a.health.baselineCount, 3, "later cycle must not count")
        XCTAssertEqual(a.health.grade, .d)
    }

    func testBaselineSkipsDemoAndEmergencyAndSelf() {
        let now = cycle(id: "n", day: 5, heatS: 20)
        let prior = [cycle(id: "n", day: 1, heatS: 20), cycle(id: "d", day: 1, heatS: 20, demo: true),
                     cycle(id: "e", day: 2, heatS: 20, end: .emergencyStop), cycle(id: "ok", day: 3, heatS: 20)]
        XCTAssertEqual(CycleAnalyzer.baseline(from: prior, before: now).count, 1)
    }

    func testRecapCarriesAnalysisAndStaysCodable() throws {
        let c = cycle(id: "n", day: 3, heatS: 20)
        let r = CycleRecap.make(from: c)
        XCTAssertNotNil(r.analysis)
        XCTAssertFalse(r.analysis?.health.isGraded ?? true)
        let data = try JSONEncoder().encode(r)
        XCTAssertEqual(try JSONDecoder().decode(CycleRecap.self, from: data), r)
        // A recap saved before this field existed still decodes.
        var obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        obj["analysis"] = nil
        let old = try JSONSerialization.data(withJSONObject: obj)
        XCTAssertNil(try JSONDecoder().decode(CycleRecap.self, from: old).analysis)
    }

    func testSummaryLinesLabelEstimate() {
        let a = CycleAnalyzer.analyze(points: points(heatS: 20), targetF: 500, baseline: samples([20, 20, 20]))
        XCTAssertEqual(a.summaryLines.count, 4)
        XCTAssertTrue(a.summaryLines.last?.contains("Estimate") ?? false)
        XCTAssertTrue(a.summaryLines.last?.contains("(estimate)") ?? false)
    }
}

final class ConnectionCheckTests: XCTestCase {
    private func allGood() -> ConnectionFacts {
        ConnectionFacts(bluetoothOn: true, deviceFound: true, connected: true, unlocked: true,
                        stateReadable: true, temperatureReadable: true, drawReadingPresent: true)
    }

    func testSevenStagesAllPass() {
        let s = ConnectionCheck.evaluate(allGood())
        XCTAssertEqual(s.map(\.stage), ConnectionStageID.allCases)
        XCTAssertEqual(s.count, 7)
        XCTAssertTrue(s.allSatisfy { $0.result == .pass && $0.advice == nil })
    }

    func testFailureBlocksLaterStagesAsUnknown() {
        var f = allGood()
        f.bluetoothOn = false
        let s = ConnectionCheck.evaluate(f)
        XCTAssertEqual(s[0].result, .fail)
        XCTAssertEqual(s[0].advice, ConnectionStageID.bluetooth.remediation)
        XCTAssertTrue(s.dropFirst().allSatisfy { $0.result == .unknown })
        XCTAssertTrue(s[1].advice?.contains("Bluetooth is on") ?? false)
    }

    func testEveryStageHasPlainRemediation() {
        for id in ConnectionStageID.allCases {
            XCTAssertGreaterThan(id.remediation.count, 20)
            var f = allGood()
            switch id {
            case .bluetooth: f.bluetoothOn = false
            case .deviceFound: f.deviceFound = false
            case .connected: f.connected = false
            case .unlocked: f.unlocked = false
            case .stateReadable: f.stateReadable = false
            case .temperatureReadable: f.temperatureReadable = false
            case .drawReading: f.drawReadingPresent = false
            }
            let s = ConnectionCheck.evaluate(f)
            XCTAssertEqual(s.first { $0.stage == id }?.result, .fail)
            XCTAssertEqual(s.first { $0.stage == id }?.advice, id.remediation)
        }
    }

    func testMissingDrawReadingFailsButBlocksNothing() {
        var f = allGood()
        f.drawReadingPresent = false
        let s = ConnectionCheck.evaluate(f)
        XCTAssertEqual(s.filter { $0.result == .fail }.map(\.stage), [.drawReading])
        XCTAssertEqual(s.filter { $0.result == .pass }.count, 6)
    }

    func testUnknownIsNotFail() {
        let s = ConnectionCheck.evaluate(ConnectionFacts(bluetoothOn: true, deviceFound: true))
        XCTAssertEqual(s[0].result, .pass)
        XCTAssertEqual(s[2].result, .unknown)
        XCTAssertFalse(s.contains { $0.result == .fail })
    }

    func testDemoPassesBluetoothAndDiscovery() {
        let s = ConnectionCheck.evaluate(ConnectionFacts(connected: true, unlocked: true, stateReadable: true,
                                                         temperatureReadable: true, drawReadingPresent: nil, isDemo: true))
        XCTAssertEqual(s.prefix(6).filter { $0.result == .pass }.count, 6)
        XCTAssertEqual(s[6].result, .unknown)
    }

    func testExportLines() {
        var f = allGood()
        f.unlocked = false
        let lines = ConnectionCheck.exportLines(ConnectionCheck.evaluate(f))
        XCTAssertEqual(lines.count, 7)
        XCTAssertTrue(lines[0].hasPrefix("PASS"))
        XCTAssertTrue(lines[3].hasPrefix("FAIL"))
        XCTAssertTrue(lines[4].hasPrefix("UNKNOWN"))
    }
}
