import AVFoundation
import TerpyKit
import UIKit

/// The one sound service (N3 §4.3). Every cue is synthesized once from the TerpyKit recipe into
/// a short PCM buffer (no audio files in the bundle). The session category is `.ambient`: it
/// obeys the silent switch, mixes with the owner's music and never interrupts it. Nothing plays
/// while the app is not active, and nothing loops.
///
/// Called by heat feedback, moments and the House; every caller uses this same sound switch.
@MainActor
final class SoundService {
    static let shared = SoundService()

    /// Mirrored from the Settings switch (Settings → App → Sound effects). Default on.
    static var enabled: Bool = true

    /// Resolved from the active surface capability by the shell/onboarding, never a theme id.
    /// Keep cue identity and the one sound switch; only the synthesis character changes.
    static var dryMechanical = false {
        didSet { if oldValue != dryMechanical { shared.stopAll() } }
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private var buffers: [SoundCue: AVAudioPCMBuffer] = [:]
    private var mechanicalBuffers: [SoundCue: AVAudioPCMBuffer] = [:]
    private var configured = false
    private var isForeground = true
    private var observers: [NSObjectProtocol] = []

    private init() {
        format = AVAudioFormat(standardFormatWithSampleRate: SoundRenderer.defaultSampleRate, channels: 1)
            ?? AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil,
                                        queue: .main) { [weak self] _ in
            Task { @MainActor in self?.enterBackground() }
        })
        observers.append(nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                        queue: .main) { [weak self] _ in
            Task { @MainActor in self?.isForeground = true }
        })
        observers.append(nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                        queue: .main) { [weak self] _ in
            Task { @MainActor in self?.engine.pause(); self?.configured = false }
        })
    }

    /// Render every cue and set up the engine. Safe to call more than once; call at launch.
    func prepare() {
        guard buffers.isEmpty else { return }
        for cue in SoundCue.allCases {
            buffers[cue] = buffer(SoundRenderer.render(cue, sampleRate: format.sampleRate))
            mechanicalBuffers[cue] = buffer(SoundRenderer.render(Self.mechanicalRecipe(cue), sampleRate: format.sampleRate))
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
    }

    /// Play a cue once. Does nothing when sound is off, the app is in the background or the
    /// engine can't start (a missing sound must never break a screen).
    func play(_ cue: SoundCue) {
        guard Self.enabled, isForeground,
              UIApplication.shared.applicationState == .active else { return }
        prepare()
        guard let buffer = (Self.dryMechanical ? mechanicalBuffers : buffers)[cue], startEngineIfNeeded() else { return }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        for (i, sample) in samples.enumerated() { channel[i] = sample }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }

    /// Existing public recipe/renderer API is sufficient: no TerpyKit changes or audio assets.
    /// Short damped strikes + seeded contact noise, with no pitch glides or resonant bell tail.
    /// Compress the original cue's rhythm so Ready, score, loss and rank-up retain their identity.
    static func mechanicalRecipe(_ cue: SoundCue) -> SoundRecipe {
        let source = cue.recipe
        let envelope = ADSR(attack: 0.002, decay: 0.018, sustain: 0, release: 0.018)
        let voices = source.voices.map { voice in
            SoundVoice(startS: voice.startS * 0.22, durationS: 0.045,
                       freqHz: min(max(voice.freqHz * 0.35, 180), 1_200),
                       partials: [SoundPartial(ratio: 1, amp: 1), SoundPartial(ratio: 3.1, amp: 0.2)],
                       envelope: envelope, amp: voice.amp)
        }
        let contacts = source.voices.enumerated().map { index, voice in
            SoundNoise(startS: voice.startS * 0.22, durationS: 0.025,
                       lowHz: 600, highHz: 3_200, envelope: envelope, amp: 0.22,
                       seed: UInt64(index + 17))
        }
        let noise = source.noise.map { noise in
            SoundNoise(startS: noise.startS * 0.22, durationS: 0.04,
                       lowHz: 700, highHz: 3_200, envelope: envelope, amp: noise.amp,
                       seed: noise.seed)
        }
        return SoundRecipe(gain: min(source.gain, 0.16), voices: voices, noise: contacts + noise)
    }

    /// Cut anything still sounding (for example when the owner switches sounds off).
    func stopAll() {
        player.stop()
    }

    private func startEngineIfNeeded() -> Bool {
        if !configured {
            do {
                try AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
                try AVAudioSession.sharedInstance().setActive(true)
                configured = true
            } catch {
                return false
            }
        }
        if !engine.isRunning {
            do { try engine.start() } catch { return false }
        }
        return true
    }

    private func enterBackground() {
        isForeground = false
        player.stop()
        engine.pause()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        configured = false
    }
}
