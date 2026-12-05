import XCTest
@testable import TerpyKit

/// R8: prescriptive cycle advice, profile tuning from history, battery estimate.
final class R8AdviceTests: XCTestCase {
    private func points(heatS: Double, startF: Double = 200, targetF: Double = 500,
                        holdS: Double = 40, draws: [(t: Double, level: Double)] = []) -> [CyclePoint] {
        var out: [CyclePoint] = []
        var t = 0.0
        while t < heatS {
            let f = startF + (targetF - startF) * (t / heatS)
            let draw = draws.filter { t >= $0.t && t < $0.t + 3 }.map(\.level).max()
            out.append(CyclePoint(t: t, tempC: Temperature.fToC(f), draw: draw))
            t += 0.5
        }
        while t <= heatS + holdS {
            let draw = draws.filter { t >= $0.t && t < $0.t + 3 }.map(\.level).max()
            out.append(CyclePoint(t: t, tempC: Temperature.fToC(targetF), draw: draw))
            t += 0.5
        }
        return out
    }

    private func cycle(points: [CyclePoint], profileTimeS: Double? = 40,
                       tempF: Double = 500, peakF: Double = 500,
                       end: RecordedCycle.EndReason = .completed,
                       source: RecordedCycle.Source = .terpy,
                       durationS: Double = 60) -> RecordedCycle {
        RecordedCycle(
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            durationS: durationS, source: source, endReason: end,
            profile: RecordedCycle.ProfileSnapshot(slot: 0, name: "Flavor", tempF: tempF, timeS: profileTimeS),
            targetTempF: tempF, peakTempF: peakF, averageTempF: tempF,
            boostOffsetsS: [], drawCount: 2, batteryStartPct: 80, batteryEndPct: 77,
            isDemo: false, telemetry: TelemetryBlob.encodeData(points))
    }

    // MARK: CycleAdvice

    func testEarlyPullIsFlaggedWithSeconds() {
        let pts = points(heatS: 20, draws: [(4, 0.7)])
        let c = cycle(points: pts)
        let a = CycleAnalyzer.analyze(cycle: c)
        let advice = CycleAdvice.make(cycle: c, analysis: a, pulls: 2, steadinessPct: 80)
        XCTAssertEqual(advice.kind, CycleAdvice.Kind.earlyPull)
        XCTAssertGreaterThan(advice.secondsEarly ?? 0, 10)
        XCTAssertNil(advice.suggestion, "Waiting for Ready is a behaviour change, not a profile edit")
    }

    func testHotPeakSuggestsLoweringTemperature() {
        let pts = points(heatS: 20, draws: [(25, 0.6)])
        let c = cycle(points: pts, peakF: 560)
        let a = CycleAnalyzer.analyze(cycle: c)
        let advice = CycleAdvice.make(cycle: c, analysis: a, pulls: 2, steadinessPct: 80)
        XCTAssertEqual(advice.kind, CycleAdvice.Kind.hotPeak)
        XCTAssertEqual(advice.suggestion, CycleAdvice.Suggestion.lowerTempF(10))
    }

    func testShortCycleSuggestsShorteningTime() {
        let pts = points(heatS: 15, holdS: 20, draws: [(20, 0.6)])
        let c = cycle(points: pts, profileTimeS: 60, end: .stoppedFromTerpy, durationS: 35)
        let a = CycleAnalyzer.analyze(cycle: c)
        let advice = CycleAdvice.make(cycle: c, analysis: a, pulls: 2, steadinessPct: 80)
        XCTAssertEqual(advice.kind, CycleAdvice.Kind.shortCycle)
        XCTAssertEqual(advice.secondsShort ?? 0, 25, accuracy: 0.01)
        XCTAssertEqual(advice.suggestion, CycleAdvice.Suggestion.shortenTimeS(25))
    }

    func testNoDrawBeatsOtherSignals() {
        let pts = points(heatS: 10, draws: [])
        let c = cycle(points: pts, peakF: 560)
        let a = CycleAnalyzer.analyze(cycle: c)
        let advice = CycleAdvice.make(cycle: c, analysis: a, pulls: 0, steadinessPct: nil)
        XCTAssertEqual(advice.kind, CycleAdvice.Kind.noDraw)
    }

    func testDeviceButtonSourceIsCarried() {
        let c = cycle(points: points(heatS: 10, draws: [(15, 0.6)]), source: .deviceButton)
        let a = CycleAnalyzer.analyze(cycle: c)
        let advice = CycleAdvice.make(cycle: c, analysis: a, pulls: 1, steadinessPct: 80)
        XCTAssertTrue(advice.fromDeviceButton)
    }

    func testSteadyCycleHasNoSuggestion() {
        let pts = points(heatS: 10, draws: [(15, 0.6), (25, 0.7), (35, 0.6)])
        let c = cycle(points: pts, peakF: 505)
        let a = CycleAnalyzer.analyze(cycle: c)
        let advice = CycleAdvice.make(cycle: c, analysis: a, pulls: 3, steadinessPct: 88)
        XCTAssertEqual(advice.kind, CycleAdvice.Kind.steady)
        XCTAssertNil(advice.suggestion)
    }

    func testAdviceSurvivesCodableRoundTrip() throws {
        let advice = CycleAdvice(kind: .hotPeak, degreesHot: 32, suggestion: .lowerTempF(10),
                                 fromDeviceButton: true)
        let data = try JSONEncoder().encode(advice)
        XCTAssertEqual(try JSONDecoder().decode(CycleAdvice.self, from: data), advice)
    }

    func testRecapCarriesAdvice() {
        let pts = points(heatS: 20, draws: [(4, 0.7)])
        let c = cycle(points: pts)
        let recap = CycleRecap.make(from: c)
        XCTAssertEqual(recap.advice?.kind, CycleAdvice.Kind.earlyPull)
    }

    // MARK: ProfileAdvisor

    private func history(_ durations: [Double], storedTimeS: Double = 60,
                         end: RecordedCycle.EndReason = .stoppedFromTerpy) -> [RecordedCycle] {
        durations.map { d in
            cycle(points: points(heatS: 15, holdS: max(5, d - 15), draws: [(20, 0.6)]),
                  profileTimeS: storedTimeS, end: end, durationS: d)
        }
    }

    func testAdvisorSuggestsShorterTimeAfterRepeatedEarlyStops() {
        let profile = RecordedCycle.ProfileSnapshot(slot: 0, name: "Flavor", tempF: 500, timeS: 60)
        let cycles = history([38, 40, 37])
        let s = ProfileAdvisor.suggest(profile: profile, cycles: cycles)
        XCTAssertEqual(s?.field, ProfileSuggestion.Field.timeS)
        XCTAssertEqual(s?.proposedValue ?? 0, 40, accuracy: 0.01)
        XCTAssertEqual(s?.sampleCount, 3)
    }

    func testAdvisorNeedsEnoughSamples() {
        let profile = RecordedCycle.ProfileSnapshot(slot: 0, name: "Flavor", tempF: 500, timeS: 60)
        XCTAssertNil(ProfileAdvisor.suggest(profile: profile, cycles: history([38, 40])))
    }

    func testAdvisorSuggestsLowerTemperatureWhenHot() {
        let profile = RecordedCycle.ProfileSnapshot(slot: 0, name: "Cloud", tempF: 520, timeS: 35)
        let cycles = (0..<3).map { _ in
            cycle(points: points(heatS: 10, draws: [(15, 0.7)]), profileTimeS: 35,
                  tempF: 520, peakF: 575, end: .completed, durationS: 35)
        }
        let s = ProfileAdvisor.suggest(profile: profile, cycles: cycles)
        XCTAssertEqual(s?.field, ProfileSuggestion.Field.tempF)
        XCTAssertEqual(s?.proposedValue ?? 0, 510, accuracy: 0.01)
    }

    // MARK: BatteryEstimate

    func testBatteryEstimateUsesMedianDrop() {
        let cycles = [3.0, 4.0, 5.0].map { drop in
            RecordedCycle(startedAt: Date(), durationS: 40, source: .terpy, endReason: .completed,
                          profile: .init(slot: 0, name: "P", tempF: 500, timeS: 40),
                          targetTempF: 500, peakTempF: 500, averageTempF: 500,
                          boostOffsetsS: [], drawCount: 1,
                          batteryStartPct: 90, batteryEndPct: 90 - drop,
                          isDemo: false, telemetry: TelemetryBlob.encodeData([]))
        }
        XCTAssertEqual(BatteryEstimate.dabsLeft(batteryPct: 40, cycles: cycles), 10)
    }

    func testBatteryEstimateNeedsHistory() {
        XCTAssertNil(BatteryEstimate.dabsLeft(batteryPct: 40, cycles: []))
        XCTAssertNil(BatteryEstimate.dabsLeft(batteryPct: 0, cycles: []))
    }

    // MARK: HeatUpEstimate

    func testHeatUpEstimateUsesSimilarTargets() {
        let cycles = [12.0, 14.0, 16.0].map { heat in
            let pts = points(heatS: heat, holdS: 10, draws: [(heat + 2, 0.6)])
            return cycle(points: pts, tempF: 500, peakF: 500, durationS: heat + 10)
        }
        XCTAssertEqual(HeatUpEstimate.typicalReadySeconds(targetF: 505, cycles: cycles) ?? 0, 13.5, accuracy: 0.6)
        XCTAssertNil(HeatUpEstimate.typicalReadySeconds(targetF: 560, cycles: cycles))
    }
}
