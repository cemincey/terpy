import Foundation

/// Every sound the app can make (N3 §4.3). Framework-free: each cue has a synthesis recipe and
/// `SoundRenderer` turns it into Float PCM. Nothing loops, every cue is ≤ 1.5 s and quiet.
public enum SoundCue: String, Codable, Sendable, CaseIterable {
    case readyChime, cycleDone, countdownTick, scoreTick
    case roundWin, roundLoss, matchWin, rankUp, coinGain
    case capsuleOpenCommon, capsuleOpenRare, capsuleOpenEpic, capsuleOpenLegendary
    case reelStop, slotWin, scratch

    public var recipe: SoundRecipe { SoundRecipes.recipe(for: self) }
}

/// Attack / decay / sustain-level / release envelope. Times in seconds, sustain 0…1.
public struct ADSR: Codable, Sendable, Equatable {
    public var attack: Double
    public var decay: Double
    public var sustain: Double
    public var release: Double

    public init(attack: Double, decay: Double, sustain: Double, release: Double) {
        self.attack = attack
        self.decay = decay
        self.sustain = sustain
        self.release = release
    }

    /// Envelope level at `t` seconds into a note of `duration` seconds. Always 0 at both ends.
    public func level(at t: Double, duration: Double) -> Double {
        guard duration > 0, t >= 0, t < duration else { return 0 }
        let r = Swift.min(Swift.max(release, 0.002), duration * 0.6)
        let a = Swift.min(Swift.max(attack, 0.002), duration * 0.4)
        let d = Swift.min(Swift.max(decay, 0), Swift.max(duration - r - a, 0))
        let s = Swift.min(Swift.max(sustain, 0), 1)
        let releaseStart = duration - r
        let value: Double
        if t < a {
            value = t / a
        } else if t < a + d {
            value = d > 0 ? 1 + (s - 1) * ((t - a) / d) : s
        } else {
            value = s
        }
        if t >= releaseStart {
            let atRelease = releaseStart < a ? releaseStart / a : (releaseStart < a + d ? 1 + (s - 1) * ((releaseStart - a) / Swift.max(d, 1e-9)) : s)
            return atRelease * Swift.max(0, 1 - (t - releaseStart) / r)
        }
        return value
    }
}

/// One harmonic of a voice: a multiple of the fundamental and its relative amplitude.
public struct SoundPartial: Codable, Sendable, Equatable {
    public var ratio: Double
    public var amp: Double

    public init(ratio: Double, amp: Double) {
        self.ratio = ratio
        self.amp = amp
    }
}

/// A sine / FM note. `fmIndex` of 0 is a pure sine stack; otherwise each partial is phase
/// modulated by a sine at `fmRatio` × the fundamental. `freqEndHz` glides the pitch linearly.
public struct SoundVoice: Codable, Sendable, Equatable {
    public var startS: Double
    public var durationS: Double
    public var freqHz: Double
    public var freqEndHz: Double?
    public var partials: [SoundPartial]
    public var fmRatio: Double
    public var fmIndex: Double
    public var envelope: ADSR
    public var amp: Double

    public init(startS: Double, durationS: Double, freqHz: Double, freqEndHz: Double? = nil,
                partials: [SoundPartial] = [SoundPartial(ratio: 1, amp: 1)],
                fmRatio: Double = 2, fmIndex: Double = 0, envelope: ADSR, amp: Double = 1) {
        self.startS = startS
        self.durationS = durationS
        self.freqHz = freqHz
        self.freqEndHz = freqEndHz
        self.partials = partials
        self.fmRatio = fmRatio
        self.fmIndex = fmIndex
        self.envelope = envelope
        self.amp = amp
    }

    public var endS: Double { startS + durationS }
}

/// A burst of band-limited noise (high-pass at `lowHz`, low-pass at `highHz`), seeded so the
/// same cue always renders the same samples.
public struct SoundNoise: Codable, Sendable, Equatable {
    public var startS: Double
    public var durationS: Double
    public var lowHz: Double
    public var highHz: Double
    public var envelope: ADSR
    public var amp: Double
    public var seed: UInt64

    public init(startS: Double, durationS: Double, lowHz: Double, highHz: Double,
                envelope: ADSR, amp: Double = 1, seed: UInt64) {
        self.startS = startS
        self.durationS = durationS
        self.lowHz = lowHz
        self.highHz = highHz
        self.envelope = envelope
        self.amp = amp
        self.seed = seed
    }

    public var endS: Double { startS + durationS }
}

/// A whole cue: voices and noise mixed, then scaled so the loudest sample is exactly `gain`.
public struct SoundRecipe: Codable, Sendable, Equatable {
    /// Peak level of the rendered buffer, 0…`SoundRecipe.maxGain`.
    public var gain: Double
    public var voices: [SoundVoice]
    public var noise: [SoundNoise]

    /// "Quiet by default": no cue may be louder than this.
    public static let maxGain: Double = 0.3
    /// No cue is longer than this.
    public static let maxDurationS: Double = 1.5

    public init(gain: Double, voices: [SoundVoice], noise: [SoundNoise] = []) {
        self.gain = Swift.min(Swift.max(gain, 0), SoundRecipe.maxGain)
        self.voices = voices
        self.noise = noise
    }

    /// Length of the cue in seconds (end of the last voice or noise burst, capped).
    public var durationS: Double {
        let end = (voices.map(\.endS) + noise.map(\.endS)).max() ?? 0
        return Swift.min(end, SoundRecipe.maxDurationS)
    }
}

enum SoundRecipes {
    // Note names (equal temperament).
    static let c5 = 523.25, e5 = 659.25, g5 = 783.99, a5 = 880.0, b5 = 987.77
    static let c6 = 1046.5, e6 = 1318.5, g6 = 1568.0, c7 = 2093.0
    static let g4 = 392.0, a4 = 440.0, e4 = 329.63, c4 = 261.63

    static let bellPartials: [SoundPartial] = [
        SoundPartial(ratio: 1, amp: 1), SoundPartial(ratio: 2.76, amp: 0.3), SoundPartial(ratio: 5.4, amp: 0.1),
    ]
    static let softPartials: [SoundPartial] = [SoundPartial(ratio: 1, amp: 1), SoundPartial(ratio: 2, amp: 0.25)]

    static func bell(_ start: Double, _ dur: Double, _ f: Double, amp: Double = 1) -> SoundVoice {
        SoundVoice(startS: start, durationS: dur, freqHz: f, partials: bellPartials, fmRatio: 1.4, fmIndex: 0.6,
                   envelope: ADSR(attack: 0.004, decay: dur * 0.5, sustain: 0.15, release: dur * 0.4), amp: amp)
    }

    static func soft(_ start: Double, _ dur: Double, _ f: Double, glideTo: Double? = nil, amp: Double = 1) -> SoundVoice {
        SoundVoice(startS: start, durationS: dur, freqHz: f, freqEndHz: glideTo, partials: softPartials,
                   envelope: ADSR(attack: 0.01, decay: dur * 0.3, sustain: 0.5, release: dur * 0.4), amp: amp)
    }

    static func tick(_ f: Double, dur: Double = 0.05) -> SoundVoice {
        SoundVoice(startS: 0, durationS: dur, freqHz: f, partials: softPartials,
                   envelope: ADSR(attack: 0.002, decay: dur * 0.5, sustain: 0, release: dur * 0.4))
    }

    static func recipe(for cue: SoundCue) -> SoundRecipe {
        switch cue {
        case .readyChime:
            return SoundRecipe(gain: 0.22, voices: [bell(0, 0.5, e6), bell(0.09, 0.7, a5 * 2, amp: 0.8)])
        case .cycleDone:
            return SoundRecipe(gain: 0.2, voices: [bell(0, 0.45, g5), bell(0.14, 0.45, e5), bell(0.28, 0.7, c5)])
        case .countdownTick:
            return SoundRecipe(gain: 0.16, voices: [tick(1200)])
        case .scoreTick:
            return SoundRecipe(gain: 0.1, voices: [tick(1800, dur: 0.03)])
        case .roundWin:
            return SoundRecipe(gain: 0.22, voices: [bell(0, 0.3, c5), bell(0.1, 0.3, e5), bell(0.2, 0.6, g5)])
        case .roundLoss:
            return SoundRecipe(gain: 0.18, voices: [soft(0, 0.35, a4, glideTo: e4), soft(0.2, 0.6, e4, glideTo: c4 * 0.9)])
        case .matchWin:
            return SoundRecipe(gain: 0.24, voices: [
                bell(0, 0.3, c5), bell(0.12, 0.3, e5), bell(0.24, 0.3, g5), bell(0.38, 0.9, c6),
                bell(0.38, 0.9, e6, amp: 0.6),
            ])
        case .rankUp:
            return SoundRecipe(gain: 0.24, voices: [
                bell(0, 0.25, c5), bell(0.1, 0.25, e5), bell(0.2, 0.25, g5), bell(0.3, 0.25, c6),
                bell(0.45, 0.95, e6), bell(0.45, 0.95, g6, amp: 0.5),
            ])
        case .coinGain:
            return SoundRecipe(gain: 0.18, voices: [bell(0, 0.12, b5 * 2), bell(0.07, 0.35, e6 * 2, amp: 0.8)])
        case .capsuleOpenCommon:
            return SoundRecipe(gain: 0.18, voices: [soft(0, 0.18, c5, glideTo: g5), bell(0.15, 0.4, e6)])
        case .capsuleOpenRare:
            return SoundRecipe(gain: 0.2, voices: [soft(0, 0.2, c5, glideTo: g5), bell(0.16, 0.3, e6), bell(0.26, 0.5, g6)])
        case .capsuleOpenEpic:
            return SoundRecipe(gain: 0.22, voices: [
                soft(0, 0.25, c5, glideTo: c6), bell(0.2, 0.3, e6), bell(0.3, 0.3, g6), bell(0.4, 0.7, c7, amp: 0.7),
            ])
        case .capsuleOpenLegendary:
            return SoundRecipe(gain: 0.24, voices: [
                soft(0, 0.35, c5, glideTo: c6), bell(0.3, 0.3, c6), bell(0.4, 0.3, e6), bell(0.5, 0.3, g6),
                bell(0.6, 0.85, c7), bell(0.6, 0.85, e6, amp: 0.6),
            ])
        case .reelStop:
            return SoundRecipe(gain: 0.2, voices: [
                SoundVoice(startS: 0, durationS: 0.09, freqHz: 220, freqEndHz: 140, partials: softPartials,
                           envelope: ADSR(attack: 0.002, decay: 0.04, sustain: 0.1, release: 0.04)),
            ], noise: [
                SoundNoise(startS: 0, durationS: 0.03, lowHz: 800, highHz: 4000,
                           envelope: ADSR(attack: 0.001, decay: 0.01, sustain: 0.2, release: 0.015), amp: 0.5, seed: 11),
            ])
        case .slotWin:
            return SoundRecipe(gain: 0.24, voices: [
                bell(0, 0.2, c6), bell(0.1, 0.2, e6), bell(0.2, 0.2, g6), bell(0.3, 0.2, c7),
                bell(0.4, 0.2, g6), bell(0.5, 0.2, c7), bell(0.6, 0.7, e6 * 2, amp: 0.8),
            ])
        case .scratch:
            return SoundRecipe(gain: 0.14, voices: [], noise: [
                SoundNoise(startS: 0, durationS: 0.22, lowHz: 1500, highHz: 6500,
                           envelope: ADSR(attack: 0.02, decay: 0.08, sustain: 0.6, release: 0.08), amp: 1, seed: 29),
            ])
        }
    }
}
