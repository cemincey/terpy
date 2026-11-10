import Foundation

/// How a ramp moves between keyframes (§7.5).
public enum RampInterpolation: String, Sendable, Codable, CaseIterable {
    /// Hold each keyframe's value until the next keyframe's time, then jump.
    case step
    case linear
    /// Slow start, fast finish (u²).
    case easeIn
    /// Fast start, slow finish (1 − (1 − u)²).
    case easeOut

    /// Maps segment progress u ∈ [0, 1] to blend weight ∈ [0, 1].
    public func weight(_ u: Double) -> Double {
        let x = Swift.min(Swift.max(u, 0), 1)
        switch self {
        case .step: return x >= 1 ? 1 : 0
        case .linear: return x
        case .easeIn: return x * x
        case .easeOut: return 1 - (1 - x) * (1 - x)
        }
    }
}

/// One curve point: seconds since the cycle went active → °F.
/// Codable as a two-element array `[seconds, °F]` (Appendix B).
public struct RampKeyframe: Sendable, Equatable, Codable {
    public var timeS: Double
    public var tempF: Double

    public init(_ timeS: Double, _ tempF: Double) {
        self.timeS = timeS
        self.tempF = tempF
    }

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        timeS = try c.decode(Double.self)
        tempF = try c.decode(Double.self)
        if !c.isAtEnd {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Keyframe must be [seconds, °F].")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(timeS)
        try c.encode(tempF)
    }
}

/// A scheduled device boost (`/p/app/mc` ← 9) during a ramp. Only fires while heating and only if
/// target + the device's boost delta stays ≤ the warn temperature (§6.9).
public struct RampBoost: Sendable, Equatable, Codable {
    public var atS: Double
    public init(atS: Double) { self.atS = atS }
}

/// A keyframed temperature curve plus an optional boost schedule (§7.5).
public struct RampCurve: Sendable, Equatable, Codable {
    public static let snapTempF: Double = 5
    public static let snapTimeS: Double = 1
    public static let maxKeyframes = 16

    public var interpolation: RampInterpolation
    public var keyframes: [RampKeyframe]
    public var boosts: [RampBoost]

    public init(interpolation: RampInterpolation = .linear, keyframes: [RampKeyframe], boosts: [RampBoost] = []) {
        self.interpolation = interpolation
        self.keyframes = keyframes
        self.boosts = boosts
    }

    enum CodingKeys: String, CodingKey { case interpolation, keyframes, boosts }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        interpolation = try c.decodeIfPresent(RampInterpolation.self, forKey: .interpolation) ?? .linear
        keyframes = try c.decode([RampKeyframe].self, forKey: .keyframes)
        boosts = try c.decodeIfPresent([RampBoost].self, forKey: .boosts) ?? []
    }

    /// A flat curve at one temperature.
    public static func flat(_ tempF: Double, durationS: Double) -> RampCurve {
        RampCurve(interpolation: .linear, keyframes: [RampKeyframe(0, tempF), RampKeyframe(durationS, tempF)])
    }

    /// Time of the last keyframe (0 for an empty curve).
    public var durationS: Double { keyframes.map(\.timeS).max() ?? 0 }

    /// Keyframes sorted by time (stable, so equal times keep their order).
    public var sortedKeyframes: [RampKeyframe] {
        keyframes.enumerated().sorted { a, b in
            a.element.timeS == b.element.timeS ? a.offset < b.offset : a.element.timeS < b.element.timeS
        }.map(\.element)
    }

    /// Curve value at `t` seconds (unclamped). Before the first keyframe → first value; after the
    /// last → last value. nil for an empty curve.
    public func value(at t: Double) -> Double? {
        let k = sortedKeyframes
        guard let first = k.first, let last = k.last else { return nil }
        guard t.isFinite else { return first.tempF }
        if t <= first.timeS { return first.tempF }
        if t >= last.timeS { return last.tempF }
        for i in 0..<(k.count - 1) {
            let a = k[i], b = k[i + 1]
            if t >= a.timeS && t < b.timeS {
                let span = b.timeS - a.timeS
                if span <= 0 { return b.tempF }
                let w = interpolation.weight((t - a.timeS) / span)
                return a.tempF + (b.tempF - a.tempF) * w
            }
        }
        return last.tempF
    }

    /// Snaps every keyframe to 5 °F and 1 s (editor grid), sorts, and keeps the last keyframe for
    /// any duplicate second. Boost times snap to 1 s.
    public func snapped() -> RampCurve {
        var bySecond: [Double: RampKeyframe] = [:]
        var order: [Double] = []
        for kf in sortedKeyframes {
            let s = RampKeyframe(Self.snap(kf.timeS, Self.snapTimeS), Self.snap(kf.tempF, Self.snapTempF))
            if bySecond[s.timeS] == nil { order.append(s.timeS) }
            bySecond[s.timeS] = s
        }
        let kfs = order.sorted().compactMap { bySecond[$0] }
        let bs = boosts.map { RampBoost(atS: Self.snap($0.atS, Self.snapTimeS)) }
        return RampCurve(interpolation: interpolation, keyframes: kfs, boosts: bs)
    }

    static func snap(_ v: Double, _ grid: Double) -> Double {
        guard v.isFinite else { return v }
        return (v / grid).rounded() * grid
    }

    public struct Validation: Sendable, Equatable {
        public let curve: RampCurve
        public let adjustments: [ProfileAdjustment]
        public let errors: [ProfileError]
        public var isValid: Bool { errors.isEmpty }
    }

    /// Sorts, drops non-finite points (as errors), clamps temps into [minTempF, rampCeiling] and
    /// times into [0, maxTimeS], caps the keyframe count, and drops boosts outside the curve.
    public func validated(limits: ProfileLimits = .default) -> Validation {
        var adj: [ProfileAdjustment] = []
        var err: [ProfileError] = []
        if keyframes.isEmpty {
            err.append(ProfileError(field: .ramp, message: "A ramp needs at least one keyframe."))
        }
        if keyframes.contains(where: { !$0.timeS.isFinite || !$0.tempF.isFinite }) {
            err.append(ProfileError(field: .ramp, message: "A keyframe is not a number."))
        }
        let sorted = sortedKeyframes
        if sorted != keyframes {
            adj.append(ProfileAdjustment(field: .ramp, reason: .reordered, requested: "unsorted", applied: "sorted by time"))
        }
        var out: [RampKeyframe] = []
        let ceiling = limits.rampCeilingF
        for kf in sorted where kf.timeS.isFinite && kf.tempF.isFinite {
            var c = kf
            if c.tempF > ceiling {
                adj.append(ProfileAdjustment(field: .ramp, reason: .aboveMaximum, requested: "\(ProfileValidator.fmt(kf.tempF)) °F @\(ProfileValidator.fmt(kf.timeS)) s", applied: "\(ProfileValidator.fmt(ceiling)) °F"))
                c.tempF = ceiling
            } else if c.tempF < limits.minTempF {
                adj.append(ProfileAdjustment(field: .ramp, reason: .belowMinimum, requested: "\(ProfileValidator.fmt(kf.tempF)) °F @\(ProfileValidator.fmt(kf.timeS)) s", applied: "\(ProfileValidator.fmt(limits.minTempF)) °F"))
                c.tempF = limits.minTempF
            }
            let t = Swift.min(Swift.max(c.timeS, 0), limits.maxTimeS)
            if t != c.timeS {
                adj.append(ProfileAdjustment(field: .ramp, reason: t < c.timeS ? .aboveMaximum : .belowMinimum, requested: "\(ProfileValidator.fmt(c.timeS)) s", applied: "\(ProfileValidator.fmt(t)) s"))
                c.timeS = t
            }
            out.append(c)
        }
        if out.count > Self.maxKeyframes {
            adj.append(ProfileAdjustment(field: .ramp, reason: .truncated, requested: "\(out.count) keyframes", applied: "\(Self.maxKeyframes) keyframes"))
            out = Array(out.prefix(Self.maxKeyframes))
        }
        let end = out.map(\.timeS).max() ?? 0
        var bs: [RampBoost] = []
        for b in boosts.sorted(by: { $0.atS < $1.atS }) {
            if b.atS.isFinite && b.atS >= 0 && b.atS <= Swift.max(end, limits.maxTimeS) {
                if !bs.contains(where: { $0.atS == b.atS }) { bs.append(b) }
                else { adj.append(ProfileAdjustment(field: .ramp, reason: .droppedDuplicate, requested: "boost @\(ProfileValidator.fmt(b.atS)) s", applied: "dropped")) }
            } else {
                adj.append(ProfileAdjustment(field: .ramp, reason: .aboveMaximum, requested: "boost @\(b.atS) s", applied: "dropped"))
            }
        }
        return Validation(curve: RampCurve(interpolation: interpolation, keyframes: out, boosts: bs),
                          adjustments: adj, errors: err)
    }
}
