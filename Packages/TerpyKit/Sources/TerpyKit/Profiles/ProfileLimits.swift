import Foundation

/// Device limits that profile validation, slot writes and ramps clamp against (§7.3, §6.9, §12.1).
///
/// All temperatures are °F, all times seconds. Defaults are the values both research apps agree on.
/// The struct is self-correcting: whatever it is constructed with, `maxTempF` stays below the
/// 600 °F hard cutoff and `minTempF < maxTempF`, so nothing built on it can ever ask for ≥600 °F.
///
/// Kept separate from `HeatLimits` (owned by M1) on purpose; M5 integration can build one from the other.
public struct ProfileLimits: Sendable, Equatable, Codable {
    /// Absolute hard cutoff (°F). Nothing may ever request at or above this.
    public static let hardCutoffF: Double = 600
    /// Absolute ceiling for any ramp or profile target, regardless of user settings (§7.5).
    public static let absoluteMaxF: Double = 590

    public let minTempF: Double
    public let maxTempF: Double
    /// User warn threshold (default 560 °F). Ramps never exceed min(warn, max, 590).
    public let warnTempF: Double
    public let minTimeS: Double
    public let maxTimeS: Double
    /// Boost temperature delta range (°F), and boost time range (s) — §A.4.6 step 6.
    public let maxBoostTempF: Double
    public let maxBoostTimeS: Double
    /// Hot-chamber interlock for profile writes (§6.9): no slot write above this chamber temp.
    public let hotChamberF: Double
    /// Name limits in UTF-8 bytes: write ≤ 16 (truncate flag), read up to 32.
    public let nameWriteMaxBytes: Int
    public let nameReadMaxBytes: Int
    public let slotCount: Int

    public init(minTempF: Double = 350, maxTempF: Double = 590, warnTempF: Double = 560,
                minTimeS: Double = 15, maxTimeS: Double = 120,
                maxBoostTempF: Double = 40, maxBoostTimeS: Double = 60,
                hotChamberF: Double = 480,
                nameWriteMaxBytes: Int = 16, nameReadMaxBytes: Int = 32, slotCount: Int = 4) {
        let fin = { (v: Double, d: Double) in v.isFinite ? v : d }
        let maxT = Swift.min(fin(maxTempF, 590), Self.absoluteMaxF)
        let minT = Swift.min(Swift.max(fin(minTempF, 350), 0), maxT - 1)
        self.minTempF = minT
        self.maxTempF = maxT
        self.warnTempF = Swift.min(Swift.max(fin(warnTempF, 560), minT), maxT)
        let minS = Swift.max(fin(minTimeS, 15), 1)
        self.minTimeS = minS
        self.maxTimeS = Swift.max(fin(maxTimeS, 120), minS)
        self.maxBoostTempF = Swift.max(fin(maxBoostTempF, 40), 0)
        self.maxBoostTimeS = Swift.max(fin(maxBoostTimeS, 60), 0)
        self.hotChamberF = Swift.min(fin(hotChamberF, 480), maxT)
        self.nameWriteMaxBytes = Swift.max(1, Swift.min(nameWriteMaxBytes, nameReadMaxBytes))
        self.nameReadMaxBytes = Swift.max(1, nameReadMaxBytes)
        self.slotCount = Swift.max(1, slotCount)
    }

    public static let `default` = ProfileLimits()

    /// The highest temperature a ramp may write: min(warn, max, 590) (§7.5).
    public var rampCeilingF: Double { Swift.min(warnTempF, maxTempF, Self.absoluteMaxF) }
}

/// °F/°C helpers local to M5 (the shared `Temperature` enum may move during M1).
enum M5Units {
    static func fToC(_ f: Double) -> Double { (f - 32) * 5 / 9 }
    static func cToF(_ c: Double) -> Double { c * 9 / 5 + 32 }
    /// A temperature *difference* in °F expressed in °C.
    static func deltaFToC(_ f: Double) -> Double { f * 5 / 9 }
}
