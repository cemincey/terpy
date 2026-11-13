import Foundation

/// A built-in ramp preset for the Heat tab's "Temperature ramps" section: either one of the
/// MinceWare parametric shapes (offset around the profile's own temperature) or one of the §7.4
/// preset curves (absolute keyframes, scaled around the preset target by intensity).
///
/// Applying a ramp preset only produces a `RampCurve` for a library profile. It never starts heat:
/// ramps run only inside a cycle the owner started (§12.1), and every keyframe is clamped to the
/// device limits (≤ the ramp ceiling, < 600 °F).
public struct RampPreset: Sendable, Equatable, Identifiable {
    public enum Source: Sendable, Equatable {
        case shape(RampShape)
        /// A §7.4 preset's keyframes (`BuiltInPresets` id).
        case presetCurve(String)
    }

    public var id: String
    public var name: String
    public var intent: String
    public var source: Source

    public init(id: String, name: String, intent: String, source: Source) {
        self.id = id
        self.name = name
        self.intent = intent
        self.source = source
    }

    public static let minIntensity = 0.5
    public static let maxIntensity = 1.5
    /// Keyframes sampled from a parametric shape (≤ `RampCurve.maxKeyframes`).
    public static let shapeSamples = 9

    public static func clampIntensity(_ v: Double) -> Double {
        v.isFinite ? Swift.min(Swift.max(v, minIntensity), maxIntensity) : 1
    }

    /// The preset's suggested target when it is a §7.4 curve (nil for shapes: they follow the profile).
    public var suggestedTargetF: Double? {
        if case .presetCurve(let pid) = source { return BuiltInPresets.preset(id: pid)?.targetF }
        return nil
    }

    /// The curve for a profile at `baseF` running `durationS` seconds, at `intensity` (0.5–1.5),
    /// snapped to the editor grid (5 °F / 1 s) and validated against `limits`. Never nil-shaped:
    /// always ≥ 2 keyframes for a positive duration.
    public func curve(baseF: Double, durationS: Double, intensity: Double = 1,
                      limits: ProfileLimits = .default) -> RampCurve {
        let k = Self.clampIntensity(intensity)
        let dur = durationS.isFinite ? Swift.min(Swift.max(durationS.rounded(), limits.minTimeS), limits.maxTimeS) : 40
        let base = baseF.isFinite ? baseF : limits.minTempF
        var raw: RampCurve
        switch source {
        case .shape(let shape):
            let ramp = ParametricRamp(shape: shape, baseF: base, intensity: k)
            var kfs: [RampKeyframe] = []
            let n = Self.shapeSamples
            for i in 0..<n {
                let p = Double(i) / Double(n - 1)
                kfs.append(RampKeyframe(p * dur, ramp.targetF(progress: p, limits: limits)))
            }
            raw = RampCurve(interpolation: .linear, keyframes: kfs)
        case .presetCurve(let pid):
            guard let preset = BuiltInPresets.preset(id: pid), let src = preset.effectiveRamp,
                  src.durationS > 0 else {
                raw = RampCurve.flat(base, durationS: dur)
                break
            }
            // Shift the curve so its target sits on the profile's base, scale the swing by
            // intensity, and stretch its timeline to the profile's duration.
            let timeScale = dur / src.durationS
            let kfs = src.sortedKeyframes.map { kf in
                RampKeyframe(kf.timeS * timeScale, base + k * (kf.tempF - preset.targetF))
            }
            let boosts = src.boosts.map { RampBoost(atS: ($0.atS * timeScale).rounded()) }
            raw = RampCurve(interpolation: src.interpolation, keyframes: kfs, boosts: boosts)
        }
        let v = raw.snapped().validated(limits: limits)
        if v.curve.keyframes.count >= 2 { return v.curve }
        return RampCurve.flat(Swift.min(Swift.max(base, limits.minTempF), limits.rampCeilingF), durationS: dur)
    }

    /// Normalized preview points (x = progress 0–1, y = 0–1 across the curve's own min…max;
    /// a flat curve sits at 0.5) for the mini curve. `count` ≥ 2.
    public func previewPoints(count: Int = 24, baseF: Double = 500, intensity: Double = 1) -> [(x: Double, y: Double)] {
        let c = curve(baseF: baseF, durationS: 60, intensity: intensity)
        let n = Swift.max(count, 2)
        let d = Swift.max(c.durationS, 1)
        var temps: [Double] = []
        for i in 0..<n { temps.append(c.value(at: d * Double(i) / Double(n - 1)) ?? baseF) }
        let lo = temps.min() ?? 0, hi = temps.max() ?? 0
        let span = hi - lo
        return temps.enumerated().map { i, t in
            (x: Double(i) / Double(n - 1), y: span > 0 ? (t - lo) / span : 0.5)
        }
    }
}

/// The built-in ramp presets: the parametric shapes first, then the §7.4 preset curves that have a ramp.
public enum BuiltInRampPresets {
    public static let all: [RampPreset] = [
        RampPreset(id: "shape-terp", name: "Terp", intent: "Starts cool to keep flavor, then eases up to finish the dab.", source: .shape(.terp)),
        RampPreset(id: "shape-rise", name: "Rise", intent: "Steady climb from below your temp to above it.", source: .shape(.rise)),
        RampPreset(id: "shape-banger", name: "Banger", intent: "Hot first hit that falls away; like a fresh banger cooling.", source: .shape(.banger)),
        RampPreset(id: "shape-finish", name: "Finish", intent: "Holds your temp, then a hot push to clear the chamber.", source: .shape(.finish)),
        RampPreset(id: "match-rosin", name: "Rosin match", intent: "Low hold for rosin, rising back to your temp.", source: .shape(.match(.rosin))),
        RampPreset(id: "match-resin", name: "Resin / badder match", intent: "Gentle even climb for live resin and badder.", source: .shape(.match(.resin))),
        RampPreset(id: "match-shatter", name: "Shatter match", intent: "A little cooler to start, warmer to finish.", source: .shape(.match(.shatter))),
        RampPreset(id: "match-distillate", name: "Distillate match", intent: "Holds steady, small rise late in the cycle.", source: .shape(.match(.distillate))),
        RampPreset(id: "match-diamonds", name: "Diamonds match", intent: "Runs hotter throughout for THCa diamonds.", source: .shape(.match(.diamonds))),
        RampPreset(id: "curve-flavor", name: "Flavor curve", intent: "Taste first; gentle rise keeps terpenes, more vapor at the end.", source: .presetCurve("flavor")),
        RampPreset(id: "curve-balanced", name: "Balanced curve", intent: "Taste and clouds in one; eases in.", source: .presetCurve("balanced")),
        RampPreset(id: "curve-max-vapor", name: "Max Vapor curve", intent: "Biggest clouds, with a boost late if the device allows it.", source: .presetCurve("max-vapor")),
        RampPreset(id: "curve-session", name: "Session step", intent: "Steps up halfway for a second person or draw.", source: .presetCurve("session")),
        RampPreset(id: "curve-rosin", name: "Rosin curve", intent: "Rosin and live rosin, a slow climb.", source: .presetCurve("rosin")),
        RampPreset(id: "curve-diamonds", name: "Diamonds curve", intent: "THCa diamonds need more heat; climbs hot.", source: .presetCurve("diamonds")),
    ]

    public static func preset(id: String) -> RampPreset? { all.first { $0.id == id } }
}
