import SwiftUI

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
    var onAdjust: ((Double) -> Void)?
    var onLongPress: (() -> Void)?

    private var ringWidth: CGFloat { 18 }

    var body: some View {
        ZStack {
            base
            progressRing
            phaseRing
            center
            if theme.id == .glassware && phase.isRunning && animated && !theme.reduceMotion {
                VaporWisps(color: profileColor)
                    .frame(width: diameter * 0.6, height: diameter * 0.45)
                    .offset(y: -diameter * 0.62)
            }
        }
        .frame(width: diameter, height: diameter)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)   // fixed-size graphic; VoiceOver reads the full value
        .contentShape(Circle())
        .onLongPressGesture(minimumDuration: 0.45) {
            Haptics.tick(theme)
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
                    .padding(ringWidth + 14)
                    .shadow(color: p.shadowHighlight, radius: 8, x: -6, y: -6)
                    .shadow(color: p.shadowDepth, radius: 8, x: 6, y: 6)
                knobTick
            }
        case .sticker:
            Circle()
                .fill(p.surface)
                .overlay(Circle().stroke(p.stroke, lineWidth: theme.shape.outline))
                .background(Circle().fill(p.accent2).offset(x: theme.shape.hardOffset, y: theme.shape.hardOffset))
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

    private var progressRing: some View {
        let p = theme.palette
        let inset = theme.surface == .clay ? 8.0 : ringWidth / 2 + 6
        return ZStack {
            Circle()
                .trim(from: 0, to: 0.75)
                .stroke(p.track, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle()
                .trim(from: 0, to: 0.75 * max(min(heaterF / max(targetF, 1), 1), 0))
                .stroke(
                    AngularGradient(colors: p.heatStops, center: .center,
                                    startAngle: .degrees(0), endAngle: .degrees(270)),
                    style: StrokeStyle(lineWidth: ringWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(135))
                .shadow(color: theme.id == .glassware ? profileColor.opacity(0.6) : .clear, radius: 10)
                .animation(theme.spring, value: heaterF)
        }
        .padding(inset)
    }

    /// Thin outer ring split into preheat / ready / active / cooldown; the current one is bold.
    private var phaseRing: some View {
        let p = theme.palette
        let gap = 0.012
        let segment = 0.75 / Double(DialPhase.ring.count)
        return ZStack {
            ForEach(Array(DialPhase.ring.enumerated()), id: \.offset) { index, ph in
                let start = Double(index) * segment + gap
                let current = ph == phase
                let done = phase.isRunning && (DialPhase.ring.firstIndex(of: phase) ?? 0) > index
                Circle()
                    .trim(from: start, to: start + segment - gap * 2)
                    .stroke(current ? p.accentText : (done ? p.textSecondary : p.track),
                            style: StrokeStyle(lineWidth: current ? 5 : 3, lineCap: .round))
                    .rotationEffect(.degrees(135))
            }
        }
        .padding(theme.surface == .clay ? -2 : 0)
        .accessibilityHidden(true)
    }

    private var center: some View {
        let p = theme.palette
        return VStack(spacing: 2) {
            Text(phase.label.uppercased())
                .font(theme.type.caption.weight(.bold))
                .tracking(1.5)
                .foregroundStyle(phase.isRunning ? p.accentText : p.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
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
            HStack(spacing: 10) {
                Label(phase.isRunning ? timeString(timeRemaining) : "--:--", systemImage: "timer")
                Label("\(boostCount)", systemImage: "bolt.fill")
            }
            .labelStyle(.titleAndIcon)
            .font(theme.type.numeralsSmall)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(p.textPrimary)
            .padding(.top, 6)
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

/// Faint vapor wisps above the dial while heating (Canvas + TimelineView, ≤ 30 particles).
struct VaporWisps: View {
    var color: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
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
                VStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(p.track, lineWidth: 7)
                        Circle().trim(from: 0, to: v)
                            .stroke(fill, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(valueText)
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textPrimary)
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                            .padding(8)
                    }
                    .frame(width: size, height: size)
                    Text(label).font(theme.type.caption).foregroundStyle(p.textSecondary).lineLimit(1)
                }
            case .bar:
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(label).font(theme.type.caption).foregroundStyle(p.textSecondary)
                        Spacer()
                        Text(valueText).font(theme.type.numeralsSmall).foregroundStyle(p.textPrimary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(p.track)
                            Capsule().fill(fill).frame(width: geo.size.width * v)
                        }
                    }
                    .frame(height: 8)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(valueText)
    }
}
