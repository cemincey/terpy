import Foundation

/// Offline ramp sharing: a versioned, compact encoding of a ramp (name + curve) as a
/// `terpy://ramp?d=<base64url>` link (also usable as file text).
///
/// Decoding is all-or-nothing: any structural problem (bad scheme/version/checksum, truncation,
/// trailing bytes, oversize, non-finite or unusable curve) throws and nothing is returned. Values
/// that are merely out of range (temps, times, keyframe count, name length) are clamped by the same
/// `RampCurve.validated(limits:)` the editor uses, and reported in `adjustments`. Decoding never
/// touches a device; the caller decides whether to save the result.
///
/// Binary payload (big-endian), then CRC-16/CCITT-FALSE of everything before it:
/// `ver(1) | nameLen(1) name(UTF-8) | interp(1) | nKeyframes(1) [time u16 s, temp u16 °F]… |
/// nBoosts(1) [at u16 s]… | crc(2)`.
public enum RampShare {
    public static let scheme = "terpy"
    public static let host = "ramp"
    public static let queryKey = "d"
    public static let currentVersion: UInt8 = 1
    /// Longest accepted base64url payload (characters), full text (link / file) and file size.
    public static let maxPayloadChars = 1024
    public static let maxTextChars = 1100
    public static let maxFileBytes = 4096
    static let maxWireNameBytes = 64
    static let maxWireKeyframes = 64
    static let maxWireBoosts = 16
    public static let fallbackName = "Shared ramp"

    public enum ShareError: Error, Equatable, Sendable {
        case empty, tooLarge, notARampLink, malformedBase64, checksum, truncated, trailingBytes
        case unsupportedVersion(UInt8), badInterpolation, badName, notEnoughKeyframes, invalidCurve

        public var message: String {
            switch self {
            case .empty: return "There's nothing to import."
            case .tooLarge: return "That's too big to be a Terpy ramp."
            case .notARampLink: return "That isn't a Terpy ramp link."
            case .malformedBase64, .checksum, .truncated, .trailingBytes, .badInterpolation, .badName:
                return "That ramp link is damaged or incomplete, so nothing was imported."
            case .unsupportedVersion: return "That ramp was made by a newer Terpy. Update the app to import it."
            case .notEnoughKeyframes: return "That ramp needs at least two points."
            case .invalidCurve: return "That ramp isn't usable, so nothing was imported."
            }
        }
    }

    /// A decoded, already-clamped ramp. `adjustments` lists what was clamped to this device's limits.
    public struct Decoded: Sendable, Equatable {
        public let name: String
        public let curve: RampCurve
        public let adjustments: [ProfileAdjustment]
        public var wasClamped: Bool { !adjustments.isEmpty }
    }

    // MARK: Encode

    /// The compact payload bytes for a ramp. The curve is validated/clamped first, so what is shared
    /// is what would run. Throws if the curve is unusable.
    public static func payload(name: String, curve: RampCurve, limits: ProfileLimits = .default) throws -> [UInt8] {
        let v = curve.validated(limits: limits)
        guard v.isValid else { throw ShareError.invalidCurve }
        let c = v.curve
        guard c.keyframes.count >= 2 else { throw ShareError.notEnoughKeyframes }
        let nm = Array(ProfileName.sanitizedForWrite(name, maxBytes: limits.nameWriteMaxBytes).utf8)
        var out: [UInt8] = [currentVersion, UInt8(nm.count)]
        out += nm
        out.append(interpCode(c.interpolation))
        out.append(UInt8(Swift.min(c.keyframes.count, RampCurve.maxKeyframes)))
        for k in c.keyframes.prefix(RampCurve.maxKeyframes) {
            out += u16(wire(k.timeS)) + u16(wire(k.tempF))
        }
        let boosts = c.boosts.prefix(maxWireBoosts)
        out.append(UInt8(boosts.count))
        for b in boosts { out += u16(wire(b.atS)) }
        out += u16(crc16(out))
        return out
    }

    /// base64url (no padding) of `payload(...)`.
    public static func encodedPayload(name: String, curve: RampCurve, limits: ProfileLimits = .default) throws -> String {
        base64URL(try payload(name: name, curve: curve, limits: limits))
    }

    /// `terpy://ramp?d=<payload>`
    public static func link(name: String, curve: RampCurve, limits: ProfileLimits = .default) throws -> String {
        let d = try encodedPayload(name: name, curve: curve, limits: limits)
        return "\(scheme)://\(host)?\(queryKey)=\(d)"
    }

    // MARK: Decode

    /// Decodes pasted/file text: a `terpy://ramp?d=…` link, or a bare payload. Surrounding
    /// whitespace is ignored; anything else extra is rejected.
    public static func decode(text: String, limits: ProfileLimits = .default) throws -> Decoded {
        guard text.utf8.count <= maxFileBytes else { throw ShareError.tooLarge }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { throw ShareError.empty }
        guard t.count <= maxTextChars else { throw ShareError.tooLarge }
        if t.lowercased().hasPrefix(scheme + ":") { return try decode(link: t, limits: limits) }
        return try decode(payload: t, limits: limits)
    }

    /// Decodes a `terpy://ramp?d=…` link.
    public static func decode(link: String, limits: ProfileLimits = .default) throws -> Decoded {
        let t = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count <= maxTextChars else { throw ShareError.tooLarge }
        let prefix = "\(scheme)://\(host)?"
        guard t.lowercased().hasPrefix(prefix) else { throw ShareError.notARampLink }
        let query = String(t.dropFirst(prefix.count))
        var d: String?
        for part in query.split(separator: "&", omittingEmptySubsequences: true) {
            let kv = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard kv.count == 2, String(kv[0]) == queryKey else { continue }
            guard d == nil else { throw ShareError.notARampLink }   // duplicate d
            d = String(kv[1])
        }
        guard let d, !d.isEmpty else { throw ShareError.notARampLink }
        return try decode(payload: d, limits: limits)
    }

    /// Decodes a bare base64url payload.
    public static func decode(payload: String, limits: ProfileLimits = .default) throws -> Decoded {
        guard payload.count <= maxPayloadChars else { throw ShareError.tooLarge }
        guard let bytes = fromBase64URL(payload) else { throw ShareError.malformedBase64 }
        return try decode(bytes: bytes, limits: limits)
    }

    public static func decode(bytes: [UInt8], limits: ProfileLimits = .default) throws -> Decoded {
        guard bytes.count <= maxPayloadChars else { throw ShareError.tooLarge }
        guard bytes.count >= 3 else { throw ShareError.truncated }
        // Version first, so a future format reports "newer" rather than "damaged".
        guard bytes[0] == currentVersion else { throw ShareError.unsupportedVersion(bytes[0]) }
        let body = Array(bytes.dropLast(2))
        let sum = UInt16(bytes[bytes.count - 2]) << 8 | UInt16(bytes[bytes.count - 1])
        guard crc16(body) == sum else { throw ShareError.checksum }

        var r = Reader(body)
        _ = try r.u8()   // version
        let nameLen = Int(try r.u8())
        guard nameLen <= maxWireNameBytes else { throw ShareError.badName }
        guard let rawName = String(bytes: try r.take(nameLen), encoding: .utf8) else { throw ShareError.badName }
        guard let interp = interpFrom(try r.u8()) else { throw ShareError.badInterpolation }
        let nk = Int(try r.u8())
        guard nk <= maxWireKeyframes else { throw ShareError.tooLarge }
        var kfs: [RampKeyframe] = []
        for _ in 0..<nk {
            let t = Double(try r.u16())
            let f = Double(try r.u16())
            kfs.append(RampKeyframe(t, f))
        }
        let nb = Int(try r.u8())
        guard nb <= maxWireBoosts else { throw ShareError.tooLarge }
        var boosts: [RampBoost] = []
        for _ in 0..<nb { boosts.append(RampBoost(atS: Double(try r.u16()))) }
        guard r.isAtEnd else { throw ShareError.trailingBytes }

        let v = RampCurve(interpolation: interp, keyframes: kfs, boosts: boosts).validated(limits: limits)
        guard v.isValid else { throw ShareError.invalidCurve }
        guard v.curve.keyframes.count >= 2 else { throw ShareError.notEnoughKeyframes }
        var adj = v.adjustments
        var name = ProfileName.sanitizedForWrite(rawName, maxBytes: limits.nameWriteMaxBytes)
        if name != rawName.trimmingCharacters(in: .whitespacesAndNewlines) {
            adj.append(ProfileAdjustment(field: .name, reason: .truncated, requested: rawName, applied: name))
        }
        if name.isEmpty { name = fallbackName }
        return Decoded(name: name, curve: v.curve, adjustments: adj)
    }

    // MARK: Wire helpers

    private static func interpCode(_ i: RampInterpolation) -> UInt8 {
        switch i { case .step: return 0; case .linear: return 1; case .easeIn: return 2; case .easeOut: return 3 }
    }

    private static func interpFrom(_ b: UInt8) -> RampInterpolation? {
        switch b { case 0: return .step; case 1: return .linear; case 2: return .easeIn; case 3: return .easeOut; default: return nil }
    }

    private static func wire(_ v: Double) -> UInt16 {
        guard v.isFinite else { return 0 }
        return UInt16(Swift.min(Swift.max(v.rounded(), 0), 65535))
    }

    private static func u16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }

    /// CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF).
    static func crc16(_ data: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for b in data {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 { crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1 }
        }
        return crc
    }

    static func base64URL(_ bytes: [UInt8]) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func fromBase64URL(_ s: String) -> [UInt8]? {
        guard !s.isEmpty else { return nil }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        guard s.allSatisfy({ allowed.contains($0) }), s.count % 4 != 1 else { return nil }
        var b = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b.count % 4 != 0 { b += "=" }
        guard let d = Data(base64Encoded: b) else { return nil }
        return [UInt8](d)
    }

    private struct Reader {
        let bytes: [UInt8]
        var i = 0
        init(_ b: [UInt8]) { bytes = b }
        var isAtEnd: Bool { i == bytes.count }
        mutating func u8() throws -> UInt8 {
            guard i < bytes.count else { throw ShareError.truncated }
            defer { i += 1 }
            return bytes[i]
        }
        mutating func u16() throws -> UInt16 {
            let a = try u8()
            let b = try u8()
            return UInt16(a) << 8 | UInt16(b)
        }
        mutating func take(_ n: Int) throws -> [UInt8] {
            guard n >= 0, i + n <= bytes.count else { throw ShareError.truncated }
            defer { i += n }
            return Array(bytes[i..<(i + n)])
        }
    }
}
