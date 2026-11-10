// LightColor.swift — RGB color value, lighting paths, write descriptors and shared math.
import Foundation

/// An 8-bit RGB color for device LEDs.
public struct LightColor: Hashable, Codable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) { self.r = r; self.g = g; self.b = b }

    /// Rounds and clamps each channel to 0…255 (NaN → 0), like MinceWare's `max(0,min(255,round(x)))`.
    public init(clamping r: Double, _ g: Double, _ b: Double) {
        self.r = LightingMath.clampByte(r); self.g = LightingMath.clampByte(g); self.b = LightingMath.clampByte(b)
    }

    /// Parses `#rrggbb` or `rrggbb` (case-insensitive). Returns nil for anything else.
    public init?(hex: String) {
        var s = Substring(hex.trimmingCharacters(in: .whitespaces))
        if s.hasPrefix("#") { s = s.dropFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(r: UInt8((v >> 16) & 0xFF), g: UInt8((v >> 8) & 0xFF), b: UInt8(v & 0xFF))
    }

    public var hex: String {
        let digits = Array("0123456789abcdef")
        return "#" + [r, g, b].map { String([digits[Int($0 >> 4)], digits[Int($0 & 0xF)]]) }.joined()
    }

    public var components: [UInt8] { [r, g, b] }

    public static let black = LightColor(r: 0, g: 0, b: 0)
    public static let white = LightColor(r: 255, g: 255, b: 255)
}

/// Device paths used by lighting (§6.7). Strings only; M6 integration routes them to the device.
public enum LightingPaths {
    public static let lanternCommand = "/p/app/ltrn/cmd"
    public static let lanternColor = "/p/app/ltrn/colr"
    public static let lanternTime = "/p/app/ltrn/time"
    public static let brightness = "/u/app/ui/lbrt"
    public static let stealth = "/u/app/ui/stlm"
    public static let previewColor = "/p/app/led/pclr"
    /// Profile color for slot 0…3. Returns nil for any other slot.
    public static func profileColor(slot: Int) -> String? {
        (0...3).contains(slot) ? "/u/app/hc/\(slot)/colr" : nil
    }
}

/// One planned device write: target path, encoded bytes, and whether to set the truncate flag
/// (required for every variable-length value: CBOR docs, preview colors).
public struct LightingWrite: Equatable, Sendable {
    public var path: String
    public var value: Data
    public var truncate: Bool
    public init(path: String, value: Data, truncate: Bool) {
        self.path = path; self.value = value; self.truncate = truncate
    }
}

public enum LightingError: Error, Equatable, Sendable {
    case noColors
    case notEnoughColors(mood: LightingMood, needed: Int, got: Int)
    case notANumber(String)
    case unsupportedOnDevice(String)
    case unreadableBrightnessFormat(length: Int)
    case invalidSlot(Int)
}

/// Numeric helpers shared by the encoders. Namespaced to avoid collisions with other modules.
public enum LightingMath {
    /// JavaScript `Math.round`: halves round toward +∞ (`-2.5 → -2`, `2.5 → 3`).
    /// MinceWare's fixed-point values depend on this exact rule.
    public static func jsRound(_ x: Double) -> Int64 {
        guard x.isFinite else { return 0 }
        return Int64((x + 0.5).rounded(.down))
    }

    public static func clampByte(_ x: Double) -> UInt8 {
        guard !x.isNaN else { return 0 }
        return UInt8(max(0, min(255, jsRound(x))))
    }

    public static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { max(lo, min(hi, x)) }

    /// Rejects NaN/∞ with a clear error (§12.1), then clamps.
    public static func checked(_ x: Double, _ lo: Double, _ hi: Double, name: String) throws -> Double {
        guard x.isFinite else { throw LightingError.notANumber(name) }
        return clamp(x, lo, hi)
    }
}
