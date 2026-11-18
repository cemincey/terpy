import XCTest
@testable import TerpyKit

/// N3 (§4) TerpyKit parts: personal bests, cycle recap, sound recipes/renderer, haptic specs.
final class N3MomentsTests: XCTestCase {

    // MARK: helpers

    func breakdown(_ x: Double, smooth: Double? = nil, hardPulls: Int = 0) -> RipBreakdown {
        RipBreakdown.make(fractions: ComponentFractions(timing: x, smoothness: smooth ?? x, consistency: x,
                                                        temperatureAdherence: x, efficiency: x), hardPulls: hardPulls)
    }

    func record(_ x: Double, smooth: Double? = nil, hardPulls: Int = 0, counted: Bool = true) -> FaceoffRoundRecord {
        let p = breakdown(x, smooth: smooth, hardPulls: hardPulls)
        return FaceoffRoundRecord(round: 1, player: p, playerScore: p.total, opponent: .zero, opponentScore: 0,
                                  winner: .player, botEvents: [], retaken: false, playerCounted: counted)
    }

    // MARK: personal bests

    func testFirstRoundSetsBaselines() {
        var pb = PersonalBests()
        let ev = pb.update(round: record(0.7), mode: .quick, botID: "kid-cudi")
        let kinds = ev.map(\.kind)
        XCTAssertTrue(kinds.contains(.overallScore))
        XCTAssertTrue(kinds.contains(.botScore(botID: "kid-cudi")))
        XCTAssertTrue(kinds.contains(.modeScore(.quick)))
        XCTAssertTrue(kinds.contains(.steadiness))
        XCTAssertTrue(ev.allSatisfy(\.isFirst))
        XCTAssertEqual(pb.bestScore ?? 0, 70, accuracy: 1e-9)
        XCTAssertEqual(pb.currentCleanStreak, 1)
        XCTAssertFalse(kinds.contains(.cleanStreak), "a streak of 1 is not a callout")
    }

    func testOnlyBeatenBestsAreReported() {
        var pb = PersonalBests()
        pb.update(round: record(0.7), mode: .quick, botID: "a")
        // Better against a different bot and mode: overall still beaten, per-bot/mode are first.
        let ev = pb.update(round: record(0.8), mode: .precision, botID: "b")
        XCTAssertTrue(ev.contains { $0.kind == .overallScore && $0.previous == 70 })
        XCTAssertTrue(ev.contains { $0.kind == .botScore(botID: "b") && $0.isFirst })
        // Worse round sets nothing.
        XCTAssertTrue(pb.update(round: record(0.5), mode: .quick, botID: "a").filter { $0.kind != .cleanStreak }.isEmpty)
        // Equal score is not a new best.
        XCTAssertTrue(pb.update(round: record(0.8), mode: .precision, botID: "b").filter { $0.kind != .cleanStreak }.isEmpty)
    }

    func testPerBotBestIndependentOfOverall() {
        var pb = PersonalBests()
        pb.update(round: record(0.9), mode: .quick, botID: "a")
        let ev = pb.update(round: record(0.6), mode: .quick, botID: "b")
        XCTAssertFalse(ev.contains { $0.kind == .overallScore })
        XCTAssertTrue(ev.contains { $0.kind == .botScore(botID: "b") })
        XCTAssertFalse(ev.contains { $0.kind == .modeScore(.quick) })
    }

    func testSteadinessBest() {
        var pb = PersonalBests()
        pb.update(round: record(0.5, smooth: 0.5), mode: .quick, botID: nil)
        let ev = pb.update(round: record(0.4, smooth: 0.9), mode: .quick, botID: nil)
        let s = ev.first { $0.kind == .steadiness }
        XCTAssertEqual(s?.value ?? 0, 90, accuracy: 1e-9)
        XCTAssertEqual(s?.previous ?? 0, 50, accuracy: 1e-9)
        XCTAssertNil(pb.botScores["x"])
    }

    func testCleanStreakResetsOnEaseOffWarning() {
        var pb = PersonalBests()
        pb.update(round: record(0.5), mode: .quick, botID: nil)
        let second = pb.update(round: record(0.5), mode: .quick, botID: nil)
        XCTAssertEqual(second.first { $0.kind == .cleanStreak }?.value, 2)
        XCTAssertEqual(second.first { $0.kind == .cleanStreak }?.previous, 1)
        pb.update(round: record(0.5, hardPulls: 1), mode: .quick, botID: nil)
        XCTAssertEqual(pb.currentCleanStreak, 0)
        XCTAssertEqual(pb.longestCleanStreak, 2)
        // Rebuilding a shorter streak is not a best.
        pb.update(round: record(0.5), mode: .quick, botID: nil)
        let again = pb.update(round: record(0.5), mode: .quick, botID: nil)
        XCTAssertFalse(again.contains { $0.kind == .cleanStreak })
        let third = pb.update(round: record(0.5), mode: .quick, botID: nil)
        XCTAssertEqual(third.first { $0.kind == .cleanStreak }?.value, 3)
    }

    func testUncountedRoundsAreIgnored() {
        var pb = PersonalBests()
        XCTAssertTrue(pb.update(round: record(0.9, counted: false), mode: .quick, botID: "a").isEmpty)
        XCTAssertEqual(pb, PersonalBests())
    }

    func testMatchUpdateCollapsesToOneEventPerKind() throws {
        var m = try FaceoffMatch(config: FaceoffMatchConfig(
            mode: .quick, opponent: .bot(id: "kid-cudi"), rules: .yourRules, seed: 7))
        try m.submitPlayerRound(breakdown(0.6))
        try m.submitPlayerRound(breakdown(0.8))
        var pb = PersonalBests()
        let ev = pb.update(with: m)
        let kinds = ev.map(\.kind)
        XCTAssertEqual(kinds.count, Set(kinds).count)
        let overall = ev.first { $0.kind == .overallScore }
        XCTAssertEqual(overall?.value ?? 0, 80, accuracy: 1e-9)
        XCTAssertNil(overall?.previous)
        XCTAssertNotNil(pb.botScores["kid-cudi"])
        XCTAssertFalse(ev.map(\.line).contains(""))
    }

    func testPersonalBestsCodableRoundTrip() throws {
        var pb = PersonalBests()
        pb.update(round: record(0.7), mode: .steadyHand, botID: "a")
        let back = try JSONDecoder().decode(PersonalBests.self, from: JSONEncoder().encode(pb))
        XCTAssertEqual(back, pb)
        let ev = PersonalBestEvent(kind: .botScore(botID: "a"), value: 3, previous: nil)
        XCTAssertEqual(try JSONDecoder().decode(PersonalBestEvent.self, from: JSONEncoder().encode(ev)), ev)
    }

    // MARK: cycle recap

    func cycle(points: [CyclePoint], duration: Double = 60, draws: Int = 3, peak: Double = 520,
               target: Double? = 520) -> RecordedCycle {
        RecordedCycle(startedAt: Date(timeIntervalSince1970: 1_000), durationS: duration, source: .terpy,
                      endReason: .completed,
                      profile: .init(slot: 1, name: "P", tempF: target, timeS: duration),
                      targetTempF: target, peakTempF: peak, averageTempF: nil, boostOffsetsS: [],
                      drawCount: draws, batteryStartPct: nil, batteryEndPct: nil, isDemo: false,
                      telemetry: TelemetryBlob.encodeData(points))
    }

    func testRecapTimeAtTempPeakPulls() {
        // 0–20 s cold, 20–60 s at 520 °F.
        let cF = Temperature.fToC
        var pts: [CyclePoint] = []
        for t in stride(from: 0.0, to: 60.0, by: 1.0) {
            pts.append(CyclePoint(t: t, tempC: cF(t < 20 ? 300 : 520)))
        }
        let r = CycleRecap.make(from: cycle(points: pts))
        XCTAssertEqual(r.timeAtTempS, 40, accuracy: 1.0)
        XCTAssertEqual(r.peakTempF, 520)
        XCTAssertEqual(r.pulls, 3)
        XCTAssertNil(r.steadinessPct, "no draw samples")
        XCTAssertNil(r.newBestLine)
        XCTAssertEqual(r.rows.map(\.label), ["At temperature", "Peak", "Pulls"])
    }

    func testRecapSteadinessAndNewBest() {
        let cF = Temperature.fToC
        let steady: [CyclePoint] = (0..<10).map { CyclePoint(t: Double($0), tempC: cF(520), draw: 0.5) }
        let ragged: [CyclePoint] = (0..<10).map { CyclePoint(t: Double($0), tempC: cF(520), draw: $0 % 2 == 0 ? 0.9 : 0.2) }
        let rs = CycleRecap.make(from: cycle(points: steady, duration: 10))
        let rr = CycleRecap.make(from: cycle(points: ragged, duration: 10))
        XCTAssertGreaterThan(rs.steadinessPct ?? 0, 95)
        XCTAssertLessThan(rr.steadinessPct ?? 100, rs.steadinessPct ?? 0)

        let withBest = CycleRecap.make(from: cycle(points: steady, duration: 10),
                                       bests: CycleRecapBests(timeAtTempS: 100, steadinessPct: 50, peakTempF: 600))
        XCTAssertTrue(withBest.newBestLine?.hasPrefix("New best steadiness") ?? false)
        let none = CycleRecap.make(from: cycle(points: steady, duration: 10),
                                   bests: CycleRecapBests(timeAtTempS: 100, steadinessPct: 100, peakTempF: 600))
        XCTAssertNil(none.newBestLine)

        var b = CycleRecapBests()
        b.absorb(rs)
        XCTAssertEqual(b.peakTempF, 520)
        XCTAssertNil(CycleRecap.make(from: cycle(points: steady, duration: 10), bests: b).newBestLine)
    }

    func testRecapHandlesEmptyTelemetry() {
        let r = CycleRecap.make(from: cycle(points: [], duration: 0, draws: 0, peak: 0, target: nil))
        XCTAssertEqual(r.timeAtTempS, 0)
        XCTAssertEqual(CycleRecap.clock(65), "1:05")
        XCTAssertEqual(CycleRecap.clock(-3), "0:00")
    }

    // MARK: sound

    func testEveryCueRespectsLimits() {
        XCTAssertEqual(SoundCue.allCases.count, 16)
        for cue in SoundCue.allCases {
            let r = cue.recipe
            XCTAssertLessThanOrEqual(r.gain, SoundRecipe.maxGain, "\(cue)")
            XCTAssertGreaterThan(r.gain, 0, "\(cue)")
            XCTAssertLessThanOrEqual(r.durationS, SoundRecipe.maxDurationS, "\(cue)")
            XCTAssertGreaterThan(r.durationS, 0, "\(cue)")
            for sr in [22_050.0, 44_100.0, 48_000.0] {
                let s = SoundRenderer.render(cue, sampleRate: sr)
                XCTAssertEqual(Double(s.count), (r.durationS * sr).rounded(.up), accuracy: 1, "\(cue) \(sr)")
                XCTAssertFalse(s.contains { !$0.isFinite }, "\(cue) NaN/inf")
                let peak = s.map { abs($0) }.max() ?? 0
                XCTAssertLessThanOrEqual(Double(peak), r.gain + 1e-6, "\(cue) peak")
                XCTAssertGreaterThan(Double(peak), r.gain * 0.99, "\(cue) is silent or under-scaled")
                // Starts and ends quietly (no clicks).
                XCTAssertLessThan(abs(Double(s[0])), 0.01, "\(cue) start")
                XCTAssertLessThan(abs(Double(s[s.count - 1])), 0.01, "\(cue) end")
            }
        }
    }

    func testRenderIsDeterministic() {
        for cue in SoundCue.allCases {
            XCTAssertEqual(SoundRenderer.render(cue), SoundRenderer.render(cue), "\(cue)")
        }
        // Scratch is noise: different seed gives different samples.
        var other = SoundCue.scratch.recipe
        other.noise[0].seed = 99
        XCTAssertNotEqual(SoundRenderer.render(other), SoundRenderer.render(.scratch))
    }

    func testRendererRejectsBadSampleRateAndEmptyRecipe() {
        XCTAssertTrue(SoundRenderer.render(.readyChime, sampleRate: 0).isEmpty)
        XCTAssertTrue(SoundRenderer.render(.readyChime, sampleRate: .nan).isEmpty)
        XCTAssertTrue(SoundRenderer.render(SoundRecipe(gain: 0.2, voices: [])).isEmpty)
    }

    func testGainIsCappedAndSilentRecipeStaysSilent() {
        XCTAssertEqual(SoundRecipe(gain: 5, voices: []).gain, SoundRecipe.maxGain)
        let v = SoundVoice(startS: 0, durationS: 0.1, freqHz: 440, envelope: ADSR(attack: 0.01, decay: 0.01, sustain: 0.5, release: 0.02), amp: 0)
        let s = SoundRenderer.render(SoundRecipe(gain: 0.2, voices: [v]))
        XCTAssertFalse(s.isEmpty)
        XCTAssertTrue(s.allSatisfy { $0 == 0 })
    }

    func testScratchIsBandLimitedNoise() {
        let s = SoundRenderer.render(.scratch)
        // Noise: many sign changes, not a pure low tone.
        var crossings = 0
        for i in 1..<s.count where (s[i - 1] < 0) != (s[i] < 0) { crossings += 1 }
        XCTAssertGreaterThan(crossings, s.count / 10)
        XCTAssertTrue(SoundCue.scratch.recipe.voices.isEmpty)
    }

    func testEnvelopeShape() {
        let e = ADSR(attack: 0.01, decay: 0.05, sustain: 0.4, release: 0.1)
        XCTAssertEqual(e.level(at: 0, duration: 1), 0, accuracy: 1e-9)
        XCTAssertEqual(e.level(at: 0.01, duration: 1), 1, accuracy: 1e-6)
        XCTAssertEqual(e.level(at: 0.5, duration: 1), 0.4, accuracy: 1e-9)
        XCTAssertLessThan(e.level(at: 0.99, duration: 1), 0.05)
        XCTAssertEqual(e.level(at: 1.0, duration: 1), 0)
        XCTAssertEqual(e.level(at: -1, duration: 1), 0)
    }

    // MARK: haptics

    func testHapticPatternsAreValid() {
        XCTAssertEqual(HapticPattern.all.count, 7)
        XCTAssertEqual(Set(HapticPattern.all.map(\.name)).count, 7)
        for p in HapticPattern.all {
            XCTAssertFalse(p.events.isEmpty, p.name)
            XCTAssertLessThanOrEqual(p.durationS, HapticPattern.maxDurationS, p.name)
            XCTAssertEqual(p.events.map(\.time), p.events.map(\.time).sorted(), p.name)
            for e in p.events {
                XCTAssertTrue((0...1).contains(e.intensity), p.name)
                XCTAssertTrue((0...1).contains(e.sharpness), p.name)
                XCTAssertGreaterThanOrEqual(e.time, 0)
                if e.kind == .transient { XCTAssertEqual(e.durationS, 0) } else { XCTAssertGreaterThan(e.durationS, 0) }
            }
        }
    }

    func testHapticEventClampsAndCodable() throws {
        let e = HapticEvent(kind: .transient, time: -1, durationS: 5, intensity: 3, sharpness: -2)
        XCTAssertEqual(e.time, 0)
        XCTAssertEqual(e.durationS, 0)
        XCTAssertEqual(e.intensity, 1)
        XCTAssertEqual(e.sharpness, 0)
        let p = HapticPattern.jackpot
        XCTAssertEqual(try JSONDecoder().decode(HapticPattern.self, from: JSONEncoder().encode(p)), p)
    }
}
