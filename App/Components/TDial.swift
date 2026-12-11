import SwiftUI
import TerpyKit

/// Hero heat dial (§7.2): live heater temp, target, phase ring, time remaining, boost count.
/// VoiceOver: one adjustable element stepping the target by 5 °F.
struct TDial: View {
    @Environment(\.theme) private var theme
    var heaterF: Double
    var targetF: Double
    var phase: DialPhase
    var progress: Double          // 0…1 through the whole cycle
    var timeRemaining: Int
    var boostCount: Int
    var profileColor: Color
    var useCelsius = false
    /// False while no device is connected: the heater reads "--" instead of a fake 0°.
    var heaterKnown = true
    var animated = true
    var diameter: CGFloat = 290
    /// False when the countdown is already shown large beside the dial (Dab Live): the centre then
    /// keeps only the boost count, so nothing crowds the ring ends at the bottom.
    var showsTimer = true
    var onAdjust: ((Double) -> Void)?
    var onLongPress: (() -> Void)?

    private var ringWidth: CGFloat { 18 }

    var body: some View {
        ZStack {
            if theme.instrumentDial || theme.dialSkin == .instrument {
                InstrumentDial(heater: heaterKnown ? shown(heaterF) : nil, target: shown(targetF),
                               phase: phase.label, running: phase.isRunning,
                               temperatureFraction: temperatureFraction, cycleFraction: cycleFraction,
                               time: phase.isRunning ? timeString(timeRemaining) : "--:--",
                               boosts: boostCount, celsius: useCelsius, diameter: diameter)
            } else {
                base
                temperatureRing
                cycleRing
                center
                if phase.isRunning && animated && !theme.reduceMotion { ambientLayer }
            }
        }
        .frame(width: diameter, height: diameter)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)   // fixed-size graphic; VoiceOver reads the full value
        .contentShape(Circle())
        .onLongPressGesture(minimumDuration: 0.45) {
            FeedbackCenter.send(.dialStep, theme: theme)
            onLongPress?()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heat dial")
        .accessibilityValue(accessibilityValue)
        .accessibilityHint(accessibilityHintText)
        .accessibilityAdjustableAction { direction in
            // Always 5 °F per step (even when the dial shows °C); clamped to the safe range here
            // and again by the setter.
            switch direction {
            case .increment: adjustTarget(by: 5)
            case .decrement: adjustTarget(by: -5)
            @unknown default: break
            }
        }
        .accessibilityAction(named: Text("Edit profile")) { onLongPress?() }
        .accessibilityIdentifier("heatDial")
    }

    private func adjustTarget(by deltaF: Double) {
        guard let onAdjust else { return }
        let range = DeviceStore.tempRangeF
        let next = min(max(targetF + deltaF, range.lowerBound), range.upperBound)
        onAdjust(next)
    }

    private var unitWord: String { useCelsius ? "degrees Celsius" : "degrees Fahrenheit" }

    private var accessibilityValue: String {
        let phaseText = "Phase \(phase.label)"
        let heaterText = heaterKnown ? "heater \(shown(heaterF)) \(unitWord)" : "heater not connected"
        let targetText = "target \(shown(targetF)) \(unitWord)"
        var parts: [String] = [phaseText, heaterText, targetText]
        if phase.isRunning { parts.append("\(max(timeRemaining, 0)) seconds left") }
        if boostCount > 0 {
            let plural = boostCount == 1 ? "" : "s"
            parts.append("\(boostCount) boost\(plural)")
        }
        return parts.joined(separator: ", ")
    }

    private var accessibilityHintText: String {
        let step = useCelsius ? "about 3 degrees Celsius" : "5 degrees"
        var hint = ""
        if onAdjust != nil { hint = "Swipe up or down to change the target by \(step). " }
        if onLongPress != nil { hint += "Use the actions to edit the profile." }
        return hint
    }

    // MARK: Layers

    /// The theme's `ambient` token, drawn above the dial while a cycle runs (caller checks
    /// running / animated / Reduce Motion).
    @ViewBuilder private var ambientLayer: some View {
        switch theme.ambient {
        case .none:
            EmptyView()
        case .vapor:
            VaporWisps(color: profileColor)
                .frame(width: diameter * 0.6, height: diameter * 0.45)
                .offset(y: -diameter * 0.62)
        case .leaves:
            LeafSpecks(color: theme.palette.accent)
                .frame(width: diameter * 0.6, height: diameter * 0.45)
                .offset(y: -diameter * 0.62)
        case .neon:
            neonBreath
        }
    }

    /// Grandaddy Purp: a soft halo along the heat fill that breathes (about a 3 s cycle) with the
    /// heater: its reach and strength scale with how far the heater has climbed toward the target,
    /// so it is faint while cold and fullest at temperature. Sits on top of the static glow that
    /// `temperatureRing` draws. Decorative only; the ring, head, phase name and numbers carry state.
    @ViewBuilder private var neonBreath: some View {
        let f = temperatureFraction
        if heaterKnown && f > 0.01, let halo = theme.glowColor(onControl: false, tint: profileColor) {
            let baseRadius: CGFloat = theme.glow?.radius ?? 18
            TimelineView(.animation(minimumInterval: MotionCadence.particles)) { context in
                let t: Double = context.date.timeIntervalSinceReferenceDate
                let wave: Double = 0.5 + 0.5 * sin(t * 2 * Double.pi / 3.0)
                DialArc(from: 0, to: f, capDegrees: capDegrees)
                    .stroke(halo, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                    .blur(radius: baseRadius * CGFloat(0.35 + 0.65 * wave * f))
                    .opacity(0.25 + 0.75 * wave * f)
            }
            .padding(diameter / 2 - temperatureRadius)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var base: some View {
        let p = theme.palette
        switch theme.surface {
        case .glass:
            Circle()
                .fill(Color.clear)
                .themedSurface(.circle)
                .overlay(
                    Circle().fill(
                        RadialGradient(colors: [profileColor.opacity(phase.isRunning ? 0.28 : 0.08), .clear],
                                       center: .center, startRadius: 10, endRadius: diameter * 0.5)
                    )
                )
        case .clay:
            // Extruded knob sitting in an inset track (§8.3 signature control).
            ZStack {
                Circle().fill(p.surface).themedSurface(.circle, state: .pressed)
                Circle()
                    .fill(p.surfaceRaised)
                    .padding(ringWidth + 14)   // space-ok: dial ring geometry
                    .shadow(color: p.shadowHighlight, radius: 8, x: -6, y: -6)
                    .shadow(color: p.shadowDepth, radius: 8, x: 6, y: 6)
                knobTick
            }
        case .sticker:
            Circle()
                .fill(p.surface)
                .overlay(Circle().stroke(p.stroke, lineWidth: theme.shape.outline))
                .background(Circle().fill(p.accent2).offset(x: theme.shape.hardOffset, y: theme.shape.hardOffset))
        case .plate:
            // A ruled disc; the full instrument (ticks, numerals) is designed with the theme in R4.
            Circle()
                .fill(p.surface)
                .overlay(Circle().stroke(p.stroke, lineWidth: theme.shape.hairline))
        case .ruled:
            // Paper disc: a clean page with one margin ring and no shadow.
            Circle()
                .fill(p.surface)
                .overlay(Circle().stroke(p.stroke, lineWidth: theme.shape.hairline))
                .overlay(Circle().stroke(p.accent.opacity(0.35), lineWidth: theme.shape.hairline)
                    .padding(diameter * 0.16))
        }
    }

    /// Clay knob's pointer: rotates with the target temperature.
    private var knobTick: some View {
        let f = (targetF - DeviceStore.tempRangeF.lowerBound)
            / (DeviceStore.tempRangeF.upperBound - DeviceStore.tempRangeF.lowerBound)
        return Capsule()
            .fill(theme.palette.accent)
            .frame(width: 6, height: 18)
            .offset(y: -(diameter / 2 - ringWidth - 30))
            .rotationEffect(.degrees(-135 + 270 * f))
            .accessibilityHidden(true)
    }

    // MARK: Rings
    //
    // Both rings share one 270-degree sweep that starts at the lower left (7:30) and ends at the
    // lower right (4:30), drawn by `DialArc` so every start/stop sits on the same angle and the round
    // caps never poke past it. Both are animatable, so they glide as the heater/progress change.

    /// Radius (from the dial's centre) of the thick temperature ring and the thin cycle ring.
    private var temperatureRadius: CGFloat { diameter / 2 - 15 }
    private var cycleRadius: CGFloat { diameter / 2 - 2 }
    private var cycleWidth: CGFloat { 3 }
    /// Where the cycle ring switches from preheat to the timed part (`DashboardState.progress`).
    private var preheatShare: Double { 0.25 }

    private var ringAnimation: Animation? { animated ? theme.spring : nil }

    /// 0...1: how far the heater has climbed from room temperature to the target.
    private var temperatureFraction: Double {
        let ambientF = 72.0
        guard heaterKnown else { return 0 }
        return min(max((heaterF - ambientF) / max(targetF - ambientF, 1), 0), 1)
    }

    private var cycleFraction: Double { phase.isRunning ? min(max(progress, 0), 1) : 0 }

    private var capDegrees: Double { Double(ringWidth / 2 / temperatureRadius) * 180 / .pi }
    private var thinCapDegrees: Double { Double(cycleWidth / 2 / cycleRadius) * 180 / .pi }

    /// The theme's glow on the heat fill (Glassware: profile colour, any phase; control-glow themes
    /// such as Grandaddy Purp: only while a cycle runs). nil = no glow.
    private var heatGlow: Color? {
        guard let glow = theme.glow else { return nil }
        if glow.onControls && !phase.isRunning { return nil }
        return theme.glowColor(onControl: false, tint: profileColor)
    }

    /// Thick ring: track plus the heat-gradient fill and a pulsing head while a cycle runs.
    private var temperatureRing: some View {
        let f = temperatureFraction
        return ZStack {
            if case .dither(let cell) = theme.heatFill {
                ditherArcs(f, cell: cell)
            } else if theme.dialSkin == .solid {
                solidArcs(f)
            } else {
                DialSkinRing(skin: theme.dialSkin, fraction: f, radius: temperatureRadius, width: ringWidth,
                             colors: theme.palette.heatStops, track: theme.palette.track,
                             glow: heatGlow, glowRadius: theme.glow?.radius ?? 0)
            }
            if phase.isRunning && heaterKnown && f > 0.01 {
                DialHead(color: profileColor, pulsing: animated && !theme.reduceMotion) {
                    DialDot(fraction: f, size: ringWidth * 0.55)
                }
            }
        }
        .animation(ringAnimation, value: f)
        .padding(diameter / 2 - temperatureRadius)
        .accessibilityHidden(true)
    }

    /// Dither heat ring: the track, then a Bayer ramp whose density rises with the temperature.
    private func ditherArcs(_ f: Double, cell: CGFloat) -> some View {
        let p = theme.palette
        return ZStack {
            DialArc(from: 0, to: 1, capDegrees: 0)
                .stroke(p.track, style: StrokeStyle(lineWidth: ringWidth, lineCap: .butt))
            DitherArcFill(fraction: f, radius: temperatureRadius, width: ringWidth, cell: cell, ink: p.accent)
        }
    }

    /// The default solid ring (every theme's own look).
    private func solidArcs(_ f: Double) -> some View {
        let p = theme.palette
        let ring = StrokeStyle(lineWidth: ringWidth, lineCap: .round)
        return ZStack {
            DialArc(from: 0, to: 1, capDegrees: capDegrees)
                .stroke(p.track, style: ring)
            DialArc(from: 0, to: f, capDegrees: capDegrees)
                .stroke(
                    AngularGradient(colors: p.heatStops, center: .center,
                                    startAngle: .degrees(DialArc.startDegrees),
                                    endAngle: .degrees(DialArc.startDegrees + DialArc.sweepDegrees)),
                    style: ring
                )
                .shadow(color: heatGlow ?? Color.clear, radius: heatGlow == nil ? 0 : (theme.glow?.radius ?? 0))
        }
    }

    /// Thin outer ring: where the cycle is. Preheat is the first quarter (filled by temperature),
    /// the timed part is the rest (filled by time), with a dot at the Ready point between them.
    private var cycleRing: some View {
        let p = theme.palette
        let gap = 0.012
        let style = StrokeStyle(lineWidth: cycleWidth, lineCap: .round)
        let preheatEnd = preheatShare - gap
        let timedStart = preheatShare + gap
        let fill = phase == .cooldown ? p.textSecondary : p.accentText
        let f = cycleFraction
        let reachedReady = phase.isRunning && phase != .preheat
        return ZStack {
            DialArc(from: 0, to: preheatEnd, capDegrees: thinCapDegrees).stroke(p.track, style: style)
            DialArc(from: timedStart, to: 1, capDegrees: thinCapDegrees).stroke(p.track, style: style)
            DialArc(from: 0, to: min(f, preheatEnd), capDegrees: thinCapDegrees).stroke(fill, style: style)
            DialArc(from: timedStart, to: max(f, timedStart), capDegrees: thinCapDegrees).stroke(fill, style: style)
            DialDot(fraction: preheatShare, size: reachedReady ? 8 : 5)
                .fill(reachedReady ? fill : p.track)
        }
        .animation(ringAnimation, value: f)
        .animation(ringAnimation, value: phase)
        .padding(diameter / 2 - cycleRadius)
        .accessibilityHidden(true)
    }

    private var center: some View {
        let p = theme.palette
        return VStack(spacing: Space.xs) {
            Text(phase.label.uppercased())
                .font(theme.type.caption.weight(.bold))
                .tracking(1.5)
                .foregroundStyle(phase.isRunning ? p.accentText : p.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(heaterKnown ? "\(shown(heaterF))" : "--")
                    .font(theme.type.numeralsHero)
                    .foregroundStyle(p.textPrimary)
                    .contentTransition(.numericText())
                Text(useCelsius ? "°C" : "°F")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textSecondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text("Target \(shown(targetF)) \(useCelsius ? "°C" : "°F")")
                .font(theme.type.numeralsSmall)
                .monospacedDigit()
                .foregroundStyle(p.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            // Sits between the two ring ends at the bottom: kept narrower than the gap there
            // (about half the diameter) and scaled down rather than allowed onto the ring.
            HStack(spacing: Space.s) {
                if showsTimer {
                    Label(phase.isRunning ? timeString(timeRemaining) : "--:--", systemImage: "timer")
                }
                Label("\(boostCount)", systemImage: "bolt.fill")
            }
            .labelStyle(.titleAndIcon)
            .font(theme.type.caption.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(p.textPrimary)
            .frame(maxWidth: diameter * 0.46)
            .padding(.top, Space.xs)
        }
        .frame(width: diameter * 0.62)
    }

    private func shown(_ f: Double) -> Int {
        Int((useCelsius ? (f - 32) * 5 / 9 : f).rounded())
    }

    private func timeString(_ s: Int) -> String {
        String(format: "%d:%02d", max(s, 0) / 60, max(s, 0) % 60)
    }
}

/// A piece of the dial's 270-degree sweep (gap at the bottom). `from`/`to` are fractions of the sweep
/// (0 = lower left, 1 = lower right). `capDegrees` pulls each end in so a round line cap ends exactly
/// on the requested angle instead of sticking out past it. Animatable in `from` and `to`.
struct DialArc: Shape {
    static let startDegrees = 135.0
    static let sweepDegrees = 270.0

    var from: Double
    var to: Double
    var capDegrees: Double = 0

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(from, to) }
        set { from = newValue.first; to = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let square = CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        let f0 = min(max(from, 0), 1) * Self.sweepDegrees + capDegrees
        let f1 = min(max(to, 0), 1) * Self.sweepDegrees - capDegrees
        guard f1 - f0 > 0.01 else { return Path() }
        // Circle's path starts at 3 o'clock and runs clockwise on screen; rotate to the sweep start.
        let arc = Circle().path(in: square).trimmedPath(from: f0 / 360, to: f1 / 360)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let turn = CGAffineTransform(translationX: c.x, y: c.y)
            .rotated(by: Self.startDegrees * .pi / 180)
            .translatedBy(x: -c.x, y: -c.y)
        return arc.applying(turn)
    }
}

/// A dot on the sweep at `fraction` (sits on the same circle as the `DialArc` it rides).
struct DialDot: Shape {
    var fraction: Double
    var size: CGFloat

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let clamped: Double = min(max(fraction, 0), 1)
        let degrees: Double = DialArc.startDegrees + clamped * DialArc.sweepDegrees
        let a: Double = degrees * Double.pi / 180
        let x: CGFloat = rect.midX + radius * CGFloat(cos(a))
        let y: CGFloat = rect.midY + radius * CGFloat(sin(a))
        return Path(ellipseIn: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size))
    }
}

/// The glowing head at the end of the temperature fill. Pulses while a cycle runs.
struct DialHead<Dot: Shape>: View {
    var color: Color
    var pulsing: Bool
    @ViewBuilder var dot: () -> Dot

    var body: some View {
        if pulsing {
            TimelineView(.animation(minimumInterval: MotionCadence.frame)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let wave: Double = 0.5 + 0.5 * sin(t * 4)
                head(glow: 0.35 + 0.35 * wave)
            }
        } else {
            head(glow: 0.4)
        }
    }

    private func head(glow: Double) -> some View {
        ZStack {
            dot().fill(color.opacity(glow)).blur(radius: 6)
            dot().fill(Color.white.opacity(0.9))
        }
        .allowsHitTesting(false)
    }
}

/// Faint vapor wisps above the dial while heating (Canvas + TimelineView, ≤ 30 particles).
struct VaporWisps: View {
    var color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: MotionCadence.particles)) { context in
            Canvas { ctx, size in
                let t = context.date.timeIntervalSinceReferenceDate
                var rng = SeededRNG(seed: 0xBEEF)
                for _ in 0..<24 {
                    let speed = 0.08 + rng.unit() * 0.12
                    let phase = (t * speed + rng.unit()).truncatingRemainder(dividingBy: 1)
                    let x = size.width * (0.2 + rng.unit() * 0.6) + sin(t * 0.8 + rng.unit() * 6) * 10
                    let y = size.height * (1 - phase)
                    let r = 6 + rng.unit() * 14 * phase
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                             with: .color(color.opacity(0.10 * (1 - phase))))
                }
            }
            .blur(radius: 6)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Sage's ambient: a few leaf specks drifting up and sideways above the dial while heating
/// (Canvas + TimelineView, 16 particles — the spec cap is 20). Same seed every render.
struct LeafSpecks: View {
    var color: Color
    private static let count = 16

    var body: some View {
        TimelineView(.animation(minimumInterval: MotionCadence.particles)) { context in
            Canvas { ctx, size in
                let t = context.date.timeIntervalSinceReferenceDate
                var rng = SeededRNG(seed: 0x5A6E)
                for _ in 0..<LeafSpecks.count {
                    let speed = 0.05 + rng.unit() * 0.07
                    let phase = (t * speed + rng.unit()).truncatingRemainder(dividingBy: 1)
                    let seedX = rng.unit()
                    let sway = rng.unit() * 6
                    let spin = rng.unit() * 2 * Double.pi
                    let leafSize = 4 + rng.unit() * 5
                    let x = size.width * (0.15 + seedX * 0.7) + sin(t * 0.6 + sway) * 14
                    let y = size.height * (1 - phase)
                    let fade = sin(phase * Double.pi)   // in and out, never a pop
                    var layer = ctx
                    layer.translateBy(x: x, y: y)
                    layer.rotate(by: .radians(spin + t * 0.5))
                    let box = CGRect(x: -leafSize * 0.4, y: -leafSize, width: leafSize * 0.8, height: leafSize * 2)
                    layer.fill(LeafShape().path(in: box), with: .color(color.opacity(0.55 * fade)))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Compact ring or bar gauge for battery, timers and stats.
struct TGauge: View {
    enum Style { case ring, bar }
    @Environment(\.theme) private var theme
    var value: Double             // 0…1
    var label: String
    var valueText: String
    var style: Style = .ring
    var tint: Color?
    var size: CGFloat = 64

    var body: some View {
        let p = theme.palette
        let v = min(max(value, 0), 1)
        let fill = tint ?? p.accent
        Group {
            switch style {
            case .ring:
                VStack(spacing: Space.xs) {
                    ZStack {
                        if theme.segmented != nil {
                            GaugeRingCells(fraction: v, fill: fill, track: p.track)
                        } else {
                            Circle().stroke(p.track, lineWidth: 7)
                            Circle().trim(from: 0, to: v)
                                .stroke(fill, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        Text(valueText)
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textPrimary)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                            .padding(Space.s)
                    }
                    .frame(width: size, height: size)
                    Text(label).font(theme.type.caption).foregroundStyle(p.textSecondary).lineLimit(1)
                }
            case .bar:
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        Text(label).font(theme.type.caption).foregroundStyle(p.textSecondary)
                        Spacer()
                        Text(valueText).font(theme.type.numeralsSmall).foregroundStyle(p.textPrimary)
                    }
                    TMeter(fraction: v, height: 8, fill: fill, emptyShowsMin: false)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
    }
}

/// Fixed radial segments; draw the track and fill without a rotating view or a continuous sweep.
private struct GaugeRingCells: View {
    var fraction: Double
    var fill: Color
    var track: Color

    var body: some View {
        let cells = 16
        let filled = SegmentedFill.filledCells(fraction: fraction, cells: cells)
        ZStack {
            ForEach(0..<cells, id: \.self) { i in
                Circle().trim(from: Double(i) / Double(cells), to: (Double(i) + 0.75) / Double(cells))
                    .stroke(i < filled ? fill : track, lineWidth: 7)
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}
