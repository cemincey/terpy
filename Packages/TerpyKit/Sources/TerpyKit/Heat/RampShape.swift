import Foundation

/// Concentrate types for the "match" shapes (research 03 §A.6).
public enum RampConcentrate: String, Sendable, Codable, CaseIterable {
    case rosin, resin, badder, distillate, shatter, diamonds
}

/// Easing used by the custom parametric shape.
public enum RampShapeEasing: String, Sendable, Codable, CaseIterable {
    case linear, smooth, easeIn, easeOut

    func apply(_ x: Double) -> Double {
        switch self {
        case .linear: return x
        case .smooth: return RampMath.smooth(x)
        case .easeIn: return x * x
        case .easeOut: return 1 - (1 - x) * (1 - x)
        }
    }
}

/// MinceWare-style parametric ramp shapes: an offset in °F as a function of session progress
/// p ∈ [0, 1] (progress = elapsed / total, so it needs no time unit).
public enum RampShape: Sendable, Equatable, Codable {
    /// `lerp(−40, +10, smooth(hold(p, .25)))`
    case terp
    /// `lerp(−20, +40, p)`
    case rise
    /// `−60 + 100·(e^{−3p} − e^{−3}) / (1 − e^{−3})` — +40 down to −60.
    case banger
    /// `lerp(0, 50, hold(p, .75))`
    case finish
    case match(RampConcentrate)
    /// `lerp(start, end, easing(hold(p, hold)))`; start/end clamped to ±60 °F, hold to 0–0.9.
    case custom(startF: Double, endF: Double, easing: RampShapeEasing, hold: Double)

    public func offsetF(progress raw: Double) -> Double {
        let p = RampMath.unit(raw)
        switch self {
        case .terp: return RampMath.lerp(-40, 10, RampMath.smooth(RampMath.hold(p, 0.25)))
        case .rise: return RampMath.lerp(-20, 40, p)
        case .banger:
            let e3 = exp(-3.0)
            return -60 + 100 * (exp(-3 * p) - e3) / (1 - e3)
        case .finish: return RampMath.lerp(0, 50, RampMath.hold(p, 0.75))
        case .match(let c):
            switch c {
            case .rosin: return RampMath.lerp(-30, 0, RampMath.smooth(RampMath.hold(p, 0.3)))
            case .resin, .badder: return RampMath.lerp(-15, 15, p)
            case .distillate: return RampMath.lerp(0, 20, RampMath.hold(p, 0.75))
            case .shatter: return RampMath.lerp(-10, 25, p)
            case .diamonds: return RampMath.lerp(15, 40, RampMath.smooth(p))
            }
        case let .custom(s, e, easing, h):
            let start = RampMath.clampFinite(s, -60, 60, fallback: 0)
            let end = RampMath.clampFinite(e, -60, 60, fallback: 0)
            let hold = RampMath.clampFinite(h, 0, 0.9, fallback: 0)
            return RampMath.lerp(start, end, easing.apply(RampMath.hold(p, hold)))
        }
    }
}

/// A shape bound to a base temperature and intensity (0.5–1.5).
public struct ParametricRamp: Sendable, Equatable, Codable {
    public var shape: RampShape
    public var baseF: Double
    public var intensity: Double

    public init(shape: RampShape, baseF: Double, intensity: Double = 1) {
        self.shape = shape
        self.baseF = baseF
        self.intensity = intensity
    }

    public var clampedIntensity: Double { RampMath.clampFinite(intensity, 0.5, 1.5, fallback: 1) }

    /// `clamp(round(base + intensity·offset), minF, min(warn, max, 590))`. Non-finite base → minF.
    public func targetF(progress: Double, limits: ProfileLimits = .default) -> Double {
        guard baseF.isFinite else { return limits.minTempF }
        let v = (baseF + clampedIntensity * shape.offsetF(progress: progress)).rounded()
        return Swift.min(Swift.max(v, limits.minTempF), limits.rampCeilingF)
    }
}

enum RampMath {
    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    static func smooth(_ x: Double) -> Double { let u = unit(x); return u * u * (3 - 2 * u) }
    static func hold(_ p: Double, _ h: Double) -> Double { p <= h ? 0 : (p - h) / (1 - h) }
    static func unit(_ x: Double) -> Double { x.isFinite ? Swift.min(Swift.max(x, 0), 1) : 0 }
    static func clampFinite(_ v: Double, _ lo: Double, _ hi: Double, fallback: Double) -> Double {
        v.isFinite ? Swift.min(Swift.max(v, lo), hi) : fallback
    }
}
