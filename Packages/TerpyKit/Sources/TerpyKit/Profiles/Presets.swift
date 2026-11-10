import Foundation

/// A built-in or user preset (§7.4, Appendix B JSON shape).
public struct Preset: Sendable, Equatable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var nickname: String?
    /// Target °F. Ignored when `usesDeviceMinimum` is true (the Warm Q-tip care preset).
    public var targetF: Double
    public var durationS: Double
    public var ramp: RampCurve?
    /// Boost times (s); stored at top level as in Appendix B and merged into the ramp's schedule.
    public var boosts: [RampBoost]
    public var lightingPresetId: String?
    public var countsTowardStats: Bool
    public var usesDeviceMinimum: Bool
    public var intent: String?

    public init(id: String, name: String, nickname: String? = nil, targetF: Double, durationS: Double,
                ramp: RampCurve? = nil, boosts: [RampBoost] = [], lightingPresetId: String? = nil,
                countsTowardStats: Bool = true, usesDeviceMinimum: Bool = false, intent: String? = nil) {
        self.id = id
        self.name = name
        self.nickname = nickname
        self.targetF = targetF
        self.durationS = durationS
        self.ramp = ramp
        self.boosts = boosts
        self.lightingPresetId = lightingPresetId
        self.countsTowardStats = countsTowardStats
        self.usesDeviceMinimum = usesDeviceMinimum
        self.intent = intent
    }

    enum CodingKeys: String, CodingKey {
        case id, name, nickname, targetF, durationS, ramp, boosts, lightingPresetId, countsTowardStats, usesDeviceMinimum, intent
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        nickname = try c.decodeIfPresent(String.self, forKey: .nickname)
        targetF = try c.decode(Double.self, forKey: .targetF)
        durationS = try c.decode(Double.self, forKey: .durationS)
        ramp = try c.decodeIfPresent(RampCurve.self, forKey: .ramp)
        boosts = try c.decodeIfPresent([RampBoost].self, forKey: .boosts) ?? []
        lightingPresetId = try c.decodeIfPresent(String.self, forKey: .lightingPresetId)
        countsTowardStats = try c.decodeIfPresent(Bool.self, forKey: .countsTowardStats) ?? true
        usesDeviceMinimum = try c.decodeIfPresent(Bool.self, forKey: .usesDeviceMinimum) ?? false
        intent = try c.decodeIfPresent(String.self, forKey: .intent)
    }

    /// Target after resolving "device minimum" (unclamped otherwise).
    public func resolvedTargetF(limits: ProfileLimits) -> Double {
        usesDeviceMinimum ? limits.minTempF : targetF
    }

    /// The ramp with the preset's top-level boosts merged in (nil for flat presets with no boosts).
    public var effectiveRamp: RampCurve? {
        guard var r = ramp else {
            return boosts.isEmpty ? nil : RampCurve(keyframes: [RampKeyframe(0, targetF), RampKeyframe(durationS, targetF)], boosts: boosts)
        }
        for b in boosts where !r.boosts.contains(b) { r.boosts.append(b) }
        return r
    }

    /// Builds a library profile from the preset and clamps it to the device (UI shows the clamps).
    public func makeProfile(id: String = UUID().uuidString, limits: ProfileLimits = .default,
                            at date: Date = Date(timeIntervalSince1970: 0)) -> ProfileValidation {
        let p = Profile(id: id, name: name, tempF: resolvedTargetF(limits: limits), timeS: durationS,
                        ramp: effectiveRamp, lightingPresetId: lightingPresetId,
                        tags: ["preset:" + self.id] + (countsTowardStats ? [] : ["care"]),
                        createdAt: date)
        return ProfileValidator.validate(p, limits: limits)
    }
}

/// The eight built-in presets from §7.4, embedded as a JSON string literal (no package resources,
/// so it builds identically on Windows, Linux and iOS).
public enum BuiltInPresets {
    public static let defaultPresetId = "balanced"

    /// Appendix B shape. Ramps are keyframes over the preset's duration; "flat" presets have none.
    public static let json = #"""
    [
      { "id": "flavor", "name": "Flavor", "nickname": "Terp Sipper", "targetF": 455, "durationS": 50,
        "ramp": { "interpolation": "linear", "keyframes": [[0, 440], [50, 470]] },
        "boosts": [], "lightingPresetId": "terp-glow", "countsTowardStats": true,
        "intent": "Taste first; gentle rise keeps terpenes, more vapor at the end." },
      { "id": "balanced", "name": "Balanced", "nickname": "Happy Medium", "targetF": 510, "durationS": 40,
        "ramp": { "interpolation": "easeIn", "keyframes": [[0, 495], [40, 525]] },
        "boosts": [], "lightingPresetId": "ember-breathe", "countsTowardStats": true,
        "intent": "Taste and clouds in one. Default preset." },
      { "id": "max-vapor", "name": "Max Vapor", "nickname": "Cloud Chaser", "targetF": 575, "durationS": 35,
        "ramp": { "interpolation": "linear", "keyframes": [[0, 555], [35, 590]] },
        "boosts": [{ "atS": 22 }], "lightingPresetId": "inferno", "countsTowardStats": true,
        "intent": "Biggest clouds; harshest." },
      { "id": "low-and-slow", "name": "Low & Slow", "targetF": 430, "durationS": 75,
        "boosts": [], "lightingPresetId": "cool-drift", "countsTowardStats": true,
        "intent": "Long, cool sips." },
      { "id": "session", "name": "Session", "nickname": "Pass It Around", "targetF": 500, "durationS": 90,
        "ramp": { "interpolation": "step", "keyframes": [[0, 490], [45, 515], [90, 515]] },
        "boosts": [], "lightingPresetId": "party-cycle", "countsTowardStats": true,
        "intent": "Several people or several draws." },
      { "id": "rosin", "name": "Rosin", "targetF": 470, "durationS": 45,
        "ramp": { "interpolation": "linear", "keyframes": [[0, 460], [45, 485]] },
        "boosts": [], "lightingPresetId": "amber-pulse", "countsTowardStats": true,
        "intent": "Rosin and live rosin." },
      { "id": "diamonds", "name": "Diamonds", "targetF": 545, "durationS": 40,
        "ramp": { "interpolation": "linear", "keyframes": [[0, 530], [40, 560]] },
        "boosts": [], "lightingPresetId": "ice-sparkle", "countsTowardStats": true,
        "intent": "THCa diamonds need more heat." },
      { "id": "warm-qtip", "name": "Warm Q-tip", "targetF": 350, "durationS": 20, "usesDeviceMinimum": true,
        "boosts": [], "lightingPresetId": "care-white", "countsTowardStats": false,
        "intent": "Warms the chamber for a cotton-swab clean; not counted in stats or faceoffs." }
    ]
    """#

    /// Decoded presets. The JSON is a compile-time constant covered by tests, so a decode failure
    /// is a programming error.
    public static let all: [Preset] = {
        do { return try JSONDecoder().decode([Preset].self, from: Data(json.utf8)) }
        catch { preconditionFailure("BuiltInPresets.json is malformed: \(error)") }
    }()

    public static func preset(id: String) -> Preset? { all.first { $0.id == id } }
}
