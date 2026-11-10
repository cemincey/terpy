// ProxyLighting.swift — Proxy CBOR color documents and the five gradient moods.
// Ported from the owner's MinceWare encoders (`Pn`, `Fn`, `Ln`, `Vn`; report 03 §A.5), implemented
// in Swift from that documented behavior. Offset tables and fixed-point scales are verbatim.
// Every value is an integer: Puffco scales everything to ints. Written with the truncate flag.
import Foundation

/// The seven device-side animated moods (Proxy only).
public enum LightingMood: String, CaseIterable, Codable, Sendable {
    case disco, fade, spin, slide, split, lava, confetti

    /// Minimum number of colors the mood needs (MinceWare `In`).
    public var minimumColors: Int { self == .spin ? 1 : 2 }
    /// lava and confetti use the particle-physics document; the rest use the gradient document.
    public var isParticle: Bool { self == .lava || self == .confetti }
    /// Density range and default (only particle moods use density).
    public var densityRange: ClosedRange<Double>? {
        switch self { case .lava: 0...10; case .confetti: 2...12; default: nil }
    }
    public var defaultDensity: Double? {
        switch self { case .lava: 2; case .confetti: 6; default: nil }
    }
    public var displayName: String { rawValue.capitalized }
}

/// Fields of the gradient/static color document (`Pn`). `speed*` are pre-scale values; the
/// encoder multiplies by 16 (and `diFrac` by 256) and rounds like JavaScript.
public struct ProxyColorParams: Equatable, Sendable {
    public var speed: Double
    public var speedDi0: Double?
    public var speedDi1: Double?
    public var anim: Int64
    public var plNum: Int64
    public var plDenom: Int64
    /// 12 per-LED entries; an entry may itself be an array (split's keyframes).
    public var offset: [CBORValue]
    public var colors: [LightColor]
    public var colorLen: Int64
    /// Inhale-reactive fraction (0…1); nil omits key 10.
    public var diFrac: Double?

    public init(speed: Double, speedDi0: Double? = nil, speedDi1: Double? = nil, anim: Int64, plNum: Int64,
                plDenom: Int64, offset: [CBORValue], colors: [LightColor], colorLen: Int64, diFrac: Double? = nil) {
        self.speed = speed; self.speedDi0 = speedDi0; self.speedDi1 = speedDi1; self.anim = anim
        self.plNum = plNum; self.plDenom = plDenom; self.offset = offset; self.colors = colors
        self.colorLen = colorLen; self.diFrac = diFrac
    }
}

public enum ProxyLightingEncoder {
    // MARK: Verbatim tables (report 03 §A.5)

    /// Static-color offsets `Nn[n-1]` for n = 1…6 colors.
    public static let staticOffsets: [[Int64]] = [
        [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        [0, 0, 0, 0, 65536, 4096, 4096, 4096, 4096, 4096, 65536, 0],
        [0, 0, 65536, 4096, 4096, 4096, 65536, 8192, 8192, 8192, 65536, 0],
        [0, 0, 0, 4096, 4096, 4096, 8192, 8192, 8192, 12288, 12288, 12288],
        [0, 0, 4096, 4096, 8192, 8192, 12288, 12288, 12288, 16384, 16384, 0],
        [0, 0, 4096, 4096, 8192, 8192, 12288, 12288, 16384, 16384, 20480, 20480],
    ]
    /// disco offsets `Rn` (multiplied by the color count).
    public static let discoOffsets: [Int64] = [18773, 17067, 15360, 13653, 11947, 10240, 8533, 6827, 5120, 3413, 1707, 0]
    /// slide offsets `zn`.
    public static let slideOffsets: [Int64] = [5973, 10240, 14507, 18087, 20480, 18087, 14507, 10240, 5973, 2393, 0, 2393]

    /// split offsets `Bn[n]`, n = 2…6. Nested arrays are per-LED keyframes (INFERRED).
    public static func splitOffsets(colorCount n: Int) -> [CBORValue] {
        func i(_ v: Int64) -> CBORValue { .int(v) }
        func kf(_ third: Int64) -> CBORValue { .array([i(23040), i(160), i(third), i(160)]) }
        let (k, a, b, c): (Int64, Int64, Int64, Int64)
        switch n {
        case 2: (k, a, b, c) = (7680, 0, 33280, 25600)
        case 3: (k, a, b, c) = (7680, 0, 53760, 46080)
        case 4: (k, a, b, c) = (69120, 61440, 53760, 46080)
        case 5: (k, a, b, c) = (7680, 0, 74240, 66560)
        default: (k, a, b, c) = (89600, 81920, 74240, 66560)   // 6
        }
        return [i(7680), i(0), i(7680), i(15360), kf(k), i(a), i(b), i(c), i(b), i(a), kf(k), i(15360)]
    }

    // MARK: Documents

    /// `Pn`: `{0: {0: 0, 1: P}}` with P keys in MinceWare's insertion order 0,1,[8],[9],2,3,4,5,6,7,[10].
    public static func colorDocumentValue(_ p: ProxyColorParams) -> CBORValue {
        var entries: [(Int64, CBORValue)] = [(0, .int(255)), (1, .int(LightingMath.jsRound(p.speed * 16)))]
        if let d0 = p.speedDi0 { entries.append((8, .int(LightingMath.jsRound(d0 * 16)))) }
        if let d1 = p.speedDi1 { entries.append((9, .int(LightingMath.jsRound(d1 * 16)))) }
        entries.append((2, .int(p.anim)))
        entries.append((3, .int(p.plNum)))
        entries.append((4, .int(p.plDenom)))
        entries.append((5, .array(p.offset)))
        entries.append((6, .bytes(p.colors.flatMap(\.components))))
        entries.append((7, .int(p.colorLen)))
        if let di = p.diFrac { entries.append((10, .int(LightingMath.jsRound(di * 256)))) }
        return .intMap([(0, .intMap([(0, .int(0)), (1, .intMap(entries))]))])
    }

    public static func colorDocument(_ p: ProxyColorParams) -> Data { colorDocumentValue(p).encoded() }

    /// `Fn`: static or multi-color still (1…6 colors; extras dropped).
    /// `inhaleReactive` adds key 10 = 256. MinceWare's `Fn` never sets it; that is a Terpy extension [UNCONFIRMED].
    public static func staticColors(_ colors: [LightColor], inhaleReactive: Bool = false) throws -> Data {
        let c = Array(colors.prefix(6))
        guard !c.isEmpty else { throw LightingError.noColors }
        return colorDocument(ProxyColorParams(
            speed: 64, anim: 1, plNum: 0, plDenom: 1,
            offset: staticOffsets[c.count - 1].map(CBORValue.int),
            colors: c, colorLen: 32, diFrac: inhaleReactive ? 1 : nil))
    }

    /// `Ln`: `length` colors smoothstep-interpolated around the ring of `colors` (wrapping), with an
    /// optional hold fraction at the start of each segment.
    public static func gradient(_ colors: [LightColor], length: Int, hold: Double = 0) -> [LightColor] {
        let r = colors.count
        guard r > 0, length > 0 else { return [] }
        return (0..<length).map { a in
            let o = Double(a) / Double(length) * Double(r)
            let s = Int(o.rounded(.down))
            let c = o - Double(s)
            var l = c <= hold ? 0 : (c - hold) / (1 - hold)
            l = l * l * (3 - 2 * l)
            let u = colors[s % r], d = colors[(s + 1) % r]
            func mix(_ x: UInt8, _ y: UInt8) -> Double { Double(x) + (Double(y) - Double(x)) * l }
            return LightColor(clamping: mix(u.r, d.r), mix(u.g, d.g), mix(u.b, d.b))
        }
    }

    /// `Vn`: an animated mood document. `tempo` 0…1, `density` only for lava/confetti.
    /// Uses at most 6 colors. Throws on too few colors or a NaN tempo/density.
    public static func mood(_ mood: LightingMood, colors: [LightColor], tempo: Double,
                            inhaleReactive: Bool = false, density: Double? = nil) throws -> Data {
        try moodValue(mood, colors: colors, tempo: tempo, inhaleReactive: inhaleReactive, density: density).encoded()
    }

    public static func moodValue(_ mood: LightingMood, colors: [LightColor], tempo: Double,
                                 inhaleReactive: Bool = false, density: Double? = nil) throws -> CBORValue {
        let a = Array(colors.prefix(6))
        guard a.count >= mood.minimumColors else {
            throw LightingError.notEnoughColors(mood: mood, needed: mood.minimumColors, got: a.count)
        }
        let t = try LightingMath.checked(tempo, 0, 1, name: "tempo")
        if mood.isParticle {
            return try ParticleMoodBuilder.document(mood, colors: a, tempo: t, inhaleReactive: inhaleReactive, density: density)
        }
        let o = t * t * 480
        let s = a.count * 5
        let di: Double = inhaleReactive ? 1 : 0
        let zeros = [CBORValue](repeating: .int(0), count: 12)
        func params(speed: Double, anim: Int64, plNum: Int64, plDenom: Int64, offset: [CBORValue], hold: Double) -> ProxyColorParams {
            let d1 = min(speed * 2, 255)
            return ProxyColorParams(speed: speed, speedDi0: d1 / 8, speedDi1: d1, anim: anim, plNum: plNum,
                                    plDenom: plDenom, offset: offset, colors: gradient(a, length: s, hold: hold),
                                    colorLen: Int64(s), diFrac: di)
        }
        let discoSpeed = o > 0 ? Double(LightingMath.jsRound(o / 3)) : 64
        let discoDenom: Int64 = o > 0 ? 0 : 1
        let p: ProxyColorParams
        switch mood {
        case .disco:
            p = params(speed: discoSpeed, anim: 1, plNum: 0, plDenom: discoDenom,
                       offset: discoOffsets.map { .int(LightingMath.jsRound(Double($0) * Double(a.count))) }, hold: 0)
        case .fade:
            p = params(speed: Double(LightingMath.jsRound(o / 3)), anim: 1, plNum: 0, plDenom: 0, offset: zeros, hold: 0.3)
        case .spin:
            p = params(speed: Double(min(LightingMath.jsRound(o * 256 / 480), 255)), anim: 7, plNum: 1,
                       plDenom: Int64(a.count), offset: zeros, hold: 0.3)
        case .split:
            p = params(speed: discoSpeed, anim: 1, plNum: 0, plDenom: discoDenom,
                       offset: splitOffsets(colorCount: a.count), hold: 0)
        case .slide:
            p = params(speed: discoSpeed, anim: 1, plNum: 0, plDenom: discoDenom,
                       offset: slideOffsets.map(CBORValue.int), hold: 0)
        case .lava, .confetti:
            fatalError("unreachable: particle moods handled above")
        }
        return colorDocumentValue(p)
    }
}

public enum ProxyLightingDecoder {
    /// `Mn`: the colors (≤6) of a gradient/static document, or [] if it isn't one.
    public static func colors(from data: Data) -> [LightColor] {
        guard let doc = try? CBORValue.decode(data), let b = doc[0]?[1]?[6]?.bytesValue else { return [] }
        let n = min(b.count / 3, 6)
        return (0..<n).map { LightColor(r: b[$0 * 3], g: b[$0 * 3 + 1], b: b[$0 * 3 + 2]) }
    }

    /// Document kind at `{0: {0: kind}}`: 0 = gradient/static, 2 = particle. nil if unparseable.
    public static func kind(of data: Data) -> Int64? {
        (try? CBORValue.decode(data))?[0]?[0]?.intValue
    }
}
