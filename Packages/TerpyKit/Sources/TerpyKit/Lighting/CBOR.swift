// CBOR.swift — minimal CBOR (RFC 8949) codec for Puffco Proxy lighting documents.
// Foundation-only. Covers what the Proxy needs: integer-keyed, insertion-ordered maps,
// signed integers, arrays and byte strings (plus text, floats, bools and null for decoding
// robustness). Integers use the shortest head, matching MinceWare's encoder byte-for-byte for
// every value in 0…2^32-1 (report 03 §A.5). Indefinite lengths and tags are rejected.
import Foundation

/// One CBOR data item. Maps keep insertion order (Proxy docs depend on key order).
public indirect enum CBORValue: Equatable, Sendable {
    case int(Int64)
    case bytes([UInt8])
    case text(String)
    case array([CBORValue])
    /// Ordered key/value pairs. Never sorted: the encoder writes them exactly as given.
    case map([CBORMapEntry])
    case float(Double)
    case bool(Bool)
    case null

    /// Convenience for the integer-keyed maps every Proxy document uses.
    public static func intMap(_ pairs: [(Int, CBORValue)]) -> CBORValue {
        .map(pairs.map { CBORMapEntry(key: .int(Int64($0.0)), value: $0.1) })
    }

    /// Value for an integer key in a map (first match), or nil.
    public subscript(key: Int64) -> CBORValue? {
        guard case .map(let entries) = self else { return nil }
        return entries.first(where: { $0.key == .int(key) })?.value
    }

    public var intValue: Int64? { if case .int(let v) = self { return v } else { return nil } }
    public var bytesValue: [UInt8]? { if case .bytes(let v) = self { return v } else { return nil } }
    public var arrayValue: [CBORValue]? { if case .array(let v) = self { return v } else { return nil } }
    public var mapEntries: [CBORMapEntry]? { if case .map(let v) = self { return v } else { return nil } }
    /// Integer keys of a map, in order.
    public var intKeys: [Int64] { mapEntries?.compactMap { $0.key.intValue } ?? [] }
}

public struct CBORMapEntry: Equatable, Sendable {
    public var key: CBORValue
    public var value: CBORValue
    public init(key: CBORValue, value: CBORValue) { self.key = key; self.value = value }
}

public enum CBORError: Error, Equatable, Sendable {
    case truncated
    case unsupportedAdditionalInfo(UInt8)
    case unsupportedMajorType(UInt8)
    case integerOverflow
    case invalidUTF8
    case trailingBytes(Int)
    case nestingTooDeep
}

// MARK: - Encoding

extension CBORValue {
    /// Encodes this item to CBOR bytes.
    public func encoded() -> Data { Data(encodedBytes()) }

    public func encodedBytes() -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(64)
        encode(into: &out)
        return out
    }

    private static func head(_ major: UInt8, _ n: UInt64, into out: inout [UInt8]) {
        let m = major << 5
        switch n {
        case 0..<24: out.append(m | UInt8(n))
        case 24..<0x100: out.append(contentsOf: [m | 24, UInt8(n)])
        case 0x100..<0x1_0000: out.append(contentsOf: [m | 25, UInt8(n >> 8), UInt8(n & 0xFF)])
        case 0x1_0000..<0x1_0000_0000:
            out.append(m | 26)
            for shift in stride(from: 24, through: 0, by: -8) { out.append(UInt8((n >> UInt64(shift)) & 0xFF)) }
        default:
            out.append(m | 27)
            for shift in stride(from: 56, through: 0, by: -8) { out.append(UInt8((n >> UInt64(shift)) & 0xFF)) }
        }
    }

    private func encode(into out: inout [UInt8]) {
        switch self {
        case .int(let v):
            if v >= 0 { Self.head(0, UInt64(v), into: &out) }
            else { Self.head(1, UInt64(-(v + 1)), into: &out) }
        case .bytes(let b):
            Self.head(2, UInt64(b.count), into: &out); out.append(contentsOf: b)
        case .text(let s):
            let u = Array(s.utf8); Self.head(3, UInt64(u.count), into: &out); out.append(contentsOf: u)
        case .array(let a):
            Self.head(4, UInt64(a.count), into: &out); for item in a { item.encode(into: &out) }
        case .map(let entries):
            Self.head(5, UInt64(entries.count), into: &out)
            for e in entries { e.key.encode(into: &out); e.value.encode(into: &out) }
        case .float(let d):
            // Shortest lossless of float32/float64 (Proxy docs never use floats).
            let f = Float(d)
            if Double(f) == d || d.isNaN {
                out.append(0xFA)
                let bits = f.bitPattern
                for shift in stride(from: 24, through: 0, by: -8) { out.append(UInt8((bits >> UInt32(shift)) & 0xFF)) }
            } else {
                out.append(0xFB)
                let bits = d.bitPattern
                for shift in stride(from: 56, through: 0, by: -8) { out.append(UInt8((bits >> UInt64(shift)) & 0xFF)) }
            }
        case .bool(let b): out.append(b ? 0xF5 : 0xF4)
        case .null: out.append(0xF6)
        }
    }
}

// MARK: - Decoding

extension CBORValue {
    /// Decodes exactly one item; throws if bytes remain.
    public static func decode(_ data: Data) throws -> CBORValue {
        let bytes = [UInt8](data)
        var i = 0
        let v = try decodeItem(bytes, &i, depth: 0)
        if i != bytes.count { throw CBORError.trailingBytes(bytes.count - i) }
        return v
    }

    /// Decodes one item starting at the front, returning it and the number of bytes consumed.
    public static func decodePrefix(_ data: Data) throws -> (CBORValue, Int) {
        let bytes = [UInt8](data)
        var i = 0
        let v = try decodeItem(bytes, &i, depth: 0)
        return (v, i)
    }

    private static func readUInt(_ b: [UInt8], _ i: inout Int, count: Int) throws -> UInt64 {
        guard i + count <= b.count else { throw CBORError.truncated }
        var n: UInt64 = 0
        for k in 0..<count { n = (n << 8) | UInt64(b[i + k]) }
        i += count
        return n
    }

    private static func argument(_ b: [UInt8], _ i: inout Int, info: UInt8) throws -> UInt64 {
        switch info {
        case 0..<24: return UInt64(info)
        case 24: return try readUInt(b, &i, count: 1)
        case 25: return try readUInt(b, &i, count: 2)
        case 26: return try readUInt(b, &i, count: 4)
        case 27: return try readUInt(b, &i, count: 8)
        default: throw CBORError.unsupportedAdditionalInfo(info)
        }
    }

    private static func length(_ n: UInt64, remaining: Int) throws -> Int {
        guard n <= UInt64(remaining) else { throw CBORError.truncated }
        return Int(n)
    }

    private static func decodeItem(_ b: [UInt8], _ i: inout Int, depth: Int) throws -> CBORValue {
        guard depth < 64 else { throw CBORError.nestingTooDeep }
        guard i < b.count else { throw CBORError.truncated }
        let initial = b[i]; i += 1
        let major = initial >> 5, info = initial & 0x1F
        switch major {
        case 0:
            let n = try argument(b, &i, info: info)
            guard n <= UInt64(Int64.max) else { throw CBORError.integerOverflow }
            return .int(Int64(n))
        case 1:
            let n = try argument(b, &i, info: info)
            guard n <= UInt64(Int64.max) else { throw CBORError.integerOverflow }
            return .int(-1 - Int64(n))
        case 2:
            let n = try length(argument(b, &i, info: info), remaining: b.count - i)
            defer { i += n }
            return .bytes(Array(b[i..<(i + n)]))
        case 3:
            let n = try length(argument(b, &i, info: info), remaining: b.count - i)
            guard let s = String(bytes: b[i..<(i + n)], encoding: .utf8) else { throw CBORError.invalidUTF8 }
            i += n
            return .text(s)
        case 4:
            // Each item takes ≥1 byte, so a count larger than what remains is malformed.
            let n = try length(argument(b, &i, info: info), remaining: b.count - i)
            var items: [CBORValue] = []
            items.reserveCapacity(n)
            for _ in 0..<n { items.append(try decodeItem(b, &i, depth: depth + 1)) }
            return .array(items)
        case 5:
            let n = try length(argument(b, &i, info: info), remaining: (b.count - i) / 2)
            var entries: [CBORMapEntry] = []
            entries.reserveCapacity(n)
            for _ in 0..<n {
                let k = try decodeItem(b, &i, depth: depth + 1)
                let v = try decodeItem(b, &i, depth: depth + 1)
                entries.append(CBORMapEntry(key: k, value: v))
            }
            return .map(entries)
        case 7:
            switch info {
            case 20: return .bool(false)
            case 21: return .bool(true)
            case 22, 23: return .null
            case 25:
                let h = UInt16(try readUInt(b, &i, count: 2))
                return .float(Double(halfToFloat(h)))
            case 26:
                return .float(Double(Float(bitPattern: UInt32(try readUInt(b, &i, count: 4)))))
            case 27:
                return .float(Double(bitPattern: try readUInt(b, &i, count: 8)))
            default: throw CBORError.unsupportedAdditionalInfo(info)
            }
        default:
            throw CBORError.unsupportedMajorType(major)
        }
    }

    private static func halfToFloat(_ h: UInt16) -> Float {
        let sign: Float = (h & 0x8000) != 0 ? -1 : 1
        let exp = Int((h >> 10) & 0x1F), mant = Float(h & 0x3FF)
        if exp == 0 { return sign * mant * Float(pow(2.0, -24.0)) }
        if exp == 31 { return mant == 0 ? sign * .infinity : .nan }
        return sign * (1 + mant / 1024) * Float(pow(2.0, Double(exp - 15)))
    }
}
