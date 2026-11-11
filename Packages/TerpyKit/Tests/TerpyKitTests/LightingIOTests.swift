import XCTest
@testable import TerpyKit

/// M6 integration: lighting writes through the real `DeviceSession` against `MockPuffco`.
final class LightingIOTests: XCTestCase {

    private func lastWrite(_ rig: Rig, path: String) async -> (flags: UInt8, value: [UInt8])? {
        for f in await rig.mock.received.reversed() where f.opcode == .writeShort {
            let body = Array(f.payload.dropFirst(3))
            guard let nul = body.firstIndex(of: 0), String(decoding: body[..<nul], as: UTF8.self) == path else { continue }
            return (f.payload[2], Array(body[(nul + 1)...]))
        }
        return nil
    }

    func testBrightnessReadModifyWriteKeepsOtherBytesAndVerifies() async throws {
        let rig = try await makeRig()
        let raw = try await rig.session.readBrightnessRaw()
        XCTAssertEqual([UInt8](raw), [255, 255, 128, 255])
        let w = try LightingBrightness.write(current: raw, percent: 40)
        let r = try await rig.session.applyLighting([w])
        XCTAssertEqual(r, [LightingWriteResult(path: LightingPaths.brightness, verification: .matched)])
        let back = try await rig.session.readBrightnessRaw()
        XCTAssertEqual([UInt8](back), [255, 255, 102, 255])
        let sent = await lastWrite(rig, path: LightingPaths.brightness)
        XCTAssertEqual(sent?.flags, 0)
    }

    func testLanternOnUsesTruncateForColorAndReadsStateBack() async throws {
        let rig = try await makeRig()
        var state = await rig.session.readLanternStealth()
        XCTAssertEqual(state, LanternStealthState())
        let color = try LightingCapability.proxyCBOR.encode(.mood(MoodSettings(mood: .disco, colors: LightingLook.aurora.colors)))!
        let writes = try state.enableLantern(color: color, timeoutSeconds: 1800)
        let results = try await rig.session.applyLighting(writes)
        XCTAssertEqual(results.map(\.path), [LightingPaths.lanternCommand, LightingPaths.lanternTime, LightingPaths.lanternColor])
        XCTAssertEqual(results.first?.verification, .matched)
        let colr = await lastWrite(rig, path: LightingPaths.lanternColor)
        XCTAssertEqual(colr?.flags, WriteFlags.truncate.rawValue)
        XCTAssertEqual(colr?.value, [UInt8](color))
        let now = await rig.session.readLanternStealth()
        XCTAssertEqual(now, LanternStealthState(lanternOn: true))
    }

    func testStealthTurnsLanternOffOnDevice() async throws {
        let rig = try await makeRig()
        var state = LanternStealthState()
        try await rig.session.applyLighting(try state.enableLantern(color: try ProxyLightingEncoder.staticColors([.white])))
        try await rig.session.applyLighting(state.enableStealth())
        let now = await rig.session.readLanternStealth()
        XCTAssertEqual(now, LanternStealthState(stealthOn: true))
        XCTAssertFalse(now.lanternOn)
    }

    func testPreviewIsTruncatedAndNotReadBack() async throws {
        let rig = try await makeRig()
        let doc = try ProxyLightingEncoder.staticColors(LightingLook.sunset.colors)
        let r = try await rig.session.applyLighting([LanternControl.preview(doc)])
        XCTAssertEqual(r.first?.verification, .skipped)
        let sent = await lastWrite(rig, path: LightingPaths.previewColor)
        XCTAssertEqual(sent?.flags, WriteFlags.truncate.rawValue)
        let reads = await rig.mock.received.filter { $0.opcode == .readShort }.map { String(decoding: $0.payload.dropFirst(4), as: UTF8.self) }
        XCTAssertFalse(reads.contains(LightingPaths.previewColor))
    }

    func testProfileColorWriteVerifies() async throws {
        let rig = try await makeRig()
        let doc = try ProxyLightingEncoder.staticColors([LightColor(hex: "#ff8a3d")!])
        let r = try await rig.session.applyLighting([LanternControl.color(doc)].map {
            LightingWrite(path: LightingPaths.profileColor(slot: 2)!, value: $0.value, truncate: true)
        })
        XCTAssertEqual(r.first?.verification, .matched)
    }

    func testNonLightingPathIsRefused() async throws {
        let rig = try await makeRig()
        do {
            try await rig.session.applyLighting([LightingWrite(path: Paths.mode, value: Data([7]), truncate: false)])
            XCTFail("mode write must be refused")
        } catch let e as TerpyError {
            guard case .unsafeWrite = e else { return XCTFail("\(e)") }
        }
        let modes = await rig.mock.modeHistory
        XCTAssertTrue(modes.isEmpty)
    }

    func testChunkingSplitsAndKeepsTruncateOnFirstChunkOnly() throws {
        let limits = DeviceLimits(maxPayload: 60, maxOpenFiles: 1, maxInFlight: 1)
        let w = LanternControl.color(Data((0..<100).map { UInt8($0) }))
        let cap = LightingIO.chunkCapacity(path: w.path, limits: limits)
        XCTAssertEqual(cap, 60 - 3 - (2 + 1 + 16 + 1))
        let chunks = try LightingIO.chunks(w, limits: limits)
        XCTAssertEqual(chunks.count, Int((100 + cap - 1) / cap))
        XCTAssertEqual(chunks.map(\.offset), stride(from: 0, to: 100, by: cap).map { UInt16($0) })
        XCTAssertEqual(chunks.first?.flags, .truncate)
        XCTAssertTrue(chunks.dropFirst().allSatisfy { $0.flags.isEmpty })
        XCTAssertEqual(chunks.flatMap(\.value), [UInt8](w.value))
        // Small values: one frame, plan flags kept.
        XCTAssertEqual(try LightingIO.chunks(LanternControl.command(on: true), limits: limits).count, 1)
        // Unknown limits use the conservative fallback; never above the ATT limit.
        XCTAssertEqual(LightingIO.chunkCapacity(path: w.path, limits: nil), 240 - 23)
        XCTAssertEqual(LightingIO.chunkCapacity(path: w.path, limits: DeviceLimits(maxPayload: 2000, maxOpenFiles: 1, maxInFlight: 1)), 512 - 23)
    }

    /// Particle moods (~600 B) go out as offset frames and arrive intact in Demo mode.
    func testParticleMoodIsChunkedAndArrivesIntact() async throws {
        let rig = try await makeRig()
        let doc = try ProxyLightingEncoder.mood(.lava, colors: LightingLook.sunset.colors, tempo: 0.5, inhaleReactive: false, density: 2)
        XCTAssertGreaterThan(doc.count, 512)
        let before = await rig.mock.received.count
        let r = try await rig.session.applyLighting([LanternControl.color(doc)])
        XCTAssertEqual(r.first?.verification, .unreadable)
        let frames = await rig.mock.received.dropFirst(before).filter { $0.opcode == .writeShort }
        XCTAssertGreaterThan(frames.count, 1)
        XCTAssertEqual(frames.first?.payload[2], WriteFlags.truncate.rawValue)
        XCTAssertTrue(frames.dropFirst().allSatisfy { $0.payload[2] == 0 })
        XCTAssertTrue(frames.allSatisfy { $0.payload.count + 3 <= 240 })
        let stored = try await rig.session.readShort(LightingPaths.lanternColor, maxLength: 2048)
        XCTAssertEqual(stored, [UInt8](doc))
    }

    func testEveryMoodEncodesWithinChunkBudget() throws {
        for mood in LightingMood.allCases {
            for look in LightingLook.builtIns where look.colors.count >= mood.minimumColors {
                for tempo in [0.0, 0.5, 1.0] {
                    for density in [mood.densityRange?.lowerBound, mood.defaultDensity, mood.densityRange?.upperBound] {
                        let doc = try ProxyLightingEncoder.mood(mood, colors: look.colors, tempo: tempo, inhaleReactive: true, density: density)
                        let chunks = try LightingIO.chunks(LanternControl.color(doc), limits: nil)
                        XCTAssertLessThanOrEqual(chunks.count, 4, "\(mood) \(look.id): \(doc.count) B")
                    }
                }
            }
        }
    }

    func testReadBackMismatchMessage() {
        let e = LightingIOError.readBackMismatch(path: LightingPaths.brightness, wrote: [1], read: [2])
        XCTAssertTrue(e.userMessage.contains("brightness"))
    }
}
