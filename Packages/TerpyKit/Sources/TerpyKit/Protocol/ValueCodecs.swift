import Foundation

// Value formats — detect per value, per device (§6.6, research 03 §A.4.5). Implemented from
// the documented heuristics, not copied code.

/// Which interpretation a 4-byte value used, so writes go back in the same format.
public enum NumberFormat: String, Sendable, Codable, Equatable {
    /// float32
    case f32
    /// int32 divided by a scale (for temperatures: tenths of °C, "i10")
    case i32Scaled
}

public struct Decoded: Sendable, Equatable {
    public let value: Double
    public let format: NumberFormat
    public init(value: Double, format: NumberFormat) { self.value = value; self.format = format }
}

/// Time encodings: integer counters `{u32 ×1, cs ×100, t5 ×200, ms ×1000}` and floats
/// `{f32 ×1, f32c ×100, f32m ×1000}`. Raw = seconds × ticksPerSecond.
public enum TimeUnit: String, Sendable, Codable, CaseIterable, Equatable {
    case u32, cs, t5, ms, f32, f32c, f32m

    public var ticksPerSecond: Double {
        switch self {
        case .u32, .f32: 1
        case .cs, .f32c: 100
        case .t5: 200
        case .ms, .f32m: 1000
        }
    }

    public var isFloat: Bool { self == .f32 || self == .f32c || self == .f32m }

    public func decode(_ b: [UInt8]) -> Double? {
        if isFloat {
            guard let f = LE.f32(b), f.isFinite else { return nil }
            return Double(f) / ticksPerSecond
        }
        guard let u = LE.u32(b) else { return nil }
        return Double(u) / ticksPerSecond
    }

    public func encode(seconds: Double) -> [UInt8]? {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        let raw = seconds * ticksPerSecond
        if isFloat { return LE.f32(Float(raw)) }
        guard raw <= Double(UInt32.max) else { return nil }
        return LE.u32(UInt32(raw.rounded()))
    }

    /// R16: a time *offset* can be negative (`/p/app/timo`), so integer units read as int32.
    public func decodeSigned(_ b: [UInt8]) -> Double? {
        if isFloat {
            guard let f = LE.f32(b), f.isFinite else { return nil }
            return Double(f) / ticksPerSecond
        }
        guard let i = LE.i32(b) else { return nil }
        return Double(i) / ticksPerSecond
    }

    public func encodeSigned(seconds: Double) -> [UInt8]? {
        guard seconds.isFinite else { return nil }
        let raw = seconds * ticksPerSecond
        if isFloat { return LE.f32(Float(raw)) }
        guard raw >= Double(Int32.min), raw <= Double(Int32.max) else { return nil }
        return LE.i32(Int32(raw.rounded()))
    }
}

public enum ValueCodec {

    // MARK: Dual-format G(bytes, scale, plausible)

    /// A float32 reading smaller than this is not a real value: it is the bit pattern of a small
    /// integer (every int32 below 2^23 is a denormal float). `chamberTemp` uses the same idea.
    public static let minMeaningfulFloat: Double = 1e-6

    /// Try int32/scale and float32; return whichever single interpretation is plausible.
    /// Raw int 0 → 0 (as `known`, else i32). A non-zero float with magnitude under
    /// `minMeaningfulFloat` is not plausible, so small integers decode (N1 §2.1 candidate A: for a
    /// range that includes zero every small integer also looked like a tiny float, and decoded nil).
    /// `known` is the format already detected for this path (`FormatCache`): when given, only that
    /// interpretation is tried, so later frames decode the same way. Nil if both or neither fit
    /// (ambiguous) or fewer than 4 bytes.
    public static func dual(_ b: [UInt8], scale: Double, plausible: ClosedRange<Double>,
                            known: NumberFormat? = nil) -> Decoded? {
        guard b.count >= 4, let i = LE.i32(b), let f = LE.f32(b) else { return nil }
        if i == 0 { return Decoded(value: 0, format: known ?? .i32Scaled) }
        let iv = Double(i) / scale
        let fv = Double(f)
        let intOK = plausible.contains(iv)
        let floatOK = f.isFinite && plausible.contains(fv)
        switch known {
        case .f32?: return floatOK ? Decoded(value: fv, format: .f32) : nil
        case .i32Scaled?: return intOK ? Decoded(value: iv, format: .i32Scaled) : nil
        case nil: break
        }
        let floatMeaningful = floatOK && abs(fv) >= minMeaningfulFloat
        switch (intOK, floatMeaningful) {
        case (true, false): return Decoded(value: iv, format: .i32Scaled)
        case (false, true): return Decoded(value: fv, format: .f32)
        default: return nil
        }
    }

    /// Draw sensor `/p/app/led/dif` (Q6): int32 ÷ 4096 or float32, plausible −0.5…8.
    public static func draw(_ b: [UInt8], known: NumberFormat? = nil) -> Decoded? {
        dual(b, scale: 4096, plausible: -0.5...8, known: known)
    }

    public static func encodeDual(_ value: Double, scale: Double, format: NumberFormat) -> [UInt8]? {
        guard value.isFinite else { return nil }
        switch format {
        case .f32: return LE.f32(Float(value))
        case .i32Scaled:
            let raw = (value * scale).rounded()
            guard raw >= Double(Int32.min), raw <= Double(Int32.max) else { return nil }
            return LE.i32(Int32(raw))
        }
    }

    // MARK: Temperatures (°C on the wire)

    /// Chamber temp: f32 if finite in −80…520 and |f| ≥ 0.001; else i32/10 if |i| ≤ 6000.
    public static func chamberTemp(_ b: [UInt8]) -> Decoded? {
        guard b.count >= 4, let f = LE.f32(b), let i = LE.i32(b) else { return nil }
        if f.isFinite, (-80...520).contains(Double(f)), abs(f) >= 0.001 {
            return Decoded(value: Double(f), format: .f32)
        }
        if abs(Int(i)) <= 6000 { return Decoded(value: Double(i) / 10, format: .i32Scaled) }
        return nil
    }

    /// Profile/target temp: f32 in 150…400 → f32; i32 in 1500…4000 → i10; else nil.
    public static func profileTemp(_ b: [UInt8]) -> Decoded? {
        guard b.count >= 4, let f = LE.f32(b), let i = LE.i32(b) else { return nil }
        if f.isFinite, (150...400).contains(Double(f)) { return Decoded(value: Double(f), format: .f32) }
        if (1500...4000).contains(i) { return Decoded(value: Double(i) / 10, format: .i32Scaled) }
        return nil
    }

    /// Encode °C in a detected temperature format (i32Scaled = tenths).
    public static func encodeTemp(celsius: Double, format: NumberFormat) -> [UInt8]? {
        encodeDual(celsius, scale: 10, format: format)
    }

    // MARK: Battery / dabs (multi-heuristic)

    /// State of charge %. 1 byte → u8; 4 bytes → f32 (0–1 as a fraction, or 0–100), else
    /// int 0–100, ×10 (≤1000), ×100 (≤10000). Nil if nothing fits.
    public static func battery(_ b: [UInt8]) -> Double? {
        if b.count == 1 { return b[0] <= 100 ? Double(b[0]) : nil }
        if b.count == 2, let u = LE.u16(b) { return u <= 100 ? Double(u) : nil }
        guard let f = LE.f32(b), let i = LE.i32(b) else { return nil }
        if i != 0, f.isFinite, f > 0, f <= 1, abs(f) >= 1e-6 { return Double(f) * 100 }
        if i != 0, f.isFinite, f > 1, f <= 100 { return Double(f) }
        if (0...100).contains(i) { return Double(i) }
        if (0...1000).contains(i) { return Double(i) / 10 }
        if (0...10000).contains(i) { return Double(i) / 100 }
        return nil
    }

    /// Lifetime dabs: first 4 bytes as f32 (whole, < 5e6) or u32 (< 5e6).
    public static func dabs(_ b: [UInt8]) -> Int? {
        guard let u = LE.u32(b), let f = LE.f32(b) else { return nil }
        if u < 5_000_000 { return Int(u) }
        if f.isFinite, f >= 0, f < 5e6, f == f.rounded() { return Int(f) }
        return nil
    }

    // MARK: Firmware

    /// Firmware revision alphabet (bijective base-21; research 03 §A.10).
    public static let revisionAlphabet = Array("ABCDEFGHJKMNPRTUVWXYZ")

    /// One firmware byte → letters. 0 → "X" (as the reference clients render it).
    public static func firmwareLetters(_ n: Int) -> String {
        guard n > 0 else { return "X" }
        var n = n
        var out: [Character] = []
        while n > 0 {
            n -= 1
            out.append(revisionAlphabet[n % 21])
            n /= 21
        }
        return String(out.reversed())
    }

    /// Letters → number (inverse of `firmwareLetters`); nil on a character outside the alphabet.
    public static func revisionNumber(_ s: String) -> Int? {
        var n = 0
        for c in s {
            guard let idx = revisionAlphabet.firstIndex(of: c) else { return nil }
            n = n * 21 + idx + 1
        }
        return n
    }

    /// Lorax at firmware ≥ "AB" (research 02 §3.1).
    public static func isLorax(firmwareNumber: Int) -> Bool { firmwareNumber >= revisionNumber("AB")! }

    /// `/p/sys/fw/api` word → (series, version).
    public static func apiSeries(_ word: UInt32) -> (series: UInt16, version: UInt16) {
        (UInt16(word >> 16), UInt16(word & 0xFFFF))
    }

    // MARK: Strings

    /// Device/profile names: trimmed to ≤ maxBytes of UTF-8 without splitting a character.
    public static func encodeName(_ s: String, maxBytes: Int = 16) -> [UInt8] {
        var out: [UInt8] = []
        for ch in s {
            let u = Array(String(ch).utf8)
            if out.count + u.count > maxBytes { break }
            out += u
        }
        return out
    }

    /// Reads stop at the first NUL.
    public static func decodeName(_ b: [UInt8]) -> String {
        let cut = b.firstIndex(of: 0).map { Array(b[..<$0]) } ?? b
        return String(decoding: cut, as: UTF8.self)
    }
}

// MARK: - Time-unit learning (§6.8)

public enum TimeUnitLearner {
    /// Units that map `bytes` to a plausible 10…180 s.
    public static func candidates(_ b: [UInt8]) -> Set<TimeUnit> {
        Set(TimeUnit.allCases.filter { u in
            guard let s = u.decode(b) else { return false }
            return (10...180).contains(s)
        })
    }

    /// Majority vote across the slots, excluding `presetSlot` unless nothing else answers.
    /// Needs strictly more than half of the voting slots. On Proxy, `t5` wins if any slot fits it.
    public static func vote(slots: [[UInt8]], presetSlot: Int? = 3, isProxy: Bool = false) -> TimeUnit? {
        let all = slots.map(candidates)
        if isProxy, all.contains(where: { $0.contains(.t5) }) { return .t5 }
        var voting = all.enumerated().filter { $0.offset != presetSlot && !$0.element.isEmpty }.map(\.element)
        if voting.isEmpty { voting = all.filter { !$0.isEmpty } }
        guard !voting.isEmpty else { return nil }
        var tally: [TimeUnit: Int] = [:]
        for set in voting { for u in set { tally[u, default: 0] += 1 } }
        let needed = voting.count / 2 + 1
        let winners = tally.filter { $0.value >= needed }
        guard !winners.isEmpty else { return nil }
        // Several units may fit every slot (e.g. u32 and f32 never overlap, but cs/f32c can tie);
        // prefer the most votes, then the float family (official current firmware), then raw order.
        return winners.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            if $0.key.isFloat != $1.key.isFloat { return $0.key.isFloat }
            return TimeUnit.allCases.firstIndex(of: $0.key)! < TimeUnit.allCases.firstIndex(of: $1.key)!
        }.first?.key
    }

    /// Rate band from timing `/p/app/stat/elap`: raw ticks per real second → ticks/s multiplier.
    public static func ticksPerSecond(fromRate rate: Double) -> Double? {
        switch rate {
        case 0.6...1.6: 1
        case 70...140: 100
        case 150...280: 200
        case 700...1400: 1000
        default: nil
        }
    }
}

/// Per-peripheral cache of detected formats (§6.6). Codable so the app can persist it.
public struct FormatCache: Sendable, Codable, Equatable {
    public var numberFormats: [String: NumberFormat] = [:]
    public var timeUnit: TimeUnit?

    public init() {}
}
