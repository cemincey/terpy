import Foundation

/// Renders a `SoundRecipe` to mono Float PCM in -1…1. Pure and deterministic: the same recipe
/// and sample rate always give the same samples (noise comes from a seeded `FaceoffRandom`).
public enum SoundRenderer {
    public static let defaultSampleRate: Double = 44_100

    public static func render(_ cue: SoundCue, sampleRate: Double = defaultSampleRate) -> [Float] {
        render(cue.recipe, sampleRate: sampleRate)
    }

    public static func render(_ recipe: SoundRecipe, sampleRate: Double = defaultSampleRate) -> [Float] {
        guard sampleRate.isFinite, sampleRate >= 8_000 else { return [] }
        let count = Int((recipe.durationS * sampleRate).rounded(.up))
        guard count > 0 else { return [] }
        var mix = [Double](repeating: 0, count: count)

        for v in recipe.voices { addVoice(v, into: &mix, sampleRate: sampleRate) }
        for n in recipe.noise { addNoise(n, into: &mix, sampleRate: sampleRate) }

        var peak = 0.0
        for i in 0..<count {
            if !mix[i].isFinite { mix[i] = 0 }
            peak = Swift.max(peak, abs(mix[i]))
        }
        guard peak > 1e-9 else { return [Float](repeating: 0, count: count) }
        let scale = recipe.gain / peak
        return mix.map { Float($0 * scale) }
    }

    private static func addVoice(_ v: SoundVoice, into mix: inout [Double], sampleRate: Double) {
        let first = Swift.max(0, Int((v.startS * sampleRate).rounded()))
        let n = Int((v.durationS * sampleRate).rounded())
        guard n > 0, first < mix.count else { return }
        let ampSum = Swift.max(v.partials.map { abs($0.amp) }.reduce(0, +), 1e-9)
        let f0 = v.freqHz
        let f1 = v.freqEndHz ?? v.freqHz
        var phase = 0.0
        for k in 0..<n {
            let idx = first + k
            if idx >= mix.count { break }
            let t = Double(k) / sampleRate
            let frac = Double(k) / Double(n)
            let f = f0 + (f1 - f0) * frac
            phase += 2 * Double.pi * f / sampleRate
            let mod = v.fmIndex > 0 ? v.fmIndex * sin(v.fmRatio * phase) : 0
            var s = 0.0
            for p in v.partials { s += p.amp * sin(p.ratio * phase + mod) }
            mix[idx] += s / ampSum * v.amp * v.envelope.level(at: t, duration: v.durationS)
        }
    }

    private static func addNoise(_ nz: SoundNoise, into mix: inout [Double], sampleRate: Double) {
        let first = Swift.max(0, Int((nz.startS * sampleRate).rounded()))
        let n = Int((nz.durationS * sampleRate).rounded())
        guard n > 0, first < mix.count else { return }
        var rng = FaceoffRandom(seed: nz.seed)
        // One-pole high-pass then low-pass.
        let hp = exp(-2 * Double.pi * Swift.max(nz.lowHz, 1) / sampleRate)
        let lp = exp(-2 * Double.pi * Swift.min(Swift.max(nz.highHz, 1), sampleRate / 2.2) / sampleRate)
        var lowState = 0.0
        var lpState = 0.0
        for k in 0..<n {
            let idx = first + k
            if idx >= mix.count { break }
            let white = rng.uniform(-1, 1)
            lowState = (1 - hp) * white + hp * lowState
            let high = white - lowState
            lpState = (1 - lp) * high + lp * lpState
            mix[idx] += lpState * nz.amp * nz.envelope.level(at: Double(k) / sampleRate, duration: nz.durationS)
        }
    }
}
