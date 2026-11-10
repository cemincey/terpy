import Foundation

/// Temperature unit the UI shows. Protocol values are always Â°C on the wire (Â§6).
public enum TempUnit: String, Codable, Sendable {
    case fahrenheit = "F"
    case celsius = "C"
}

/// Fahrenheit/Celsius conversions, used everywhere the UI meets the wire format.
public enum Temperature {
    public static func fToC(_ f: Double) -> Double { (f - 32) * 5 / 9 }
    public static func cToF(_ c: Double) -> Double { c * 9 / 5 + 32 }
}

/// Device-independent safety limits in Â°F. Per-device limits read from the hardware
/// layer on top of these at M1; nothing may ever exceed `hardCutoffF`. See Â§12.1.
public struct HeatLimits: Sendable, Equatable {
    public let minF: Double
    public let maxF: Double

    /// Absolute hard cutoff (Â°F). No profile, preset or ramp may request at or above this.
    public static let hardCutoffF: Double = 600

    public init(minF: Double = 350, maxF: Double = 590) {
        precondition(minF < maxF, "minF must be below maxF")
        precondition(maxF < Self.hardCutoffF, "maxF must be below the hard cutoff")
        self.minF = minF
        self.maxF = maxF
    }

    /// Clamp a requested temperature into `[minF, maxF]`. Non-finite input falls back to `minF`.
    public func clamp(_ f: Double) -> Double {
        guard f.isFinite else { return minF }
        return Swift.min(Swift.max(f, minF), maxF)
    }
}

/// Namespace + build stamp so the app can prove it links TerpyKit.
public enum TerpyKit {
    public static let version = "0.1.0"
}
