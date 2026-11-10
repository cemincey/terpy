import Foundation

/// Little-endian byte helpers. Every multi-byte value on the Puffco wire is little-endian (§6).
public enum LE {
    public static func u16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    public static func u32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * UInt32($0))) & 0xFF) } }
    public static func i32(_ v: Int32) -> [UInt8] { u32(UInt32(bitPattern: v)) }
    public static func f32(_ v: Float) -> [UInt8] { u32(v.bitPattern) }

    public static func u16(_ b: [UInt8], at i: Int = 0) -> UInt16? {
        guard i >= 0, b.count >= i + 2 else { return nil }
        return UInt16(b[i]) | UInt16(b[i + 1]) << 8
    }
    public static func u32(_ b: [UInt8], at i: Int = 0) -> UInt32? {
        guard i >= 0, b.count >= i + 4 else { return nil }
        return (0..<4).reduce(UInt32(0)) { $0 | UInt32(b[i + $1]) << (8 * UInt32($1)) }
    }
    public static func i32(_ b: [UInt8], at i: Int = 0) -> Int32? { u32(b, at: i).map { Int32(bitPattern: $0) } }
    public static func f32(_ b: [UInt8], at i: Int = 0) -> Float? { u32(b, at: i).map { Float(bitPattern: $0) } }
}

public enum Hex {
    public static func string(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
    /// Parses "0a1B 2c" (spaces ignored). Returns nil on odd length or a non-hex character.
    public static func bytes(_ s: String) -> [UInt8]? {
        let chars = Array(s.filter { !$0.isWhitespace })
        guard chars.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        out.reserveCapacity(chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let b = UInt8(String(chars[i...i + 1]), radix: 16) else { return nil }
            out.append(b)
            i += 2
        }
        return out
    }
}
