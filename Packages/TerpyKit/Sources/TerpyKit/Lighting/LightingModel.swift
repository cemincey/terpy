// LightingModel.swift — looks, effects, per-phase lighting, presets, device capability split.
// §7.7. Device-side moods only: nothing here schedules host-timed animation.
import Foundation

// MARK: - Looks

/// A named multi-color palette. The 10 built-ins come from MinceWare (report 03 §A.5).
public struct LightingLook: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var colors: [LightColor]

    public init(id: String, name: String, colors: [LightColor]) {
        self.id = id; self.name = name; self.colors = colors
    }

    init(_ id: String, _ name: String, _ hex: [String]) {
        self.init(id: id, name: name, colors: hex.map { LightColor(hex: $0)! })
    }

    public static let ember = LightingLook("ember", "Ember", ["#ff3d00", "#ff8a00"])
    public static let glacier = LightingLook("glacier", "Glacier", ["#7fd4ff", "#e8f7ff"])
    public static let amethyst = LightingLook("amethyst", "Amethyst", ["#7b2cff", "#c18cff"])
    public static let jade = LightingLook("jade", "Jade", ["#00c389", "#7dffcf"])
    public static let sunset = LightingLook("sunset", "Sunset", ["#ff4e50", "#ff9f43", "#ffd166"])
    public static let roseQuartz = LightingLook("rose-quartz", "Rose Quartz", ["#ff7aa8", "#ffd1e1"])
    public static let goldenHour = LightingLook("golden-hour", "Golden Hour", ["#ffb000", "#ff6a00"])
    public static let deepSea = LightingLook("deep-sea", "Deep Sea", ["#0033ff", "#00b4ff", "#00ffd5"])
    public static let aurora = LightingLook("aurora", "Aurora", ["#00ff9c", "#00c3ff", "#8a3dff"])
    public static let moonlight = LightingLook("moonlight", "Moonlight", ["#e8ecff"])

    public static let builtIns: [LightingLook] = [
        .ember, .glacier, .amethyst, .jade, .sunset, .roseQuartz, .goldenHour, .deepSea, .aurora, .moonlight,
    ]
}

// MARK: - Effects

/// Mood settings: tempo 0…1, density (particle moods), inhale-reactive glow.
public struct MoodSettings: Hashable, Codable, Sendable {
    public var mood: LightingMood
    public var colors: [LightColor]
    public var tempo: Double
    public var density: Double?
    public var inhaleReactive: Bool

    public init(mood: LightingMood, colors: [LightColor], tempo: Double = 0.5, density: Double? = nil,
                inhaleReactive: Bool = false) {
        self.mood = mood; self.colors = colors; self.tempo = tempo; self.density = density
        self.inhaleReactive = inhaleReactive
    }
}

/// What the LEDs show. `.solid` is 1–6 still colors; `.legacy` is a hardware mode for 8-byte devices.
public enum LightingEffect: Hashable, Codable, Sendable {
    case off
    case solid(colors: [LightColor], inhaleReactive: Bool)
    case mood(MoodSettings)
    case legacy(color: LightColor, mode: LegacyLanternMode)

    public var requiresProxy: Bool {
        switch self {
        case .mood: true
        case .solid(let c, let inhale): c.count > 1 || inhale
        case .off, .legacy: false
        }
    }
}

// MARK: - Capabilities

/// Which lighting encoding a device speaks. The Proxy takes CBOR documents; everything else the
/// legacy 8-byte format. Proxy-only features (moods, multi-color, preview, profile colors) are hidden otherwise.
public enum LightingCapability: String, Codable, Sendable {
    case proxyCBOR
    case legacy8Byte

    /// Proxy is detected from the chamber type (`/p/htr/chmt` 4 or 5; §6.7). [UNCONFIRMED] on
    /// device: MinceWare also uses the profile-0 color format as a hint.
    public static func from(chamberType: UInt8?) -> LightingCapability {
        guard let c = chamberType else { return .legacy8Byte }
        return (c == 4 || c == 5) ? .proxyCBOR : .legacy8Byte
    }

    public var availableMoods: [LightingMood] { self == .proxyCBOR ? LightingMood.allCases : [] }
    public var legacyModes: [LegacyLanternMode] { self == .legacy8Byte ? LegacyLanternMode.allCases : [] }
    public var supportsPreview: Bool { self == .proxyCBOR }
    public var supportsProfileColor: Bool { self == .proxyCBOR }
    public var maxColors: Int { self == .proxyCBOR ? 6 : 1 }

    public func supports(_ effect: LightingEffect) -> Bool {
        switch (self, effect) {
        case (_, .off): true
        case (.proxyCBOR, .legacy): false
        case (.proxyCBOR, _): true
        case (.legacy8Byte, let e): !e.requiresProxy
        }
    }

    /// Encodes an effect for the lantern color path. `.off` has no color value (use `cmd [0]`).
    public func encode(_ effect: LightingEffect) throws -> Data? {
        switch (self, effect) {
        case (_, .off): return nil
        case (.proxyCBOR, .solid(let c, let inhale)):
            return try ProxyLightingEncoder.staticColors(c, inhaleReactive: inhale)
        case (.proxyCBOR, .mood(let m)):
            return try ProxyLightingEncoder.mood(m.mood, colors: m.colors, tempo: m.tempo,
                                                 inhaleReactive: m.inhaleReactive, density: m.density)
        case (.proxyCBOR, .legacy(let c, _)):
            // Proxy wants CBOR (MinceWare `setLanternColor`): fall back to a still color.
            return try ProxyLightingEncoder.staticColors([c])
        case (.legacy8Byte, .solid(let c, let inhale)):
            guard let first = c.first else { throw LightingError.noColors }
            guard c.count == 1, !inhale else { throw LightingError.unsupportedOnDevice("multi-color or inhale-reactive") }
            return LegacyLightingEncoder.encode(first, mode: .staticColor)
        case (.legacy8Byte, .legacy(let c, let mode)):
            return LegacyLightingEncoder.encode(c, mode: mode)
        case (.legacy8Byte, .mood(let m)):
            throw LightingError.unsupportedOnDevice("\(m.mood.rawValue) mood (Proxy only)")
        }
    }
}

// MARK: - Per-phase lighting

/// Heat-cycle phases that can carry their own lighting.
public enum LightingPhase: String, CaseIterable, Codable, Sendable {
    case idle, preheat, ready, active, cooldown
}

/// Lighting per phase, saved per profile. A missing phase falls back to `idle`, then to nil
/// (leave the device's own lighting alone).
public struct PhaseLighting: Hashable, Codable, Sendable {
    public var effects: [LightingPhase: LightingEffect]

    public init(_ effects: [LightingPhase: LightingEffect] = [:]) { self.effects = effects }

    public func effect(for phase: LightingPhase) -> LightingEffect? { effects[phase] ?? effects[.idle] }

    /// One effect for every phase.
    public static func uniform(_ e: LightingEffect) -> PhaseLighting {
        PhaseLighting(Dictionary(uniqueKeysWithValues: LightingPhase.allCases.map { ($0, e) }))
    }

    /// The lantern-color write for a phase change, or nil when nothing should be written
    /// (no effect configured, or the same encoded bytes as the previous phase — avoids BLE churn).
    public func write(entering phase: LightingPhase, from previous: LightingPhase?,
                      capability: LightingCapability) throws -> LightingWrite? {
        guard let e = effect(for: phase), let bytes = try capability.encode(e) else { return nil }
        if let prev = previous, let pe = effect(for: prev), let pb = try? capability.encode(pe), pb == bytes {
            return nil
        }
        return LanternControl.color(bytes)
    }

    /// Effects the device can't show are replaced by a still of their first color (or removed).
    public func adapted(to capability: LightingCapability) -> PhaseLighting {
        var out: [LightingPhase: LightingEffect] = [:]
        for (p, e) in effects {
            if capability.supports(e) { out[p] = e; continue }
            let first: LightColor?
            switch e {
            case .mood(let m): first = m.colors.first
            case .solid(let c, _): first = c.first
            case .legacy(let c, _): first = c
            case .off: first = nil
            }
            if let f = first {
                out[p] = capability == .proxyCBOR ? .solid(colors: [f], inhaleReactive: false)
                                                  : .legacy(color: f, mode: .staticColor)
            }
        }
        return PhaseLighting(out)
    }
}

// MARK: - Presets

/// A named, reusable lighting setup.
public struct LightingPreset: Hashable, Codable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var phases: PhaseLighting
    /// 5…100, or nil to leave brightness as is.
    public var brightnessPercent: Double?
    public var stealth: Bool

    public init(id: String, name: String, phases: PhaseLighting, brightnessPercent: Double? = nil, stealth: Bool = false) {
        self.id = id; self.name = name; self.phases = phases
        self.brightnessPercent = brightnessPercent.map { LightingMath.clamp($0.isFinite ? $0 : 100, 5, 100) }
        self.stealth = stealth
    }

    /// A preset that shows a look as a still gradient in every phase.
    public static func fromLook(_ look: LightingLook) -> LightingPreset {
        LightingPreset(id: "look-\(look.id)", name: look.name,
                       phases: .uniform(.solid(colors: look.colors, inhaleReactive: false)))
    }

    /// The 10 built-in looks as presets.
    public static var builtIns: [LightingPreset] { LightingLook.builtIns.map(fromLook) }

    /// Presets the built-in profile presets name (`Profile.lightingPresetId`).
    public static let profilePresets: [LightingPreset] = [
        LightingPreset(id: "terp-glow", name: "Terp glow",
                       phases: .uniform(.solid(colors: LightingLook.jade.colors, inhaleReactive: false))),
        LightingPreset(id: "ember-breathe", name: "Ember breathe",
                       phases: .uniform(.mood(MoodSettings(mood: .fade, colors: LightingLook.ember.colors, tempo: 0.35)))),
    ]

    /// Finds the preset a profile's `lightingPresetId` names: the profile presets, the 10 looks
    /// (`look-<id>` or the bare look id), then the owner's saved presets. nil = no such preset.
    public static func resolve(id: String, saved: [LightingPreset]) -> LightingPreset? {
        let all = profilePresets + builtIns + saved
        if let p = all.first(where: { $0.id == id }) { return p }
        return builtIns.first { $0.id == "look-\(id)" }
    }
}
