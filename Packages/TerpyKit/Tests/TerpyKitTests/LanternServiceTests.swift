import XCTest
@testable import TerpyKit

/// R7: the lantern service against MockPuffco with realistic refusals (ladders, fresh reads, ledger).
final class LanternServiceTests: XCTestCase {

    private func service(_ rig: Rig, memory: LanternFormatMemory = LanternFormatMemory()) -> LanternService {
        LanternService(session: rig.session, deviceKey: "test", memory: memory, sleeper: { _ in })
    }

    private func writtenPaths(_ rig: Rig, after n: Int = 0) async -> [String] {
        await rig.mock.received.dropFirst(n).filter { $0.opcode == .writeShort }.map {
            let body = Array($0.payload.dropFirst(3))
            guard let nul = body.firstIndex(of: 0) else { return "?" }
            return String(decoding: body[..<nul], as: UTF8.self)
        }
    }

    private func writtenValue(_ rig: Rig, path: String) async -> [UInt8]? {
        for f in await rig.mock.received.reversed() where f.opcode == .writeShort {
            let body = Array(f.payload.dropFirst(3))
            guard let nul = body.firstIndex(of: 0), String(decoding: body[..<nul], as: UTF8.self) == path else { continue }
            return Array(body[(nul + 1)...])
        }
        return nil
    }

    private let amber = LightColor(hex: "#ff8a3d")!
    private func solid(_ c: LightColor) -> LightingEffect { .solid(colors: [c], inhaleReactive: false) }
    private func request(_ c: LightColor, turnOn: Bool = true, advance: Bool = false) -> LanternShowRequest {
        LanternShowRequest(effect: solid(c), capability: .proxyCBOR, timeoutSeconds: 1800, turnOn: turnOn, profileSlot: 0, advanceFormat: advance)
    }

    // MARK: Order, confirmation, ledger

    func testShowWritesCmdThenTimerThenColourAndConfirms() async throws {
        let rig = try await makeRig()
        let svc = service(rig)
        let before = await rig.mock.received.count
        let o = try await svc.show(request(amber))
        XCTAssertEqual(o.confirmation, .confirmed)
        XCTAssertEqual(o.format, .cbor)
        let paths = await writtenPaths(rig, after: before)
        XCTAssertEqual(paths, [LightingPaths.lanternCommand, LightingPaths.lanternTime, LightingPaths.lanternColor])
        XCTAssertFalse(paths.contains(Paths.mode))
        let colr = await writtenValue(rig, path: LightingPaths.lanternColor)
        XCTAssertEqual(colr.map { ProxyLightingDecoder.colors(from: Data($0)) }, [amber])
    }

    func testLedgerRecordsPathBytesResultReadBackAndFormat() async throws {
        let rig = try await makeRig()
        let svc = service(rig)
        _ = try await svc.show(request(amber))
        let e = svc.ledger.entries.last { $0.kind == .write && $0.path == LightingPaths.lanternColor }
        XCTAssertEqual(e?.result, .ok)
        XCTAssertEqual(e?.readBack, "matched")
        XCTAssertEqual(e?.format, "cbor")
        XCTAssertFalse(e?.bytesHex.isEmpty ?? true)
        XCTAssertTrue(svc.ledger.exportLines().contains { $0.contains(LightingPaths.lanternColor) && $0.contains("format cbor") })
    }

    func testRefusalIsInTheLedgerWithErrno() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.cborLanternColor = .refuse
        await rig.mock.setLightingQuirks(q)
        let svc = service(rig)
        _ = try await svc.show(request(amber))
        let failed = svc.ledger.entries.first { $0.result == .failed && $0.path == LightingPaths.lanternColor }
        XCTAssertEqual(failed?.errno, 22)
        XCTAssertEqual(failed?.format, "cbor")
    }

    // MARK: Colour ladder

    func testDeviceThatIgnoresCBORFallsToLegacyAndRemembers() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.cborLanternColor = .ignore
        await rig.mock.setLightingQuirks(q)
        let svc = service(rig)
        // Something readable is on the device first, so "ignored" is visible on read-back.
        try await rig.session.applyLighting([LanternControl.color(LegacyLightingEncoder.encode(.white))])
        let o = try await svc.show(request(amber))
        XCTAssertEqual(o.confirmation, .confirmed)
        XCTAssertEqual(o.format, .legacy8)
        XCTAssertEqual(o.refusedFormats, [.cbor])
        let mem = await svc.memory
        XCTAssertEqual(mem.colorFormat["test"], .legacy8)
        // Next write starts with the remembered format: no CBOR attempt at all.
        let before = await rig.mock.received.count
        let o2 = try await svc.show(request(LightColor(hex: "#00ff00")!))
        XCTAssertEqual(o2.format, .legacy8)
        XCTAssertTrue(o2.refusedFormats.isEmpty)
        let colrWrites = await writtenPaths(rig, after: before).filter { $0 == LightingPaths.lanternColor }
        XCTAssertEqual(colrWrites.count, 1)
    }

    func testRefusedCBORWithUnreadableColourIsSentUnconfirmedInLegacy() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.cborLanternColor = .refuse; q.lanternColorReadable = false
        await rig.mock.setLightingQuirks(q)
        let svc = service(rig)
        let o = try await svc.show(request(amber))
        XCTAssertEqual(o.confirmation, .sentUnconfirmed)
        XCTAssertEqual(o.format, .legacy8)
        XCTAssertEqual(o.refusedFormats, [.cbor])
        let mem = await svc.memory
        XCTAssertEqual(mem.colorFormat["test"], .legacy8, "accepted after a refusal is remembered")
    }

    func testIgnoredCBORThatCannotBeReadBackIsUnconfirmedAndRetryAdvances() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.cborLanternColor = .ignore; q.lanternColorReadable = false
        await rig.mock.setLightingQuirks(q)
        let svc = service(rig)
        let o = try await svc.show(request(amber))
        XCTAssertEqual(o.confirmation, .sentUnconfirmed)
        XCTAssertEqual(o.format, .cbor)
        let memAfterFirst = await svc.memory
        XCTAssertNil(memAfterFirst.colorFormat["test"], "unconfirmed with no refusal is not remembered")
        let again = try await svc.show(request(amber, advance: true))
        XCTAssertEqual(again.format, .legacy8, "retry moves to the next format")
    }

    func testEveryFormatRefusedIsAFailureNotAnException() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.cborLanternColor = .refuse; q.legacyLanternColor = .refuse
        await rig.mock.setLightingQuirks(q)
        let svc = service(rig)
        let o = try await svc.show(request(amber))
        XCTAssertEqual(o.confirmation, .failed)
        XCTAssertNotNil(o.failure)
        XCTAssertTrue(o.refusedFormats.contains(.cbor) && o.refusedFormats.contains(.legacy8))
    }

    func testMirrorRebuildsTheDevicesOwnDocument() throws {
        let doc = try ProxyLightingEncoder.staticColors([.white, .black])   // what the device holds in hc/N/colr
        let wanted = LightColor(hex: "#ff0000")!
        let enc = try LanternColorLadder.encode(.mirror, effect: .solid(colors: [wanted], inhaleReactive: false), mirrorTemplate: doc)
        XCTAssertEqual(ProxyLightingDecoder.colors(from: enc!.data), [wanted, wanted])
        let orig = try CBORValue.decode(doc), new = try CBORValue.decode(enc!.data)
        XCTAssertEqual(orig[0]?[1]?[5], new[0]?[1]?[5], "offset table kept")
        XCTAssertEqual(orig[0]?[1]?.intKeys, new[0]?[1]?.intKeys)
        // A legacy template mirrors as legacy bytes with its own mode.
        let legacy = LegacyLightingEncoder.encode(.white, mode: .breathing)
        let m = try LanternColorLadder.encode(.mirror, effect: .solid(colors: [wanted], inhaleReactive: false), mirrorTemplate: legacy)
        XCTAssertEqual(LegacyLightingEncoder.decode(m!.data)?.mode, .breathing)
        XCTAssertNil(try LanternColorLadder.encode(.mirror, effect: .solid(colors: [wanted], inhaleReactive: false), mirrorTemplate: nil))
    }

    func testLadderOrderForProxyAndLegacy() {
        XCTAssertEqual(LanternColorLadder.order(capability: .proxyCBOR, remembered: nil), [.cbor, .legacy8, .mirror])
        XCTAssertEqual(LanternColorLadder.order(capability: .legacy8Byte, remembered: nil), [.legacy8, .mirror, .cbor])
        XCTAssertEqual(LanternColorLadder.order(capability: .proxyCBOR, remembered: .mirror), [.mirror, .cbor, .legacy8])
        XCTAssertEqual(LanternColorLadder.order(capability: .proxyCBOR, remembered: nil, startingAfter: .legacy8), [.mirror])
        XCTAssertEqual(LanternColorLadder.order(capability: .proxyCBOR, remembered: nil, startingAfter: .mirror), [.cbor, .legacy8, .mirror])
    }

    func testMultiColourDegradesToOneStillInLegacy() throws {
        let e = try LanternColorLadder.encode(.legacy8, effect: .solid(colors: LightingLook.sunset.colors, inhaleReactive: false), mirrorTemplate: nil)
        XCTAssertEqual(e?.degraded, true)
        XCTAssertEqual(LegacyLightingEncoder.decode(e!.data)?.color, LightingLook.sunset.colors[0])
    }

    // MARK: Fresh state

    func testStateIsReReadSoDeviceSideChangesAreNotStale() async throws {
        let rig = try await makeRig()
        let svc = service(rig)
        _ = try await svc.show(request(amber))
        // The owner turns the lantern off on the device itself.
        try await rig.session.writeShort(LightingPaths.lanternCommand, [0])
        let before = await rig.mock.received.count
        _ = try await svc.show(request(LightColor(hex: "#00ff00")!))
        let paths = await writtenPaths(rig, after: before)
        XCTAssertEqual(paths.first, LightingPaths.lanternCommand, "lantern is turned back on, not assumed on")
        // Already on: only the colour is written (the timer isn't reset by picking a colour).
        let before2 = await rig.mock.received.count
        _ = try await svc.show(request(.white))
        let second = await writtenPaths(rig, after: before2)
        XCTAssertEqual(second, [LightingPaths.lanternColor])
    }

    func testStealthOnTheDeviceIsTurnedOffBeforeTheLantern() async throws {
        let rig = try await makeRig()
        let svc = service(rig)
        try await rig.session.writeShort(LightingPaths.stealth, [1])
        let before = await rig.mock.received.count
        let o = try await svc.show(request(amber))
        let firstTwo = Array(await writtenPaths(rig, after: before).prefix(2))
        XCTAssertEqual(firstTwo, [LightingPaths.stealth, LightingPaths.lanternCommand])
        XCTAssertTrue(o.warnings.contains { $0.contains("Stealth") })
    }

    func testCommandReadBackMismatchIsWarnOnly() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.commandReadsBack = false
        await rig.mock.setLightingQuirks(q)
        let svc = service(rig)
        let o = try await svc.show(request(amber))       // must not throw
        XCTAssertEqual(o.confirmation, .confirmed)
        let cmd = svc.ledger.entries.first { $0.path == LightingPaths.lanternCommand && $0.kind == .write }
        XCTAssertEqual(cmd?.result, .warning)
        XCTAssertTrue(cmd?.readBack?.hasPrefix("differs") ?? false)
        let st = try await svc.setStealth(true)           // stealth write read-back mismatch: also no throw
        XCTAssertNotNil(st)
    }

    func testBrightnessIsReadJustBeforeWritingAndKeepsOtherBytes() async throws {
        let rig = try await makeRig()
        let svc = service(rig)
        try await rig.session.writeShort(LightingPaths.brightness, [9, 8, 128, 7])   // changed on the device
        let pct = try await svc.setBrightness(percent: 40)
        XCTAssertEqual(pct, 40)
        let v = await writtenValue(rig, path: LightingPaths.brightness)
        XCTAssertEqual(v, [9, 8, 102, 7])
    }

    func testLanternOffSkipsWriteWhenAlreadyOff() async throws {
        let rig = try await makeRig()
        let svc = service(rig)
        let before = await rig.mock.received.count
        let r = try await svc.setLanternOff()
        XCTAssertEqual(r.lanternOn, false)
        let none = await writtenPaths(rig, after: before)
        XCTAssertTrue(none.isEmpty)
    }

    // MARK: Timer

    func testTimerDetection() {
        XCTAssertEqual(LanternTimerEncoding.detect(Data(LE.f32(7200))), .float32)
        XCTAssertEqual(LanternTimerEncoding.detect(Data(LE.u32(7200 * 200))), .uint32x200)
        XCTAssertEqual(LanternTimerEncoding.detect(Data(LE.u32(0))), .ambiguous)
        XCTAssertEqual(LanternTimerEncoding.detect(Data([1, 2])), .ambiguous)
        XCTAssertEqual(LanternTimerEncoding.detect(nil), .ambiguous)
        XCTAssertEqual(LanternTimerEncoding.detect(Data(LE.u32(0xFFFF_FFFF))), .ambiguous)
    }

    func testTimerFallsBackToScaledWhenFloatIsRefusedAndIsRemembered() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.timerIsScaledUInt32 = true
        await rig.mock.setLightingQuirks(q)
        // The device's timer reads as 0 (ambiguous), so Terpy tries float32 first, is refused, then scales.
        try await rig.session.applyLighting([try LanternControl.timer(seconds: 0, encoding: .float32Seconds)])
        let svc = service(rig)
        let o = try await svc.show(request(amber))
        XCTAssertTrue(o.warnings.isEmpty)
        let v = await writtenValue(rig, path: LightingPaths.lanternTime)
        XCTAssertEqual(v, LE.u32(1800 * 200))
        let mem = await svc.memory
        XCTAssertEqual(mem.timerKind["test"], .uint32x200)
    }

    func testTimerUsesDetectedEncodingFromTheCurrentRead() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.timerIsScaledUInt32 = true
        await rig.mock.setLightingQuirks(q)
        try await rig.session.applyLighting([try LanternControl.timer(seconds: 3600, encoding: .uint32Scaled(200))])
        let svc = service(rig)
        let before = await rig.mock.received.count
        _ = try await svc.show(request(amber))
        let timerWrites = await writtenPaths(rig, after: before).filter { $0 == LightingPaths.lanternTime }
        XCTAssertEqual(timerWrites.count, 1, "detected scaled encoding first: no refused float write")
        let v = await writtenValue(rig, path: LightingPaths.lanternTime)
        XCTAssertEqual(v, LE.u32(1800 * 200))
    }

    // MARK: Detection

    func testProxyDetectionUsesMoreThanTheChamberCode() {
        XCTAssertEqual(LightingCapability.detect(LightingSignals(chamber: 4)).capability, .proxyCBOR)
        XCTAssertEqual(LightingCapability.detect(LightingSignals(chamber: 1)).capability, .legacy8Byte)
        // Chamber code says "3D" but the device itself stores CBOR colours: Proxy.
        let d = LightingCapability.detect(LightingSignals(chamber: 3, profileColorFirstByte: 0xA1))
        XCTAssertEqual(d.capability, .proxyCBOR)
        XCTAssertTrue(d.reasons.joined().contains("overruled"))
        XCTAssertEqual(LightingCapability.detect(LightingSignals(chamber: nil, profileColorFirstByte: 0xA3)).capability, .proxyCBOR)
        XCTAssertEqual(LightingCapability.detect(LightingSignals(deviceName: "My Proxy")).capability, .proxyCBOR)
        XCTAssertEqual(LightingCapability.detect(LightingSignals(chamber: nil, profileColorFirstByte: 0x00)).capability, .legacy8Byte)
        XCTAssertEqual(LightingCapability.detect(LightingSignals()).capability, .legacy8Byte)
    }

    func testDeviceInfoReadsProfileColourSignal() async throws {
        let rig = try await makeRig()
        let info = await rig.session.readDeviceInfo()
        XCTAssertEqual(info.profileColorFirstByte, 0xA1)
        XCTAssertTrue(info.isProxy)
    }

    // MARK: Restore + self test

    func testRestorePointPutsTheLanternBackAfterPhaseWrites() async throws {
        let rig = try await makeRig()
        let svc = service(rig)
        _ = try await svc.show(request(amber))
        let point = await svc.captureRestorePoint()
        XCTAssertEqual(point.lanternOn, true)
        // A phase write changes the colour…
        _ = try await svc.show(request(LightColor(hex: "#ff0000")!, turnOn: false))
        let note = try await svc.restore(point)
        XCTAssertTrue(note.contains("restored"))
        let now = await svc.read()
        XCTAssertEqual(now.colors.first, amber)
        XCTAssertEqual(now.lanternOn, true)
    }

    func testSelfTestCyclesFourColoursAndRestores() async throws {
        let rig = try await makeRig()
        let svc = service(rig)
        _ = try await svc.show(request(amber))
        try await rig.session.writeShort(LightingPaths.lanternCommand, [0])   // lantern off before the test
        let report = await svc.selfTest(capability: .proxyCBOR)
        XCTAssertEqual(report.steps.map(\.label), ["Red", "Green", "Blue", "White"])
        XCTAssertTrue(report.passed)
        XCTAssertTrue(report.steps.allSatisfy { $0.confirmation == .confirmed && $0.answer.contains("read the colour back") })
        let now = await svc.read()
        XCTAssertEqual(now.lanternOn, false, "back to off")
        XCTAssertEqual(now.colors.first, amber, "back to the previous colour")
        XCTAssertTrue(report.restoreNote.contains("restored"))
        let paths = await writtenPaths(rig)
        XCTAssertFalse(paths.contains(Paths.mode))
    }

    func testSelfTestReportsRefusalPerStepAndStops() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.cborLanternColor = .refuse; q.legacyLanternColor = .refuse
        await rig.mock.setLightingQuirks(q)
        let svc = service(rig)
        let report = await svc.selfTest(capability: .proxyCBOR)
        XCTAssertFalse(report.passed)
        XCTAssertEqual(report.steps.count, 1)
        XCTAssertEqual(report.steps[0].confirmation, .failed)
        XCTAssertTrue(report.restoreNote.hasPrefix("Stopped"))
    }

    func testSelfTestSaysSoWhenTheColourCannotBeReadBack() async throws {
        let rig = try await makeRig()
        var q = LightingQuirks(); q.lanternColorReadable = false
        await rig.mock.setLightingQuirks(q)
        let svc = service(rig)
        let report = await svc.selfTest(capability: .proxyCBOR)
        XCTAssertTrue(report.steps.allSatisfy { $0.confirmation == .sentUnconfirmed && $0.answer.contains("by eye") })
    }

    // MARK: Pure helpers

    func testHSVRoundTripAndShelf() {
        for c in [LightColor(hex: "#ff8a3d")!, .white, .black, LightColor(hex: "#00ff9c")!, LightColor(hex: "#7b2cff")!] {
            let back = LightColor(hsv: c.hsv)
            XCTAssertEqual(Int(back.r), Int(c.r), accuracy: 1); XCTAssertEqual(Int(back.g), Int(c.g), accuracy: 1)
            XCTAssertEqual(Int(back.b), Int(c.b), accuracy: 1)
        }
        XCTAssertEqual(LightColor(hsv: LightHSV(h: 120, s: 1, v: 1)), LightColor(r: 0, g: 255, b: 0))
        XCTAssertEqual(LightHSV(h: -30, s: 5, v: .nan), LightHSV(h: 330, s: 1, v: 0))

        var shelf = ColorShelf()
        for i in 0..<20 { shelf.use(LightColor(r: UInt8(i), g: 1, b: 1)) }
        XCTAssertEqual(shelf.items.count, 12)
        XCTAssertEqual(shelf.items.first?.color, LightColor(r: 19, g: 1, b: 1))
        let old = shelf.items.last!.color
        shelf.setPinned(old, true)
        for i in 30..<50 { shelf.use(LightColor(r: UInt8(i), g: 2, b: 2)) }
        XCTAssertEqual(shelf.items.count, 12)
        XCTAssertTrue(shelf.isPinned(old), "a favourite survives eviction")
        XCTAssertEqual(shelf.items.first?.color, old, "favourites first")
        shelf.use(old)
        XCTAssertEqual(shelf.items.filter { $0.color == old }.count, 1, "no duplicates")
        let restored = ColorShelf(encodedStrings: shelf.encodedStrings + ["bogus"])
        XCTAssertEqual(restored, shelf)
    }

    func testShelfAllPinnedRefusesNewColour() {
        var s = ColorShelf()
        for i in 0..<12 { s.setPinned(LightColor(r: UInt8(i), g: 0, b: 9), true) }
        s.use(LightColor(r: 200, g: 0, b: 0))
        XCTAssertEqual(s.items.count, 12)
        XCTAssertFalse(s.items.contains { $0.color == LightColor(r: 200, g: 0, b: 0) })
    }

    func testProfilePresetIdsResolve() {
        XCTAssertEqual(LightingPreset.resolve(id: "terp-glow", saved: [])?.name, "Terp glow")
        XCTAssertEqual(LightingPreset.resolve(id: "ember-breathe", saved: [])?.id, "ember-breathe")
        XCTAssertEqual(LightingPreset.resolve(id: "ember", saved: [])?.id, "look-ember")
        let mine = LightingPreset(id: "user-1", name: "Mine", phases: .uniform(.off))
        XCTAssertEqual(LightingPreset.resolve(id: "user-1", saved: [mine])?.name, "Mine")
        XCTAssertNil(LightingPreset.resolve(id: "nope", saved: [mine]))
        for id in ProfileDefaultLightingIds.all { XCTAssertNotNil(LightingPreset.resolve(id: id, saved: []), id) }
    }

    func testLightingNeverWritesTheHeaterModePath() async throws {
        let rig = try await makeRig()
        let svc = service(rig)
        _ = try await svc.show(request(amber))
        _ = try await svc.setStealth(true)
        _ = try await svc.setStealth(false)
        _ = await svc.selfTest(capability: .proxyCBOR)
        let paths = await writtenPaths(rig)
        XCTAssertTrue(paths.allSatisfy { LightingIO.isLightingPath($0) }, "\(paths)")
        let modes = await rig.mock.modeHistory
        XCTAssertTrue(modes.isEmpty)
    }
}

/// The preset ids the built-in profile presets reference (kept in step with `ProfilePreset`).
enum ProfileDefaultLightingIds { static let all = ["terp-glow", "ember-breathe"] }
