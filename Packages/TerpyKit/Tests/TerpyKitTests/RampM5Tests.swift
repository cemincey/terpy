import XCTest
@testable import TerpyKit

// MARK: - Curve and shapes

final class RampCurveM5Tests: XCTestCase {

    func testInterpolationModes() {
        let k = [RampKeyframe(0, 400), RampKeyframe(10, 500)]
        XCTAssertEqual(RampCurve(interpolation: .linear, keyframes: k).value(at: 5), 450)
        XCTAssertEqual(RampCurve(interpolation: .easeIn, keyframes: k).value(at: 5), 425)
        XCTAssertEqual(RampCurve(interpolation: .easeOut, keyframes: k).value(at: 5), 475)
        let step = RampCurve(interpolation: .step, keyframes: k)
        XCTAssertEqual(step.value(at: 9.99), 400)
        XCTAssertEqual(step.value(at: 10), 500)
    }

    func testValueOutsideRangeHoldsEnds() {
        let c = RampCurve(keyframes: [RampKeyframe(5, 450), RampKeyframe(20, 500)])
        XCTAssertEqual(c.value(at: 0), 450)
        XCTAssertEqual(c.value(at: 99), 500)
        XCTAssertEqual(c.value(at: .nan), 450)
        XCTAssertNil(RampCurve(keyframes: []).value(at: 1))
        XCTAssertEqual(c.durationS, 20)
    }

    func testUnsortedKeyframesAreInterpolatedInTimeOrder() {
        let c = RampCurve(keyframes: [RampKeyframe(10, 500), RampKeyframe(0, 400)])
        XCTAssertEqual(c.value(at: 5), 450)
        XCTAssertTrue(c.validated().adjustments.contains { $0.reason == .reordered })
    }

    func testSnapping() {
        let c = RampCurve(keyframes: [RampKeyframe(0.4, 497), RampKeyframe(12.6, 512.4), RampKeyframe(12.9, 523)],
                          boosts: [RampBoost(atS: 21.6)]).snapped()
        XCTAssertEqual(c.keyframes, [RampKeyframe(0, 495), RampKeyframe(13, 525)])
        XCTAssertEqual(c.boosts, [RampBoost(atS: 22)])
    }

    func testValidationClampsAndRejects() {
        let v = RampCurve(keyframes: [RampKeyframe(-3, 300), RampKeyframe(30, 600), RampKeyframe(.nan, 500)]).validated()
        XCTAssertFalse(v.isValid)
        XCTAssertEqual(v.curve.keyframes, [RampKeyframe(0, 350), RampKeyframe(30, 560)])
        XCTAssertFalse(RampCurve(keyframes: []).validated().isValid)
        let many = RampCurve(keyframes: (0..<30).map { RampKeyframe(Double($0), 500) }).validated()
        XCTAssertEqual(many.curve.keyframes.count, RampCurve.maxKeyframes)
    }

    func testCodableKeyframesAsPairs() throws {
        let c = RampCurve(interpolation: .easeOut, keyframes: [RampKeyframe(0, 480), RampKeyframe(30, 520)], boosts: [RampBoost(atS: 10)])
        let json = String(decoding: try JSONEncoder().encode(c), as: UTF8.self)
        XCTAssertTrue(json.contains("[0,480]") || json.contains("[0.0,480.0]"), json)
        XCTAssertEqual(try JSONDecoder().decode(RampCurve.self, from: Data(json.utf8)), c)
    }

    func testMinceWareShapes() {
        XCTAssertEqual(RampShape.terp.offsetF(progress: 0), -40, accuracy: 1e-9)
        XCTAssertEqual(RampShape.terp.offsetF(progress: 0.25), -40, accuracy: 1e-9)
        XCTAssertEqual(RampShape.terp.offsetF(progress: 1), 10, accuracy: 1e-9)
        XCTAssertEqual(RampShape.rise.offsetF(progress: 0), -20, accuracy: 1e-9)
        XCTAssertEqual(RampShape.rise.offsetF(progress: 1), 40, accuracy: 1e-9)
        XCTAssertEqual(RampShape.banger.offsetF(progress: 0), 40, accuracy: 1e-9)
        XCTAssertEqual(RampShape.banger.offsetF(progress: 1), -60, accuracy: 1e-9)
        XCTAssertEqual(RampShape.finish.offsetF(progress: 0.75), 0, accuracy: 1e-9)
        XCTAssertEqual(RampShape.finish.offsetF(progress: 1), 50, accuracy: 1e-9)
        XCTAssertEqual(RampShape.match(.rosin).offsetF(progress: 0), -30, accuracy: 1e-9)
        XCTAssertEqual(RampShape.match(.diamonds).offsetF(progress: 1), 40, accuracy: 1e-9)
        XCTAssertEqual(RampShape.match(.distillate).offsetF(progress: 0.5), 0, accuracy: 1e-9)
        XCTAssertEqual(RampShape.match(.shatter).offsetF(progress: 0), -10, accuracy: 1e-9)
        XCTAssertEqual(RampShape.match(.badder).offsetF(progress: 1), 15, accuracy: 1e-9)
        // Progress is clamped.
        XCTAssertEqual(RampShape.rise.offsetF(progress: 5), 40, accuracy: 1e-9)
        XCTAssertEqual(RampShape.rise.offsetF(progress: .nan), -20, accuracy: 1e-9)
    }

    func testCustomShapeClamps() {
        let s = RampShape.custom(startF: -100, endF: 100, easing: .linear, hold: 0.5)
        XCTAssertEqual(s.offsetF(progress: 0.5), -60, accuracy: 1e-9)
        XCTAssertEqual(s.offsetF(progress: 1), 60, accuracy: 1e-9)
        XCTAssertEqual(RampShape.custom(startF: 0, endF: 20, easing: .smooth, hold: 2).offsetF(progress: 0.9), 0, accuracy: 1e-9)
    }

    func testParametricTargetFormula() {
        XCTAssertEqual(ParametricRamp(shape: .rise, baseF: 500).targetF(progress: 1), 540)
        XCTAssertEqual(ParametricRamp(shape: .rise, baseF: 500, intensity: 1.5).targetF(progress: 1), 560)
        XCTAssertEqual(ParametricRamp(shape: .rise, baseF: 500, intensity: 9).clampedIntensity, 1.5)
        XCTAssertEqual(ParametricRamp(shape: .rise, baseF: 500, intensity: 0).clampedIntensity, 0.5)
        XCTAssertEqual(ParametricRamp(shape: .rise, baseF: 590).targetF(progress: 1), 560)          // ≤ warn
        XCTAssertEqual(ParametricRamp(shape: .banger, baseF: 380).targetF(progress: 1), 350)        // ≥ min
        XCTAssertEqual(ParametricRamp(shape: .rise, baseF: .nan).targetF(progress: 1), 350)
        XCTAssertEqual(ParametricRamp(shape: .rise, baseF: 500.4).targetF(progress: 0.5), 510)      // rounded
    }
}

// MARK: - Pacing and preview schedule

final class RampScheduleM5Tests: XCTestCase {

    func assertPaced(_ s: RampSchedule, _ pacing: RampPacing, ceiling: Double = 560, file: StaticString = #filePath, line: UInt = #line) {
        for w in s.writes {
            XCTAssertLessThanOrEqual(w.targetF, ceiling, file: file, line: line)
            XCTAssertGreaterThanOrEqual(w.targetF, 350, file: file, line: line)
            XCTAssertLessThan(w.targetF, 600, file: file, line: line)
        }
        for (a, b) in zip(s.writes, s.writes.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.atS - a.atS, pacing.minIntervalS - 1e-9, file: file, line: line)
            XCTAssertGreaterThanOrEqual(abs(b.targetF - a.targetF), pacing.minDeltaF, file: file, line: line)
        }
    }

    func testPacingFloors() {
        let p = RampPacing(minIntervalS: 0.1, minDeltaF: 0.5)
        XCTAssertEqual(p.minIntervalS, 0.6)
        XCTAssertEqual(p.minDeltaF, 2)
        XCTAssertEqual(RampPacing(minIntervalS: .nan, minDeltaF: .nan), .standard)
        XCTAssertEqual(RampPacing.standard.minIntervalS, 1.5)
    }

    func testBalancedPresetSchedule() {
        let curve = BuiltInPresets.preset(id: "balanced")!.ramp!
        let s = RampEngine.schedule(.curve(curve), durationS: 40)
        assertPaced(s, .standard)
        XCTAssertEqual(s.writes.first, RampScheduledWrite(atS: 0, targetF: 495))
        XCTAssertGreaterThanOrEqual(s.writes.last!.targetF, 523)
        XCTAssertTrue(s.writes.count > 5)
    }

    func testFastestPacingSchedule() {
        let curve = RampCurve(keyframes: [RampKeyframe(0, 450), RampKeyframe(20, 550)])
        let s = RampEngine.schedule(.curve(curve), durationS: 20, config: RampEngineConfig(pacing: .fastest))
        assertPaced(s, .fastest)
        XCTAssertEqual(s.writes.last!.targetF, 550, accuracy: 1.99)
    }

    func testSeededStartSkipsRedundantFirstWrite() {
        let curve = RampCurve(keyframes: [RampKeyframe(0, 495), RampKeyframe(40, 525)])
        let s = RampEngine.schedule(.curve(curve), durationS: 40, startTargetF: 495)
        XCTAssertGreaterThan(s.writes.first!.atS, 0)
    }

    func testStepCurveWritesAtTheStep() {
        let curve = BuiltInPresets.preset(id: "session")!.ramp!
        let s = RampEngine.schedule(.curve(curve), durationS: 90)
        XCTAssertEqual(s.writes.map(\.targetF), [490, 515])
        XCTAssertEqual(s.writes[1].atS, 45, accuracy: 0.11)
    }

    func testMaxVaporNeverExceedsWarnOrCutoff() {
        let curve = BuiltInPresets.preset(id: "max-vapor")!.effectiveRamp!
        let s = RampEngine.schedule(.curve(curve), durationS: 35)
        assertPaced(s, .standard)
        XCTAssertEqual(s.writes.map(\.targetF).max()!, 560, accuracy: 1.99)
        let hot = ProfileLimits(warnTempF: 590)
        let s2 = RampEngine.schedule(.curve(curve), durationS: 35, limits: hot)
        assertPaced(s2, .standard, ceiling: 590)
        XCTAssertEqual(s2.writes.map(\.targetF).max()!, 590, accuracy: 1.99)
    }

    func testBoostAllowedOnlyWithKnownDeltaUnderWarn() {
        let curve = BuiltInPresets.preset(id: "max-vapor")!.effectiveRamp!
        XCTAssertEqual(RampEngine.schedule(.curve(curve), durationS: 35).boosts, [RampScheduledBoost(atS: 22, allowed: false)])
        let ok = RampEngine.schedule(.curve(curve), durationS: 35, limits: ProfileLimits(warnTempF: 590),
                                     config: RampEngineConfig(deviceBoostDeltaF: 10))
        XCTAssertEqual(ok.boosts, [RampScheduledBoost(atS: 22, allowed: true)])
        let tooHot = RampEngine.schedule(.curve(curve), durationS: 35, limits: ProfileLimits(warnTempF: 590),
                                         config: RampEngineConfig(deviceBoostDeltaF: 30))
        XCTAssertEqual(tooHot.boosts.first?.allowed, false)
    }

    func testParametricSchedule() {
        let r = ParametricRamp(shape: .terp, baseF: 520)
        let s = RampEngine.schedule(.parametric(r), durationS: 60, config: RampEngineConfig(pacing: .fastest))
        assertPaced(s, .fastest)
        XCTAssertEqual(s.writes.first?.targetF, 480)
        XCTAssertEqual(s.writes.last!.targetF, 530, accuracy: 1.99)
    }

    func testDeterministicFuzzNeverLeavesLimits() {
        var seed: UInt64 = 0x5EED
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        for _ in 0..<200 {
            let kfs = (0..<Int(2 + next() * 6)).map { _ in RampKeyframe(next() * 120, 200 + next() * 600) }
            let interp = RampInterpolation.allCases[Int(next() * 4) % 4]
            let warn = 350 + next() * 300
            let limits = ProfileLimits(warnTempF: warn)
            let s = RampEngine.schedule(.curve(RampCurve(interpolation: interp, keyframes: kfs)), durationS: 120, limits: limits)
            assertPaced(s, .standard, ceiling: limits.rampCeilingF)
        }
    }
}

// MARK: - Governor and live engine

/// A tiny device model: the heater command follows the live target and/or the boost offset
/// only if the "firmware" honors that path.
struct HeaterSim {
    var honorsLive = true
    var honorsOffset = true
    var base: Double = 480
    var live: Double?
    var offset: Double = 0
    var actions: [RampAction] = []

    var heaterCommandF: Double {
        (honorsLive ? (live ?? base) : base) + (honorsOffset ? offset : 0)
    }

    mutating func apply(_ a: RampAction) {
        actions.append(a)
        switch a {
        case .writeLiveTarget(let f): live = f
        case .writeBoostOffset(let d): offset = d
        case .requestBoost: break
        }
    }

    /// Runs `seconds` of heating at 200 ms ticks.
    mutating func run(_ e: inout RampEngine, from start: Double = 0, seconds: Double, totalS: Double = 40) {
        let ticks = Int((seconds / 0.2).rounded())
        for i in 0...ticks {
            let t = start + Double(i) * 0.2
            for a in e.tick(RampTickInput(elapsedS: t, totalS: totalS, nowS: 1000 + t, isHeating: true,
                                          sessionTargetF: base, heaterCommandF: heaterCommandF)) {
                apply(a)
            }
        }
    }
}

final class RampEngineM5Tests: XCTestCase {

    let climb = RampCurve(keyframes: [RampKeyframe(0, 480), RampKeyframe(40, 540)])

    func testNeverActsWhenNotHeating() {
        var e = RampEngine(source: .curve(climb))
        for i in 0..<100 {
            let a = e.tick(RampTickInput(elapsedS: Double(i), totalS: 40, nowS: Double(i), isHeating: false, sessionTargetF: 480, heaterCommandF: 480))
            XCTAssertEqual(a, [])
        }
        XCTAssertEqual(e.status, .waitingForCycle)
    }

    func testLiveRampFollowsCurveThenFinishes() {
        var e = RampEngine(source: .curve(climb))
        var sim = HeaterSim()
        sim.run(&e, seconds: 40)
        XCTAssertEqual(e.mode, .live)
        XCTAssertEqual(e.status, .running(.live))
        let lives = sim.actions.compactMap { a -> Double? in if case .writeLiveTarget(let f) = a { return f }; return nil }
        XCTAssertGreaterThan(lives.count, 10)
        XCTAssertEqual(lives.last!, 540, accuracy: 1.99)   // ≥2 °F rule may leave the last 1 °F
        XCTAssertTrue(lives.allSatisfy { $0 <= 560 && $0 >= 350 })
        // Small paced steps (< 6 °F) never count for verification, so nothing fails.
        XCTAssertFalse(e.events.contains { if case .verificationFailed = $0 { return true }; return false })
        XCTAssertEqual(e.memory.preferredMode, .live)
        // Cycle ends on the device → engine finishes; nothing more is written.
        XCTAssertEqual(e.tick(RampTickInput(elapsedS: 41, totalS: 40, nowS: 1041, isHeating: false)), [])
        XCTAssertEqual(e.status, .finished)
        XCTAssertEqual(e.tick(RampTickInput(elapsedS: 42, totalS: 40, nowS: 1042, isHeating: true, sessionTargetF: 480)), [])
    }

    func testLargeLiveStepIsVerifiedAgainstHeaterCommand() {
        let step = RampCurve(interpolation: .step, keyframes: [RampKeyframe(0, 480), RampKeyframe(10, 520), RampKeyframe(40, 520)])
        var e = RampEngine(source: .curve(step))
        var sim = HeaterSim()
        sim.run(&e, seconds: 20)
        XCTAssertTrue(e.events.contains(.verified(mode: .live, requestedF: 520, heaterF: 520)))
        XCTAssertEqual(e.mode, .live)
    }

    func testLiveWritesArePaced() {
        var e = RampEngine(source: .curve(climb), config: RampEngineConfig(pacing: .fastest))
        var sim = HeaterSim()
        var stamps: [(Double, Double)] = []
        for i in 0...200 {
            let t = Double(i) * 0.2
            for a in e.tick(RampTickInput(elapsedS: t, totalS: 40, nowS: t, isHeating: true, sessionTargetF: 480, heaterCommandF: sim.heaterCommandF)) {
                sim.apply(a)
                if case .writeLiveTarget(let f) = a { stamps.append((t, f)) }
            }
        }
        for (a, b) in zip(stamps, stamps.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.0 - a.0, 0.6 - 1e-9)
            XCTAssertGreaterThanOrEqual(abs(b.1 - a.1), 2)
        }
    }

    func testFallsBackToBoostOffsetAfterTwoVerificationFailures() {
        var e = RampEngine(source: .curve(climb))
        var sim = HeaterSim(honorsLive: false, honorsOffset: true)
        sim.run(&e, seconds: 40)
        XCTAssertEqual(e.mode, .boostOffset)
        XCTAssertEqual(e.status, .running(.boostOffset))
        let fails = e.events.filter { if case .verificationFailed(mode: .live, _, _, _) = $0 { return true }; return false }
        XCTAssertEqual(fails.count, 2)
        XCTAssertTrue(e.events.contains(.switchedMode(from: .live, to: .boostOffset)))
        let offsets = sim.actions.compactMap { a -> Double? in if case .writeBoostOffset(let d) = a { return d }; return nil }
        XCTAssertFalse(offsets.isEmpty)
        XCTAssertTrue(offsets.allSatisfy { $0 <= 15 && $0 >= -60 })
        XCTAssertTrue(e.events.contains { if case .verified(mode: .boostOffset, _, _) = $0 { return true }; return false })
        XCTAssertEqual(e.memory.preferredMode, .boostOffset)

        // Next session starts in the remembered mode.
        let next = RampEngine(source: .curve(climb), memory: e.memory)
        XCTAssertEqual(next.mode, .boostOffset)
    }

    func testStopsGracefullyAfterTwoMoreFailuresAndClearsOffset() {
        var e = RampEngine(source: .curve(climb))
        var sim = HeaterSim(honorsLive: false, honorsOffset: false)
        sim.run(&e, seconds: 40)
        XCTAssertEqual(e.mode, .none)
        XCTAssertEqual(e.status, .stopped(.verificationFailed))
        XCTAssertTrue(e.events.contains(.switchedMode(from: .boostOffset, to: .none)))
        XCTAssertEqual(sim.actions.last, .writeBoostOffset(0))   // clean-up, not a stop
        XCTAssertFalse(sim.actions.contains(.requestBoost))
        XCTAssertEqual(e.memory.preferredMode, .live)            // probe again next time
        // After stopping, the engine stays quiet while the session continues.
        let before = sim.actions.count
        sim.run(&e, from: 40, seconds: 10)
        XCTAssertEqual(sim.actions.count, before)
    }

    func testSmallRequestsDoNotCountForVerification() {
        // A flat-ish curve never asks for > 6 °F: no verification failures, stays live.
        var e = RampEngine(source: .curve(RampCurve(keyframes: [RampKeyframe(0, 480), RampKeyframe(40, 484)])))
        var sim = HeaterSim(honorsLive: false, honorsOffset: false)
        sim.run(&e, seconds: 40)
        XCTAssertEqual(e.mode, .live)
        XCTAssertTrue(e.events.isEmpty)
    }

    func testTwoRefusedWritesSwitchMode() {
        var e = RampEngine(source: .curve(climb))
        e.didPerform(.writeLiveTarget(500), accepted: false, atS: 0)
        XCTAssertEqual(e.mode, .live)
        _ = e.tick(RampTickInput(elapsedS: 0, totalS: 40, nowS: 0, isHeating: true, sessionTargetF: 480))
        e.didPerform(.writeLiveTarget(500), accepted: false, atS: 1)
        XCTAssertEqual(e.mode, .boostOffset)
        e.didPerform(.writeBoostOffset(5), accepted: false, atS: 2)
        e.didPerform(.writeBoostOffset(5), accepted: false, atS: 3)
        XCTAssertEqual(e.status, .stopped(.verificationFailed))
    }

    func testLearnedBoostCapTightensOffsets() {
        var e = RampEngine(source: .curve(climb), memory: RampGovernorMemory(preferredMode: .boostOffset))
        e.observeBoostOffsetReadBack(requestedDeltaF: 15, readDeltaF: 8, atS: 0)
        XCTAssertEqual(e.memory.boostCapUpF, 8)
        var sim = HeaterSim()
        sim.run(&e, seconds: 40)
        let offsets = sim.actions.compactMap { a -> Double? in if case .writeBoostOffset(let d) = a { return d }; return nil }
        XCTAssertEqual(offsets.max(), 8)
        // Caps only tighten.
        e.observeBoostOffsetReadBack(requestedDeltaF: 15, readDeltaF: 12, atS: 1)
        XCTAssertEqual(e.memory.boostCapUpF, 8)
        e.observeBoostOffsetReadBack(requestedDeltaF: -60, readDeltaF: -40, atS: 1)
        XCTAssertEqual(e.memory.boostCapDownF, 40)
    }

    func testBoostOffsetRespectsCeilingFromBase() {
        let g = RampGovernor()
        XCTAssertEqual(g.boostDelta(desiredF: 600, baseF: 555, limits: .default), 5)   // 555 + 5 = 560 ceiling
        XCTAssertEqual(g.boostDelta(desiredF: 300, baseF: 400, limits: .default), -50) // floor 350
        XCTAssertEqual(g.boostDelta(desiredF: 520, baseF: 500, limits: .default), 15)  // cap +15
        XCTAssertLessThanOrEqual(g.boostDelta(desiredF: 600, baseF: 580, limits: .default), 0)
        XCTAssertEqual(RampGovernorMemory(boostCapUpF: 99, boostCapDownF: .nan).boostCapUpF, 15)
    }

    func testLinkLossStopsAndEnablesSafeModeNextTime() {
        var e = RampEngine(source: .curve(climb))
        var sim = HeaterSim()
        sim.run(&e, seconds: 5)
        e.linkLost(atS: 1005)
        XCTAssertEqual(e.status, .stopped(.linkLost))
        XCTAssertTrue(e.memory.safeMode)
        XCTAssertTrue(e.log.contains { $0.message.contains("ramp interrupted") })
        XCTAssertEqual(e.tick(RampTickInput(elapsedS: 6, totalS: 40, nowS: 1006, isHeating: true, sessionTargetF: 480)), [])
        let next = RampEngine(source: .curve(climb), config: RampEngineConfig(pacing: .fastest), memory: e.memory)
        XCTAssertEqual(next.pacer.pacing, .safe)
    }

    func testCancelClearsActiveOffset() {
        var e = RampEngine(source: .curve(climb), memory: RampGovernorMemory(preferredMode: .boostOffset))
        var sim = HeaterSim()
        sim.run(&e, seconds: 10)
        XCTAssertNotEqual(e.activeBoostOffsetF, 0)
        XCTAssertEqual(e.cancel(atS: 1011), [.writeBoostOffset(0)])
        XCTAssertEqual(e.status, .stopped(.cancelled))
        XCTAssertEqual(e.cancel(atS: 1012), [])
    }

    func testScheduledBoostFiresOnceWhenAllowed() {
        let curve = RampCurve(keyframes: [RampKeyframe(0, 500), RampKeyframe(35, 520)], boosts: [RampBoost(atS: 22)])
        var e = RampEngine(source: .curve(curve), config: RampEngineConfig(deviceBoostDeltaF: 10))
        var sim = HeaterSim(base: 500)
        sim.run(&e, seconds: 35, totalS: 35)
        XCTAssertEqual(sim.actions.filter { $0 == .requestBoost }.count, 1)

        var hot = RampEngine(source: .curve(curve), config: RampEngineConfig(deviceBoostDeltaF: 50))
        var sim2 = HeaterSim(base: 500)
        sim2.run(&hot, seconds: 35, totalS: 35)
        XCTAssertFalse(sim2.actions.contains(.requestBoost))   // 515 + 50 > warn 560
    }

    func testBoostMissedWhenJoiningLate() {
        let curve = RampCurve(keyframes: [RampKeyframe(0, 500), RampKeyframe(35, 520)], boosts: [RampBoost(atS: 5)])
        var e = RampEngine(source: .curve(curve), config: RampEngineConfig(deviceBoostDeltaF: 10))
        var sim = HeaterSim(base: 500)
        sim.run(&e, from: 20, seconds: 10, totalS: 35)   // "ramp follows the slot" joined at 20 s
        XCTAssertFalse(sim.actions.contains(.requestBoost))
    }

    func testParametricLiveRunUsesProgress() {
        var e = RampEngine(source: .parametric(ParametricRamp(shape: .rise, baseF: 500)))
        var sim = HeaterSim(base: 500)
        sim.run(&e, seconds: 60, totalS: 60)
        let lives = sim.actions.compactMap { a -> Double? in if case .writeLiveTarget(let f) = a { return f }; return nil }
        XCTAssertEqual(lives.first, 480)
        XCTAssertEqual(lives.last!, 540, accuracy: 1.99)
    }

    func testLogIsCapped() {
        var e = RampEngine(source: .curve(climb), config: RampEngineConfig(pacing: .fastest, maxLogEntries: 10))
        var sim = HeaterSim()
        sim.run(&e, seconds: 40)
        XCTAssertLessThanOrEqual(e.log.count, 10)
    }

    // MARK: Sink

    actor RecordingSink: RampSink {
        var live: [Double] = []
        var offsets: [Double] = []
        var boosts = 0
        let refuseLive: Bool
        init(refuseLive: Bool) { self.refuseLive = refuseLive }
        struct Refused: Error {}
        func writeLiveTarget(_ tempF: Double) async throws {
            if refuseLive { throw Refused() }
            live.append(tempF)
        }
        func writeBoostOffset(_ deltaF: Double) async throws { offsets.append(deltaF) }
        func requestBoost() async throws { boosts += 1 }
    }

    func testStepAgainstSinkHandlesRefusals() async {
        var e = RampEngine(source: .curve(climb), config: RampEngineConfig(pacing: .fastest))
        let sink = RecordingSink(refuseLive: true)
        for i in 0...100 {
            let t = Double(i) * 0.2
            await e.step(RampTickInput(elapsedS: t, totalS: 40, nowS: t, isHeating: true, sessionTargetF: 480), sink: sink)
        }
        XCTAssertEqual(e.mode, .boostOffset)
        let offsets = await sink.offsets
        XCTAssertFalse(offsets.isEmpty)
        let live = await sink.live
        XCTAssertTrue(live.isEmpty)
    }

    func testStepAgainstSinkHappyPath() async {
        var e = RampEngine(source: .curve(climb))
        let sink = RecordingSink(refuseLive: false)
        for i in 0...200 {
            let t = Double(i) * 0.2
            await e.step(RampTickInput(elapsedS: t, totalS: 40, nowS: t, isHeating: true, sessionTargetF: 480), sink: sink)
        }
        let live = await sink.live
        XCTAssertEqual(live.last!, 540, accuracy: 1.99)
        XCTAssertTrue(live.allSatisfy { $0 <= 560 })
    }
}
