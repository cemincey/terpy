import XCTest
@testable import TerpyKit

/// Frame and value encodings against hand-built vectors derived from the documented wire
/// format (research 02 §3.5, 03 §A.4). Hex is written field by field so each byte is checkable.
final class GoldenVectorTests: XCTestCase {

    private func hex(_ s: String) -> [UInt8] { Hex.bytes(s)! }
    private func ascii(_ s: String) -> String { Hex.string(Array(s.utf8)) }

    // MARK: Framing

    func testReadShortStateFrame() {
        let f = CommandFrame(seq: 1, opcode: .readShort, payload: Payload.readShort(path: Paths.state, maxLength: 1))
        // seq 0100 | op 10 | offset 0000 | maxLen 0100 | "/p/app/stat/id"
        XCTAssertEqual(Hex.string(f.bytes), "0100" + "10" + "0000" + "0100" + "2f702f6170702f737461742f6964")
    }

    func testWriteShortStopFrame() {
        let f = CommandFrame(seq: 0x1234, opcode: .writeShort, payload: Payload.writeShort(path: Paths.mode, value: [8]))
        // seq 3412 | op 11 | offset 0000 | flags 00 | "/p/app/mc" | 00 | 08
        XCTAssertEqual(Hex.string(f.bytes), "3412" + "11" + "0000" + "00" + ascii("/p/app/mc") + "00" + "08")
    }

    func testWriteShortTruncateFlag() {
        let p = Payload.writeShort(path: Paths.profile(2, .name), value: Array("Rosin".utf8), flags: .truncate)
        XCTAssertEqual(Hex.string(p), "0000" + "04" + ascii("/u/app/hc/2/name") + "00" + ascii("Rosin"))
        XCTAssertEqual(WriteFlags([.create, .exclude, .truncate]).rawValue, 7)
    }

    func testWatchPayloadMatchesOfficialParams() {
        // [handle 5][period 250][ackTimeout 500 ms → 400 ticks][offset 0][size 4]
        XCTAssertEqual(Hex.string(Payload.watch(handle: 5, size: 4)!), "0500" + "fa00" + "9001" + "0000" + "0400")
        XCTAssertNil(Payload.watch(handle: 1, size: 256))
    }

    func testOtherPayloads() {
        XCTAssertEqual(Hex.string(Payload.prune(sticky: true, timeoutMs: 500)), "01" + "9001")
        XCTAssertEqual(Hex.string(Payload.ack([(0x0102, 0), (0x0103, 0)])), "020100" + "030100")
        XCTAssertEqual(Hex.string(Payload.open(path: "/p/app/htr/temp")), "00" + ascii("/p/app/htr/temp"))
        XCTAssertEqual(Hex.string(Payload.read(handle: 3, maxLength: 4)), "0300" + "0000" + "04")
        XCTAssertEqual(Hex.string(Payload.statShort(path: "/u/sys/name")), ascii("/u/sys/name"))
        XCTAssertEqual(Hex.string(CommandFrame(seq: 2, opcode: .seed).bytes), "0200" + "00")
    }

    func testOpcodeMapIsTheOfficialOne() {
        let expected: [Opcode: UInt8] = [.seed: 0x00, .unlock: 0x01, .limits: 0x02, .ack: 0x03,
                                         .readShort: 0x10, .writeShort: 0x11, .statShort: 0x12,
                                         .open: 0x20, .read: 0x21, .write: 0x22, .watch: 0x23,
                                         .unwatch: 0x24, .stat: 0x25, .close: 0x26, .prune: 0x27]
        XCTAssertEqual(Opcode.allCases.count, expected.count)
        for (op, raw) in expected { XCTAssertEqual(op.rawValue, raw, "\(op)") }
    }

    func testSequenceWrapsAndSkipsZero() {
        var s = SequenceCounter(last: 0xFFFE)
        XCTAssertEqual(s.next(), 0xFFFF)
        XCTAssertEqual(s.next(), 1)
        XCTAssertEqual(s.next(), 2)
        var fresh = SequenceCounter()
        XCTAssertEqual(fresh.next(), 1)
    }

    func testReplyDecode() {
        XCTAssertEqual(ReplyFrame.decode(hex("0100 00 aabb")), ReplyFrame(seq: 1, status: 0, data: [0xAA, 0xBB]))
        let err = ReplyFrame.decode(hex("0200 02"))!
        XCTAssertFalse(err.isOK)
        XCTAssertEqual(DeviceStatus(code: err.status), .pathNotFound)
        XCTAssertNil(ReplyFrame.decode(hex("0100")))  // corrupt: shorter than the header
    }

    func testEventDecode() {
        let f = EventFrame.decode(hex("0700 00 0500 04 0000803f 0600 01 07"))!
        XCTAssertEqual(f.seq, 7)
        XCTAssertEqual(f.body, .values([WatchValue(handle: 5, value: hex("0000803f")), WatchValue(handle: 6, value: [7])]))
        XCTAssertFalse(f.truncated)
        XCTAssertEqual(f.bytes, hex("0700 00 0500 04 0000803f 0600 01 07"))

        XCTAssertTrue(EventFrame.decode(hex("0700 00 0500 04 0000"))!.truncated)
        XCTAssertEqual(EventFrame.decode(hex("0800 01 0500 0600"))!.body, .pruned([5, 6]))
    }

    func testLimitsDecode() {
        XCTAssertEqual(DeviceLimits.decode(hex("f000 0800 0400")), DeviceLimits(maxPayload: 240, maxOpenFiles: 8, maxInFlight: 4))
        XCTAssertNil(DeviceLimits.decode(hex("f000")))
    }

    func testFrameLogRedactsAuth() {
        let token = Array(repeating: UInt8(0xAB), count: 16)
        let line = FrameLog.describe(command: CommandFrame(seq: 3, opcode: .unlock, payload: token))
        XCTAssertFalse(line.contains("abab"))
        XCTAssertTrue(line.contains("redacted"))
        let seedLine = FrameLog.describe(reply: ReplyFrame(seq: 2, status: 0, data: token), requestOpcode: .seed)
        XCTAssertFalse(seedLine.contains("abab"))
    }

    // MARK: Value codecs

    func testTemperatureFormats() {
        // float32 200.0 °C
        XCTAssertEqual(ValueCodec.chamberTemp(hex("00004843")), Decoded(value: 200, format: .f32))
        // int32 2000 → 200.0 °C in tenths ("i10")
        XCTAssertEqual(ValueCodec.chamberTemp(hex("d0070000")), Decoded(value: 200, format: .i32Scaled))
        XCTAssertEqual(ValueCodec.profileTemp(hex("d0070000")), Decoded(value: 200, format: .i32Scaled))
        XCTAssertEqual(ValueCodec.profileTemp(hex("00004843")), Decoded(value: 200, format: .f32))
        XCTAssertNil(ValueCodec.profileTemp(hex("0000a040")))  // 5.0 °C: not a profile temp
        XCTAssertNil(ValueCodec.chamberTemp(hex("0000")))

        let c = Temperature.fToC(450)
        for fmt in [NumberFormat.f32, .i32Scaled] {
            let b = ValueCodec.encodeTemp(celsius: c, format: fmt)!
            let d = ValueCodec.profileTemp(b)!
            XCTAssertEqual(d.format, fmt)
            XCTAssertEqual(d.value, c, accuracy: 0.06)
        }
        XCTAssertNil(ValueCodec.encodeTemp(celsius: .nan, format: .f32))
    }

    func testDualFormatDetector() {
        XCTAssertEqual(ValueCodec.dual(LE.f32(1.0), scale: 4096, plausible: -0.5...8), Decoded(value: 1, format: .f32))
        XCTAssertEqual(ValueCodec.dual(LE.i32(10_000), scale: 1e4, plausible: 0.05...5), Decoded(value: 1, format: .i32Scaled))
        XCTAssertEqual(ValueCodec.dual(LE.i32(0), scale: 10, plausible: 0...60), Decoded(value: 0, format: .i32Scaled))
        // i32 4096/4096 = 1.0; its float bits (≈5.7e-42) are a denormal, not a real reading (N1 §2.1 A).
        // Before v1.0.1 this was "ambiguous" → nil, so integer-encoded draw values never decoded.
        XCTAssertEqual(ValueCodec.dual(LE.i32(4096), scale: 4096, plausible: -0.5...8), Decoded(value: 1, format: .i32Scaled))
        XCTAssertNil(ValueCodec.dual([1, 2], scale: 10, plausible: 0...1))
    }

    func testTimeUnits() {
        XCTAssertEqual(Hex.string(TimeUnit.f32.encode(seconds: 30)!), "0000f041")
        XCTAssertEqual(Hex.string(TimeUnit.t5.encode(seconds: 30)!), "70170000")  // 6000 ticks
        XCTAssertEqual(TimeUnit.ms.decode(LE.u32(45_000)), 45)
        XCTAssertEqual(TimeUnitLearner.candidates(hex("70170000")), [.cs, .t5])
        XCTAssertEqual(TimeUnitLearner.candidates(hex("0000f041")), [.f32])
        XCTAssertNil(TimeUnit.u32.encode(seconds: .infinity))

        let f32Slots = [30.0, 45, 60, 30].map { TimeUnit.f32.encode(seconds: $0)! }
        XCTAssertEqual(TimeUnitLearner.vote(slots: f32Slots), .f32)
        let t5Slots = [30.0, 45, 60, 30].map { TimeUnit.t5.encode(seconds: $0)! }
        XCTAssertEqual(TimeUnitLearner.vote(slots: t5Slots, isProxy: true), .t5)
        XCTAssertNil(TimeUnitLearner.vote(slots: [[0, 0, 0, 0], [0xFF, 0xFF, 0xFF, 0xFF]]))

        XCTAssertEqual(TimeUnitLearner.ticksPerSecond(fromRate: 1.0), 1)
        XCTAssertEqual(TimeUnitLearner.ticksPerSecond(fromRate: 101), 100)
        XCTAssertEqual(TimeUnitLearner.ticksPerSecond(fromRate: 199), 200)
        XCTAssertEqual(TimeUnitLearner.ticksPerSecond(fromRate: 1000), 1000)
        XCTAssertNil(TimeUnitLearner.ticksPerSecond(fromRate: 50))
    }

    func testBatteryAndDabs() {
        XCTAssertEqual(ValueCodec.battery(LE.f32(85)), 85)
        XCTAssertEqual(ValueCodec.battery(LE.f32(0.5)), 50)
        XCTAssertEqual(ValueCodec.battery([77]), 77)
        XCTAssertEqual(ValueCodec.battery(LE.i32(85)), 85)
        XCTAssertEqual(ValueCodec.battery(LE.i32(850)), 85)
        XCTAssertEqual(ValueCodec.battery(LE.i32(8500)), 85)
        XCTAssertNil(ValueCodec.battery([200]))
        XCTAssertEqual(ValueCodec.dabs(LE.u32(1234)), 1234)
        XCTAssertEqual(ValueCodec.dabs(LE.f32(1234)), 1234)
    }

    func testFirmwareLetters() {
        XCTAssertEqual(ValueCodec.firmwareLetters(1), "A")
        XCTAssertEqual(ValueCodec.firmwareLetters(21), "Z")
        XCTAssertEqual(ValueCodec.firmwareLetters(22), "AA")
        XCTAssertEqual(ValueCodec.firmwareLetters(23), "AB")
        XCTAssertEqual(ValueCodec.firmwareLetters(0), "X")
        for n in 1...500 { XCTAssertEqual(ValueCodec.revisionNumber(ValueCodec.firmwareLetters(n)), n) }
        XCTAssertTrue(ValueCodec.isLorax(firmwareNumber: 23))
        XCTAssertFalse(ValueCodec.isLorax(firmwareNumber: 22))
        XCTAssertNil(ValueCodec.revisionNumber("AI"))  // I is not in the alphabet
        let api = ValueCodec.apiSeries(0x0003_0001)
        XCTAssertEqual(api.series, 3)
        XCTAssertEqual(api.version, 1)
    }

    func testNames() {
        XCTAssertEqual(ValueCodec.encodeName("Medium Rare Session!").count, 16)
        XCTAssertEqual(ValueCodec.encodeName("ééééééééé").count, 16)  // 2-byte chars, never split
        XCTAssertEqual(ValueCodec.decodeName(Array("Peak".utf8) + [0, 0x41]), "Peak")
    }

    // MARK: Paths

    func testPathTable() {
        XCTAssertEqual(Paths.profile(0, .temp), "/u/app/hc/0/temp")
        XCTAssertEqual(Paths.live(.time), "/p/app/thc/time")
        for p in [Paths.state, Paths.temp, Paths.target, Paths.heaterCommand, Paths.live(.temp), Paths.live(.time),
                  Paths.boostOverride, Paths.elapsed, Paths.total, Paths.battery, Paths.charging, Paths.dabs,
                  Paths.mode, Paths.activeProfile, Paths.drawSensor, Paths.previewColor, Paths.lanternCommand,
                  Paths.lanternColor, Paths.lanternTime, Paths.brightness, Paths.stealth, Paths.chamber,
                  Paths.coilOhms, Paths.coilBaseOhms, Paths.chargeLimit, Paths.clock, Paths.faultEntry,
                  Paths.deleteBonds] {
            XCTAssertNotNil(Paths.spec(for: p), p)
        }
        for slot in 0..<4 { for f in [ProfileField.name, .temp, .time, .colr, .btmp, .btim] {
            XCTAssertNotNil(Paths.spec(for: Paths.profile(slot, f)))
        } }
        XCTAssertTrue(Paths.spec(for: Paths.profile(1, .name))!.truncateOnWrite)
        XCTAssertFalse(Paths.spec(for: Paths.mode)!.truncateOnWrite)
        // The table must never list a hard-blocked path.
        for spec in Paths.table { XCTAssertFalse(SafetyPolicy.isHardBlocked(spec.path), spec.path) }
        XCTAssertEqual(Set(Paths.table.map(\.path)).count, Paths.table.count, "duplicate paths")
    }
}
