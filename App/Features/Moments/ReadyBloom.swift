import SwiftUI
import TerpyKit

/// "Ready" moment on the Home dial (N3 §4.1): the temperature ring flashes to full brightness
/// and settles, and the ring's head pulses once. Drawn as an overlay that matches `TDial`'s
/// ring geometry (TDial itself is unchanged), so it only lights the ring: it never covers the
/// temperature readout in the middle, never takes a touch (the dial keeps its drag/long press),
/// and VoiceOver never sees it (the Ready toast already announces it).
///
/// Reduce Motion: the ring brightness fades up and back down; nothing scales or moves.
struct ReadyBloom: View {
    @Environment(\.theme) private var theme
    /// The latest Ready moment from `HeatStore`; each new one plays the bloom once.
    var moment: HeatStore.ReadyMoment?
    /// Same diameter the dial was given.
    var diameter: CGFloat
    /// The dial's heat fraction (0…1) at Ready, so the head pulse sits on the real head.
    var fraction: Double
    var tint: Color

    @State private var flash: Double = 0
    @State private var headScale: CGFloat = 1
    @State private var headOpacity: Double = 0

    /// Must match TDial: the thick ring sits 15 pt inside the edge and is 18 pt wide.
    private var ringInset: CGFloat { 15 }
    private var ringWidth: CGFloat { 18 }
    private var radius: CGFloat { diameter / 2 - ringInset }
    private var capDegrees: Double { Double(ringWidth / 2 / Swift.max(radius, 1)) * 180 / Double.pi }

    var body: some View {
        let p = theme.palette
        let f: Double = Swift.min(Swift.max(fraction, 0), 1)
        let angle: Double = (DialArc.startDegrees + f * DialArc.sweepDegrees) * Double.pi / 180
        let headX: CGFloat = radius * CGFloat(cos(angle))
        let headY: CGFloat = radius * CGFloat(sin(angle))
        ZStack {
            if theme.surface == .plate {
                DialArc(from: 0, to: Swift.max(f, 0.02), capDegrees: 0)
                    .stroke(p.accent, style: StrokeStyle(lineWidth: 2, lineCap: .butt, dash: [2, 6]))
                    .padding(ringInset)
                    .opacity(flash)
            } else {
                legacyBloom(p: p, fraction: f, headX: headX, headY: headY)
            }
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .environment(\.screenMode, .ritual)
        .task(id: moment?.id) { await play() }
    }

    private func legacyBloom(p: ThemePalette, fraction f: Double, headX: CGFloat, headY: CGFloat) -> some View {
        ZStack {
            DialArc(from: 0, to: Swift.max(f, 0.02), capDegrees: capDegrees)
                .stroke(
                    theme.heatShapeStyle(fallback: p.heatStops.isEmpty ? [tint] : p.heatStops,
                                         startDegrees: DialArc.startDegrees,
                                         endDegrees: DialArc.startDegrees + DialArc.sweepDegrees),
                    style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                )
                .brightness(0.25)
                .shadow(color: tint.opacity(0.85), radius: 14)
                .padding(ringInset)
                .opacity(flash)
            Circle()
                .fill(tint)
                .frame(width: ringWidth * 0.9, height: ringWidth * 0.9)
                .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 2))
                .shadow(color: tint.opacity(0.9), radius: 10)
                .scaleEffect(headScale)
                .opacity(headOpacity)
                .offset(x: headX, y: headY)
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func play() async {
        // Only a fresh moment plays (coming back to Home later doesn't replay it).
        guard let moment, Date().timeIntervalSince(moment.at) < 2 else { return }
        if theme.motion.stepped != nil {
            guard !theme.reduceMotion else { flash = 0; return }
            // A single ink confirmation frame; no luminous bloom or head movement on an instrument.
            flash = 1
            try? await Task.sleep(for: .milliseconds(120))
            flash = 0
            return
        }
        if theme.reduceMotion {
            withAnimation(theme.motion.ease(0.25)) { flash = 0.7 }
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(theme.motion.ease(0.6)) { flash = 0 }
            return
        }
        withAnimation(theme.motion.ease(0.18)) {
            flash = 1
            headOpacity = 1
            headScale = 1.8
        }
        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled else { return }
        withAnimation(theme.motion.springLike(response: 0.45, damping: 0.55)) { headScale = 1 }
        withAnimation(theme.motion.ease(0.9)) { flash = 0 }
        try? await Task.sleep(for: .milliseconds(500))
        withAnimation(theme.motion.ease(0.4)) { headOpacity = 0 }
    }
}
