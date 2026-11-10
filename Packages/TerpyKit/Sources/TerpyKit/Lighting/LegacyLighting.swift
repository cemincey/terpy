// LegacyLighting.swift — the 8-byte lantern color format for non-Proxy devices (Peak Pro etc.).
// `[R, G, B, 0, mode, 0, 0, 0]` — report 03 §A.5 (MinceWare `Xn`/`Yn`), §B.5 (puffsn0w).
import Foundation

/// Hardware animation modes understood by the legacy 8-byte format.
public enum LegacyLanternMode: UInt8, CaseIterable, Codable, Sendable {
    case staticColor = 1
    case breathing = 5
    case rising = 6
    case circling = 7
    case circlingSlow = 0x15

    public var displayName: String {
        switch self {
        case .staticColor: "Static"
        case .breathing: "Breathing"
        case .rising: "Rising"
        case .circling: "Circling"
        case .circlingSlow: "Circling (slow)"
        }
    }
}

public enum LegacyLightingEncoder {
    /// Encodes one color + mode as `[R,G,B,0,mode,0,0,0]`.
    public static func encode(_ color: LightColor, mode: LegacyLanternMode = .staticColor) -> Data {
        Data([color.r, color.g, color.b, 0, mode.rawValue, 0, 0, 0])
    }

    /// Decodes an 8-byte legacy value. Returns nil for the wrong length or an unknown mode byte.
    public static func decode(_ data: Data) -> (color: LightColor, mode: LegacyLanternMode)? {
        let b = [UInt8](data)
        guard b.count == 8, let mode = LegacyLanternMode(rawValue: b[4]) else { return nil }
        return (LightColor(r: b[0], g: b[1], b: b[2]), mode)
    }
}
