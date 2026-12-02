// LanternFormats.swift — the lantern colour format ladder, timer encoding detection, per-device
// memory and the stronger Proxy detection (R7). Pure functions; the I/O lives in LanternService.
// Paths: lantern colour `/p/app/ltrn/colr`, timer `/p/app/ltrn/time`. Nothing here touches heat.
import Foundation

// MARK: - Colour formats

/// The three colour encodings Terpy will try on `/p/app/ltrn/colr`, in ladder order for a Proxy.
public enum LanternColorFormat: String, Codable, CaseIterable, Sendable {
    /// The Proxy CBOR document (`ProxyLightingEncoder`).
    case cbor
    /// The legacy 8-byte `[R,G,B,0,mode,0,0,0]`.
    case legacy8
    /// The format the device itself holds in `/u/app/hc/N/colr`, rebuilt around the new colour.
    case mirror

    public var displayName: String {
        switch self {
        case .cbor: "CBOR document"
        case .legacy8: "legacy 8-byte"
        case .mirror: "profile-colour mirror"
        }
    }
}

extension LightingEffect {
    /// The colours the effect shows ([] for off).
    public var colors: [LightColor] {
        switch self {
        case .off: []
        case .solid(let c, _): c
        case .mood(let m): m.colors
        case .legacy(let c, _): [c]
        }
    }
}

public enum LanternColorLadder {
    /// Order to try. A remembered format goes first; `startingAfter` (the format a previous attempt
    /// ended on) skips ahead for a manual "try the next format", wrapping when nothing is left.
    public static func order(capability: LightingCapability, remembered: LanternColorFormat?,
                             startingAfter: LanternColorFormat? = nil) -> [LanternColorFormat] {
        var base: [LanternColorFormat] = capability == .proxyCBOR ? [.cbor, .legacy8, .mirror] : [.legacy8, .mirror, .cbor]
        if let r = remembered, let i = base.firstIndex(of: r) { base.remove(at: i); base.insert(r, at: 0) }
        if let after = startingAfter, let i = base.firstIndex(of: after) {
            let rest = Array(base[(i + 1)...])
            return rest.isEmpty ? base : rest
        }
        return base
    }

    public struct Encoded: Equatable, Sendable {
        public var data: Data
        /// True when the format can't carry everything in the effect (gradient/mood → one still colour).
        public var degraded: Bool
    }

    /// Bytes for `effect` in `format`, nil when the format can't be built (no usable mirror template,
    /// or an off effect). Throws for an effect with no colours.
    public static func encode(_ format: LanternColorFormat, effect: LightingEffect, mirrorTemplate: Data?) throws -> Encoded? {
        if case .off = effect { return nil }
        let colors = effect.colors
        guard let first = colors.first else { throw LightingError.noColors }
        let multi = colors.count > 1
        switch format {
        case .cbor:
            switch effect {
            case .solid(let c, let inhale): return Encoded(data: try ProxyLightingEncoder.staticColors(c, inhaleReactive: inhale), degraded: false)
            case .mood(let m):
                return Encoded(data: try ProxyLightingEncoder.mood(m.mood, colors: m.colors, tempo: m.tempo,
                                                                   inhaleReactive: m.inhaleReactive, density: m.density), degraded: false)
            case .legacy(let c, _): return Encoded(data: try ProxyLightingEncoder.staticColors([c]), degraded: false)
            case .off: return nil
            }
        case .legacy8:
            var mode = LegacyLanternMode.staticColor
            var degraded = multi
            switch effect {
            case .legacy(_, let m): mode = m
            case .solid(_, let inhale): degraded = degraded || inhale
            case .mood: degraded = true
            case .off: return nil
            }
            return Encoded(data: LegacyLightingEncoder.encode(first, mode: mode), degraded: degraded)
        case .mirror:
            guard let t = mirrorTemplate, !t.isEmpty else { return nil }
            if let legacy = LegacyLightingEncoder.decode(t) {
                return Encoded(data: LegacyLightingEncoder.encode(first, mode: legacy.mode), degraded: multi)
            }
            guard let doc = try? CBORValue.decode(t), let rebuilt = rebuild(doc, colors: colors) else { return nil }
            return Encoded(data: rebuilt.encoded(), degraded: multi)
        }
    }

    /// Replaces the colour bytes (`{0:{1:{6: …}}}`) of the device's own document with `colors`, keeping
    /// the same colour count the device used and every other key untouched.
    static func rebuild(_ doc: CBORValue, colors: [LightColor]) -> CBORValue? {
        guard let existing = doc[0]?[1]?[6]?.bytesValue, !colors.isEmpty else { return nil }
        let n = max(1, min(existing.count / 3, 6))
        let bytes = (0..<n).flatMap { colors[$0 % colors.count].components }
        func mapReplacing(_ v: CBORValue, key: Int64, _ f: (CBORValue) -> CBORValue?) -> CBORValue? {
            guard case .map(var entries) = v, let i = entries.firstIndex(where: { $0.key == .int(key) }),
                  let nv = f(entries[i].value) else { return nil }
            entries[i].value = nv
            return .map(entries)
        }
        return mapReplacing(doc, key: 0) { l0 in
            mapReplacing(l0, key: 1) { l1 in
                mapReplacing(l1, key: 6) { _ in .bytes(bytes) }
            }
        }
    }

    /// Colours a colour value holds: CBOR doc (≤ 6) or legacy 8 bytes (1). [] when unrecognised.
    public static func decodeColors(_ data: Data) -> [LightColor] {
        if let l = LegacyLightingEncoder.decode(data) { return [l.color] }
        return ProxyLightingDecoder.colors(from: data)
    }

    /// True when `read` shows the first wanted colour (the device may normalise the rest of the bytes).
    public static func showsColor(_ read: Data, wanted: [LightColor]) -> Bool {
        guard let w = wanted.first, let r = decodeColors(read).first else { return false }
        return r == w
    }
}

// MARK: - Timer encoding

public enum LanternTimerKind: String, Codable, Sendable {
    case float32, uint32x200

    public var encoding: LanternTimerEncoding { self == .float32 ? .float32Seconds : .uint32Scaled(200) }
    public var other: LanternTimerKind { self == .float32 ? .uint32x200 : .float32 }
}

public enum LanternTimerDetection: Equatable, Sendable {
    case float32, uint32x200, ambiguous

    public var kind: LanternTimerKind? {
        switch self { case .float32: .float32; case .uint32x200: .uint32x200; case .ambiguous: nil }
    }
}

extension LanternTimerEncoding {
    /// Reads the current `ltrn/time` value and decides how the device stores it. A float32 in 0…86400
    /// s and a uint32 of ≤ 86400 s × 200 can't both be plausible for the same four bytes, so a clear
    /// answer is trusted; zero, short reads and nonsense are `.ambiguous` (the caller must not guess).
    public static func detect(_ raw: Data?) -> LanternTimerDetection {
        guard let raw, raw.count == 4, let u = LE.u32([UInt8](raw)), u != 0 else { return .ambiguous }
        let f = Float(bitPattern: u)
        let floatOK = f.isFinite && f >= 1e-3 && f <= Float(LanternControl.maxTimeoutSeconds)
        let scaledOK = u <= UInt32(LanternControl.maxTimeoutSeconds) * 200
        if floatOK && !scaledOK { return .float32 }
        if scaledOK && !floatOK { return .uint32x200 }
        return .ambiguous
    }
}

// MARK: - Memory

/// What each device accepted, remembered per device (the app stores this in UserDefaults as JSON).
public struct LanternFormatMemory: Codable, Equatable, Sendable {
    public var colorFormat: [String: LanternColorFormat] = [:]
    public var timerKind: [String: LanternTimerKind] = [:]
    public init() {}
}

// MARK: - Proxy detection

/// Everything Terpy knows that says "Proxy" or "not a Proxy". Chamber code alone is not enough: a
/// Proxy whose chamber read failed, or reports an unexpected code, still shows CBOR colours.
public struct LightingSignals: Equatable, Sendable {
    public var chamber: UInt8?
    /// First byte of `/u/app/hc/0/colr` (0xA0…0xBF = a CBOR map).
    public var profileColorFirstByte: UInt8?
    /// First byte of `/p/app/ltrn/colr`.
    public var lanternColorFirstByte: UInt8?
    public var deviceName: String?

    public init(chamber: UInt8? = nil, profileColorFirstByte: UInt8? = nil, lanternColorFirstByte: UInt8? = nil, deviceName: String? = nil) {
        self.chamber = chamber; self.profileColorFirstByte = profileColorFirstByte
        self.lanternColorFirstByte = lanternColorFirstByte; self.deviceName = deviceName
    }
}

public struct LightingDetection: Equatable, Sendable {
    public var capability: LightingCapability
    public var reasons: [String]
}

extension LightingCapability {
    static func isCBORMap(_ b: UInt8?) -> Bool { b.map { (0xA0...0xBF).contains($0) } ?? false }

    /// Proxy when any strong signal says so: chamber 4/5, a CBOR colour on the device, or "Proxy" in its
    /// name. A chamber code of 1–3 is overruled by CBOR evidence (and the conflict is reported).
    public static func detect(_ s: LightingSignals) -> LightingDetection {
        var yes: [String] = [], no: [String] = []
        if let c = s.chamber { if c == 4 || c == 5 { yes.append("chamber \(c)") } else { no.append("chamber \(c)") } }
        if isCBORMap(s.profileColorFirstByte) { yes.append("profile colour is CBOR") }
        else if s.profileColorFirstByte != nil { no.append("profile colour is not CBOR") }
        if isCBORMap(s.lanternColorFirstByte) { yes.append("lantern colour is CBOR") }
        if let n = s.deviceName, n.range(of: "proxy", options: .caseInsensitive) != nil { yes.append("name says Proxy") }
        if !yes.isEmpty {
            return LightingDetection(capability: .proxyCBOR,
                                     reasons: ["Proxy: " + yes.joined(separator: ", ")] + (no.isEmpty ? [] : ["overruled: " + no.joined(separator: ", ")]))
        }
        return LightingDetection(capability: .legacy8Byte, reasons: no.isEmpty ? ["no Proxy signal"] : ["not a Proxy: " + no.joined(separator: ", ")])
    }
}
