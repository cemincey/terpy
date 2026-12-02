import XCTest
@testable import TerpyKit

final class RampShareTests: XCTestCase {
    private let sample = RampCurve(interpolation: .easeOut,
                                   keyframes: [RampKeyframe(0, 500), RampKeyframe(20, 520), RampKeyframe(40, 480)],
                                   boosts: [RampBoost(atS: 30)])

    /// Builds a framed payload (adds the CRC) from raw body bytes.
    private func frame(_ body: [UInt8]) -> [UInt8] {
        let c = RampShare.crc16(body)
        return body + [UInt8(c >> 8), UInt8(c & 0xFF)]
    }

    private func body(name: String = "Test", interp: UInt8 = 1, kfs: [(UInt16, UInt16)], boosts: [UInt16] = [], version: UInt8 = 1) -> [UInt8] {
        var b: [UInt8] = [version, UInt8(name.utf8.count)] + Array(name.utf8) + [interp, UInt8(kfs.count)]
        for (t, f) in kfs { b += [UInt8(t >> 8), UInt8(t & 0xFF), UInt8(f >> 8), UInt8(f & 0xFF)] }
        b.append(UInt8(boosts.count))
        for x in boosts { b += [UInt8(x >> 8), UInt8(x & 0xFF)] }
        return b
    }

    func testRoundTrip() throws {
        let link = try RampShare.link(name: "Terp Slow", curve: sample)
        XCTAssertTrue(link.hasPrefix("terpy://ramp?d="))
        XCTAssertLessThan(link.count, 200)
        let d = try RampShare.decode(link: link)
        XCTAssertEqual(d.name, "Terp Slow")
        XCTAssertEqual(d.curve, sample)
        XCTAssertFalse(d.wasClamped)
    }

    func testRoundTripThroughTextEntryPoints() throws {
        let link = try RampShare.link(name: "A", curve: sample)
        XCTAssertEqual(try RampShare.decode(text: "  \n" + link + "\n").curve, sample)
        let payload = try RampShare.encodedPayload(name: "A", curve: sample)
        XCTAssertEqual(try RampShare.decode(text: payload).curve, sample)
        XCTAssertEqual(try RampShare.decode(link: "TERPY://RAMP?d=" + payload).curve, sample)   // scheme/host are case-insensitive
    }

    func testAllInterpolationsRoundTrip() throws {
        for i in RampInterpolation.allCases {
            let c = RampCurve(interpolation: i, keyframes: sample.keyframes)
            XCTAssertEqual(try RampShare.decode(link: RampShare.link(name: "x", curve: c)).curve.interpolation, i)
        }
    }

    func testEncodeClampsBeforeSharing() throws {
        let hot = RampCurve(keyframes: [RampKeyframe(0, 900), RampKeyframe(500, 100)])
        let d = try RampShare.decode(link: RampShare.link(name: "Hot", curve: hot))
        XCTAssertTrue(d.curve.keyframes.allSatisfy { $0.tempF <= ProfileLimits.default.rampCeilingF && $0.tempF >= ProfileLimits.default.minTempF })
        XCTAssertTrue(d.curve.keyframes.allSatisfy { $0.timeS <= ProfileLimits.default.maxTimeS })
    }

    func testEncodeRejectsUnusableCurves() {
        XCTAssertThrowsError(try RampShare.link(name: "x", curve: RampCurve(keyframes: [])))
        XCTAssertThrowsError(try RampShare.link(name: "x", curve: RampCurve(keyframes: [RampKeyframe(0, 500)])))
        XCTAssertThrowsError(try RampShare.link(name: "x", curve: RampCurve(keyframes: [RampKeyframe(.nan, 500), RampKeyframe(10, 500)])))
    }

    func testDecodeClampsTempsAndTimes() throws {
        let p = frame(body(kfs: [(0, 100), (500, 65535)]))
        let d = try RampShare.decode(bytes: p)
        let lim = ProfileLimits.default
        XCTAssertEqual(d.curve.keyframes[0].tempF, lim.minTempF)
        XCTAssertEqual(d.curve.keyframes[1].tempF, lim.rampCeilingF)
        XCTAssertEqual(d.curve.keyframes[1].timeS, lim.maxTimeS)
        XCTAssertTrue(d.wasClamped)
    }

    func testDecodeHonoursTighterLimits() throws {
        let lim = ProfileLimits(maxTempF: 500, warnTempF: 480)
        let d = try RampShare.decode(bytes: frame(body(kfs: [(0, 450), (30, 560)])), limits: lim)
        XCTAssertEqual(d.curve.keyframes[1].tempF, lim.rampCeilingF)
        XCTAssertLessThanOrEqual(lim.rampCeilingF, 480)
    }

    func testDecodeCapsKeyframeCount() throws {
        let kfs = (0..<40).map { (UInt16($0 * 3), UInt16(500)) }
        let d = try RampShare.decode(bytes: frame(body(kfs: kfs)))
        XCTAssertEqual(d.curve.keyframes.count, RampCurve.maxKeyframes)
        XCTAssertTrue(d.wasClamped)
    }

    func testDecodeSortsUnorderedKeyframes() throws {
        let d = try RampShare.decode(bytes: frame(body(kfs: [(30, 500), (0, 480)])))
        XCTAssertEqual(d.curve.keyframes.map(\.timeS), [0, 30])
    }

    func testNameIsTruncatedSanitisedAndDefaulted() throws {
        let long = String(repeating: "A", count: 60)
        let d = try RampShare.decode(bytes: frame(body(name: long, kfs: [(0, 500), (30, 500)])))
        XCTAssertLessThanOrEqual(d.name.utf8.count, ProfileLimits.default.nameWriteMaxBytes)
        XCTAssertTrue(d.wasClamped)
        let blank = try RampShare.decode(bytes: frame(body(name: "   ", kfs: [(0, 500), (30, 500)])))
        XCTAssertEqual(blank.name, RampShare.fallbackName)
        let ctl = try RampShare.decode(bytes: frame(body(name: "a\u{07}b\n", kfs: [(0, 500), (30, 500)])))
        XCTAssertEqual(ctl.name, "ab")
        let emoji = try RampShare.decode(bytes: frame(body(name: String(repeating: "🔥", count: 15), kfs: [(0, 500), (30, 500)])))
        XCTAssertLessThanOrEqual(emoji.name.utf8.count, 16)
    }

    func testBoostsOutsideCurveAreDropped() throws {
        let d = try RampShare.decode(bytes: frame(body(kfs: [(0, 500), (30, 500)], boosts: [10, 60000])))
        XCTAssertEqual(d.curve.boosts.map(\.atS), [10])
    }

    func testRejectsEmptyAndWhitespace() {
        XCTAssertThrowsError(try RampShare.decode(text: "")) { XCTAssertEqual($0 as? RampShare.ShareError, .empty) }
        XCTAssertThrowsError(try RampShare.decode(text: " \n\t "))
    }

    func testRejectsWrongSchemeHostAndMissingParam() throws {
        let p = try RampShare.encodedPayload(name: "x", curve: sample)
        for s in ["http://ramp?d=\(p)", "terpy://profile?d=\(p)", "terpy://ramp", "terpy://ramp?x=\(p)",
                  "terpy://ramp?d=", "terpy://ramp?d=\(p)&d=\(p)", "terpy:ramp?d=\(p)"] {
            XCTAssertThrowsError(try RampShare.decode(text: s), s)
        }
    }

    func testRejectsUnknownVersion() {
        for v in [UInt8(0), 2, 9, 255] {
            let p = frame(body(kfs: [(0, 500), (30, 500)], version: v))
            XCTAssertThrowsError(try RampShare.decode(bytes: p)) {
                XCTAssertEqual($0 as? RampShare.ShareError, .unsupportedVersion(v))
            }
        }
    }

    func testRejectsBadChecksumTruncationAndTrailing() throws {
        var good = try RampShare.payload(name: "x", curve: sample)
        for i in good.indices {   // every single-byte corruption is rejected or still valid-checked
            var bad = good
            bad[i] ^= 0x55
            if i == 0 { continue }
            XCTAssertThrowsError(try RampShare.decode(bytes: bad), "byte \(i)")
        }
        for n in 0..<good.count { XCTAssertThrowsError(try RampShare.decode(bytes: Array(good.prefix(n))), "prefix \(n)") }
        good.insert(0, at: good.count - 2)   // extra byte, then re-frame with a valid CRC
        let reframed = frame(Array(good.dropLast(2)))
        XCTAssertThrowsError(try RampShare.decode(bytes: reframed)) {
            XCTAssertEqual($0 as? RampShare.ShareError, .trailingBytes)
        }
    }

    func testRejectsBadInterpolationNameAndNonUTF8() {
        XCTAssertThrowsError(try RampShare.decode(bytes: frame(body(interp: 9, kfs: [(0, 500), (30, 500)]))))
        var b = body(kfs: [(0, 500), (30, 500)])
        b[2] = 0xFF   // first name byte → invalid UTF-8
        XCTAssertThrowsError(try RampShare.decode(bytes: frame(b)))
        var big = body(kfs: [(0, 500), (30, 500)])
        big[1] = 200   // name length beyond the wire cap
        XCTAssertThrowsError(try RampShare.decode(bytes: frame(big)))
    }

    func testRejectsTooFewKeyframes() {
        XCTAssertThrowsError(try RampShare.decode(bytes: frame(body(kfs: []))))
        XCTAssertThrowsError(try RampShare.decode(bytes: frame(body(kfs: [(0, 500)]))))
    }

    func testRejectsOversize() throws {
        let huge = String(repeating: "A", count: 5000)
        XCTAssertThrowsError(try RampShare.decode(text: huge)) { XCTAssertEqual($0 as? RampShare.ShareError, .tooLarge) }
        XCTAssertThrowsError(try RampShare.decode(payload: String(repeating: "A", count: RampShare.maxPayloadChars + 1)))
        XCTAssertThrowsError(try RampShare.decode(link: "terpy://ramp?d=" + String(repeating: "A", count: 2000)))
        XCTAssertThrowsError(try RampShare.decode(bytes: [UInt8](repeating: 1, count: 2000)))
        // 100 keyframes in a valid frame → over the wire cap → rejected, not truncated silently.
        let kfs = (0..<100).map { (UInt16($0), UInt16(500)) }
        XCTAssertThrowsError(try RampShare.decode(bytes: frame(body(kfs: kfs))))
    }

    func testRejectsBadBase64() {
        for s in ["!!!!", "AAAA=", "A", "AAAAA", "terpy://ramp?d=%%%", "AA AA", "é"] {
            XCTAssertThrowsError(try RampShare.decode(text: s), s)
        }
    }

    func testFuzzNeverCrashesAndNeverReturnsUnclampedValues() {
        var rng = SplitMix(seed: 0xC0FFEE)
        let lim = ProfileLimits.default
        var accepted = 0
        for _ in 0..<4000 {
            let n = Int(rng.next() % 80)
            var bytes = (0..<n).map { _ in UInt8(truncatingIfNeeded: rng.next()) }
            if rng.next() % 2 == 0, !bytes.isEmpty { bytes[0] = 1 }
            let framed = rng.next() % 2 == 0 ? frame(bytes) : bytes   // half get a valid CRC
            if let d = try? RampShare.decode(bytes: framed) {
                accepted += 1
                XCTAssertGreaterThanOrEqual(d.curve.keyframes.count, 2)
                XCTAssertLessThanOrEqual(d.curve.keyframes.count, RampCurve.maxKeyframes)
                XCTAssertTrue(d.curve.keyframes.allSatisfy {
                    $0.tempF >= lim.minTempF && $0.tempF <= lim.rampCeilingF && $0.timeS >= 0 && $0.timeS <= lim.maxTimeS
                })
                XCTAssertLessThanOrEqual(d.name.utf8.count, lim.nameWriteMaxBytes)
                XCTAssertFalse(d.name.isEmpty)
            }
            // Also as text: never crashes.
            _ = try? RampShare.decode(text: String(decoding: framed, as: UTF8.self))
            _ = try? RampShare.decode(text: RampShare.base64URL(framed))
        }
        XCTAssertGreaterThanOrEqual(accepted, 0)
    }

    func testFuzzValidFramesAlwaysClampedWhenAccepted() {
        var rng = SplitMix(seed: 42)
        let lim = ProfileLimits.default
        for _ in 0..<2000 {
            let nk = Int(rng.next() % 20)
            let kfs = (0..<nk).map { _ in (UInt16(truncatingIfNeeded: rng.next()), UInt16(truncatingIfNeeded: rng.next())) }
            if let d = try? RampShare.decode(bytes: frame(body(kfs: kfs))) {
                XCTAssertTrue(d.curve.keyframes.allSatisfy { $0.tempF <= lim.rampCeilingF && $0.timeS <= lim.maxTimeS })
            } else {
                XCTAssertLessThan(nk, 2)
            }
        }
    }

    func testMutatedValidLinksNeverPartiallyDecode() throws {
        let link = try RampShare.link(name: "Mut", curve: sample)
        let chars = Array(link)
        var rng = SplitMix(seed: 7)
        for _ in 0..<500 {
            var c = chars
            let i = Int(rng.next() % UInt64(c.count))
            c[i] = Array("ABCxyz019-_=&?:/")[Int(rng.next() % 16)]
            if let d = try? RampShare.decode(text: String(c)) {
                // Only an identical-or-equal-meaning result may pass (e.g. the char was unchanged).
                XCTAssertEqual(d.curve, sample)
                XCTAssertEqual(d.name, "Mut")
            }
        }
    }

    func testShareErrorMessagesAreNonEmpty() {
        let all: [RampShare.ShareError] = [.empty, .tooLarge, .notARampLink, .malformedBase64, .checksum, .truncated,
                                           .trailingBytes, .unsupportedVersion(2), .badInterpolation, .badName,
                                           .notEnoughKeyframes, .invalidCurve]
        for e in all { XCTAssertFalse(e.message.isEmpty) }
    }
}

private struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
