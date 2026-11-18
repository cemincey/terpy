import AVFoundation
import TerpyKit
import UIKit

/// The one sound service (N3 §4.3). Every cue is synthesized once from the TerpyKit recipe into
/// a short PCM buffer (no audio files in the bundle). The session category is `.ambient`: it
/// obeys the silent switch, mixes with the owner's music and never interrupts it. Nothing plays
/// while the app is not active, and nothing loops.
///
/// Not wired into screens yet: call `SoundService.shared.play(.readyChime)`.
@MainActor
final class SoundService {
    static let shared = SoundService()

    /// Mirrored from the Settings switch (Settings → App → Sound effects). Default on.
    static var enabled: Bool = true

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private var buffers: [SoundCue: AVAudioPCMBuffer] = [:]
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
            let samples = SoundRenderer.render(cue, sampleRate: format.sampleRate)
            guard !samples.isEmpty,
                  let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                  let channel = buf.floatChannelData?[0] else { continue }
            for (i, s) in samples.enumerated() { channel[i] = s }
            buf.frameLength = AVAudioFrameCount(samples.count)
            buffers[cue] = buf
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
        guard let buffer = buffers[cue], startEngineIfNeeded() else { return }
        player.scheduleBuffer(buffer, at: nil, options: [], completionHandler: nil)
        if !player.isPlaying { player.play() }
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
