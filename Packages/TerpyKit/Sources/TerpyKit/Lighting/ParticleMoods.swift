// ParticleMoods.swift — lava and confetti particle-physics documents for the Proxy.
// Ported from the owner's MinceWare `Jn`/`Gn`/`Un`/`Wn`/`Hn`/`qn` (report 03 §A.5), with the same
// constants, operation order and JavaScript rounding so the bytes match.
// Fixed-point scales: positions ×16384, force-curve pairs [x×16384, y×512], ratios ×256,
// times ×32768, velocities ×4096. The meaning of the three states (A/B/C) is [UNCONFIRMED]
// (perhaps idle / heat / draw).
import Foundation

public enum ParticleMoodBuilder {
    /// Spawn y position used by both moods (`Kn`), = -4095/16384.
    public static let spawnY = -0.24993896484375

    struct Spawn {
        var posXMin: Double? = nil, posXMax: Double? = nil
        var posYMin: Double, posYMax: Double
        var minRad: Double, maxRad: Double
        var period: Double, attack: Double
        var velXMin: Double? = nil, velXMax: Double? = nil, velYMin: Double? = nil, velYMax: Double? = nil
    }

    struct Terminal {
        var aX: Double, aY: Double, bX: Double, bY: Double
        var elast: Double, exProb: Double, exPkRdSc: Double, exAtkTm: Double, exDecTm: Double
    }

    struct TerminalSpec { var elast: Double, exProb: Double, exPkRdSc: Double, exAtkTm: Double, exDecTm: Double }

    struct State {
        var constX: [(Double, Double)], constY: [(Double, Double)]
        var brownX: [(Double, Double)], brownY: [(Double, Double)]
        var visc: Double
        var spawn: Spawn
        var terminal: [Terminal]
        var bgBright: Double, partSoft: Double, partToon: Double, prNvRdSc: Double, repuls: Double
        var minQty: Int64, maxQty: Int64
        var prnDecTm: Double, colorByY: Double
    }

    private static func K(_ x: Double) -> CBORValue { .int(LightingMath.jsRound(x)) }

    /// `Hn`: force curve as [[x·16384, y·512], …].
    static func curve(_ pts: [(Double, Double)]) -> CBORValue {
        .array(pts.map { .array([K($0.0 * 16384), K($0.1 * 512)]) })
    }

    /// `Un`: spawn map. Optional keys appear only when set, in MinceWare's order.
    static func spawnMap(_ s: Spawn) -> CBORValue {
        var e: [(Int64, CBORValue)] = []
        if let v = s.posXMin { e.append((0, K(v * 16384))) }
        if let v = s.posXMax { e.append((1, K(v * 16384))) }
        e.append((2, K(s.posYMin * 16384)))
        e.append((3, K(s.posYMax * 16384)))
        e.append((4, K(s.minRad * 16384)))
        e.append((5, K(s.maxRad * 16384)))
        e.append((6, K(s.period * 32768)))
        e.append((7, K(s.attack * 32768)))
        if let v = s.velXMin { e.append((8, K(v * 4096))) }
        if let v = s.velXMax { e.append((9, K(v * 4096))) }
        if let v = s.velYMin { e.append((10, K(v * 4096))) }
        if let v = s.velYMax { e.append((11, K(v * 4096))) }
        return .intMap(e)
    }

    /// `Wn`: terminal (boundary) map.
    static func terminalMap(_ t: Terminal) -> CBORValue {
        .intMap([(0, K(t.aX * 16384)), (1, K(t.aY * 16384)), (2, K(t.bX * 16384)), (3, K(t.bY * 16384)),
                 (4, K(t.elast * 256)), (5, K(t.exProb * 256)), (6, K(t.exPkRdSc * 256)),
                 (7, K(t.exAtkTm * 32768)), (8, K(t.exDecTm * 32768))])
    }

    /// `qn`: top and bottom boundaries.
    static func terminals(_ top: TerminalSpec, _ bottom: TerminalSpec) -> [Terminal] {
        [Terminal(aX: -1, aY: 0.25, bX: 1, bY: 0.25, elast: top.elast, exProb: top.exProb,
                  exPkRdSc: top.exPkRdSc, exAtkTm: top.exAtkTm, exDecTm: top.exDecTm),
         Terminal(aX: -1, aY: -0.25, bX: 1, bY: -0.25, elast: bottom.elast, exProb: bottom.exProb,
                  exPkRdSc: bottom.exPkRdSc, exAtkTm: bottom.exAtkTm, exDecTm: bottom.exDecTm)]
    }

    /// `Gn`: the 16-key physics map.
    static func stateMap(_ s: State) -> CBORValue {
        .intMap([
            (0, curve(s.constX)), (1, curve(s.constY)), (2, curve(s.brownX)), (3, curve(s.brownY)),
            (4, K(s.visc * 256)), (5, spawnMap(s.spawn)), (6, .array(s.terminal.map(terminalMap))),
            (7, K(s.bgBright * 256)), (8, K(s.partSoft * 256)), (9, K(s.partToon * 256)),
            (10, K(s.prNvRdSc * 256)), (11, K(s.repuls * 256)), (12, .int(s.minQty)), (13, .int(s.maxQty)),
            (14, K(s.prnDecTm * 32768)), (15, K(s.colorByY * 256)),
        ])
    }

    /// `Jn`: `{0: {0: 2, 1: L}}`, L = `{0: A, 1: B, 2: C, 3: colors, 4: inhale ? 256 : 0, 5: -4096, 6: 4096, 7: 1}`.
    /// `tempo` must already be clamped to 0…1. Density defaults: lava 2 (0…10), confetti 6 (2…12).
    static func document(_ mood: LightingMood, colors: [LightColor], tempo n: Double,
                         inhaleReactive: Bool, density: Double?) throws -> CBORValue {
        let (a, o, s): (State, State, State)
        switch mood {
        case .lava:
            let e = try LightingMath.checked(density ?? 2, 0, 10, name: "density") / 10
            let t = LightingMath.jsRound(1 + e * 4), r = t + 2
            let c = 0.2 - e * 0.06, l = 0.4 - e * 0.15, u = 0.32 - e * 0.17
            let d = pow(n + 0.35, -1.5) - 0.28
            let f = pow(n + 0.25, -1.5) - 0.54
            struct P { var cy: [(Double, Double)]; var bx, by, visc, period, attack, elast: Double
                       var exProb: (Double, Double); var pk, soft, nv, rep: Double }
            func p(_ e: P) -> State {
                State(constX: [(-1, 0), (1, 0)], constY: e.cy, brownX: [(-1, e.bx), (1, e.bx)],
                      brownY: [(-0.25, e.by), (0.25, e.by)], visc: e.visc,
                      spawn: Spawn(posYMin: spawnY, posYMax: spawnY, minRad: c, maxRad: l, period: e.period, attack: e.attack),
                      terminal: terminals(
                        TerminalSpec(elast: e.elast, exProb: e.exProb.0, exPkRdSc: e.pk, exAtkTm: 0.2 * d, exDecTm: d),
                        TerminalSpec(elast: e.elast, exProb: e.exProb.1, exPkRdSc: e.pk, exAtkTm: 0.2 * d, exDecTm: d)),
                      bgBright: 2.0 / 3.0, partSoft: e.soft, partToon: 0, prNvRdSc: e.nv, repuls: e.rep,
                      minQty: t, maxQty: r, prnDecTm: d, colorByY: 0.75)
            }
            let cyAB: [(Double, Double)] = [(-0.25, 2), (0, -0.2), (0.25, -1.5)]
            a = p(P(cy: cyAB, bx: 2, by: 4.8, visc: 0.19 * f, period: d, attack: 0.57 * d, elast: 0.8,
                    exProb: (0, 0), pk: 1.4, soft: 0.8, nv: 1, rep: u))
            o = p(P(cy: cyAB, bx: 1.7, by: 2.5, visc: 0.59 * f, period: d, attack: 0.98 * d, elast: 0.66,
                    exProb: (0, 0), pk: 1.4, soft: 0.96, nv: 0.75, rep: u))
            s = p(P(cy: [(-0.25, 4.6), (0, -0.2), (0.25, -2.4)], bx: 7.5, by: 7.2, visc: 0.11 * f,
                    period: 0.54 * d, attack: 0.57 * d, elast: 1, exProb: (0.33, 0.38), pk: 1.9, soft: 0.8,
                    nv: 1, rep: u / 3))
        case .confetti:
            let e = (try LightingMath.checked(density ?? 6, 2, 12, name: "density") - 2) / 10
            let t = LightingMath.jsRound(2 + e * 8), r = t + 1
            let c = 0.19 - e * 0.06, l = 0.25 - e * 0.06
            let u = 1 / (1 * (n * n) + 0.5 * n + 0.5)
            let d = 1 / (2.5 * (n * n) + 0.25 * n + 0.25)
            struct P { var cy, by, visc: Double; var vx: (Double, Double); var vy, dec, soft: Double }
            func f(_ e: P) -> State {
                State(constX: [(-1, 0), (1, 0)], constY: [(-0.25, e.cy), (0.25, e.cy)], brownX: [(-1, 20), (1, 20)],
                      brownY: [(-0.25, e.by), (0.25, e.by)], visc: e.visc,
                      spawn: Spawn(posYMin: spawnY, posYMax: spawnY, minRad: c, maxRad: l, period: 0.32 * u,
                                   attack: 0.1 * u, velXMin: e.vx.0 / d, velXMax: e.vx.1 / d,
                                   velYMin: e.vy / d, velYMax: e.vy / d),
                      terminal: terminals(
                        TerminalSpec(elast: 0, exProb: 1, exPkRdSc: 1, exAtkTm: 0, exDecTm: e.dec),
                        TerminalSpec(elast: 1, exProb: 0, exPkRdSc: 1, exAtkTm: 0, exDecTm: 0)),
                      bgBright: 1.0 / 2.0, partSoft: e.soft, partToon: 0, prNvRdSc: 1, repuls: 0,
                      minQty: t, maxQty: r, prnDecTm: e.dec, colorByY: 0)
            }
            a = f(P(cy: 2.5, by: 20, visc: 3 * d, vx: (-1.5, 1.5), vy: 1.5, dec: 0.2 * u, soft: 0.4))
            o = f(P(cy: 1.5, by: 8, visc: 4 * d, vx: (-0.1, 1), vy: 1, dec: 0.4 * u, soft: 0.6))
            s = f(P(cy: 3, by: 20, visc: 0.5 * d, vx: (-3, 3), vy: 2.2, dec: 0.2 * u, soft: 0.1))
        default:
            preconditionFailure("not a particle mood")
        }
        let l: CBORValue = .intMap([
            (0, stateMap(a)), (1, stateMap(o)), (2, stateMap(s)),
            (3, .bytes(colors.flatMap(\.components))),
            (4, .int(inhaleReactive ? 256 : 0)), (5, .int(-4096)), (6, .int(4096)), (7, .int(1)),
        ])
        return .intMap([(0, .intMap([(0, .int(2)), (1, l)]))])
    }
}
