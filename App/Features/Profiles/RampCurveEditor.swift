import SwiftUI
import TerpyKit

/// Draggable ramp graph (§7.5): keyframes snap to 5 °F and 1 s, clamped to the device's minimum
/// and the ramp ceiling min(warn, max, 590). Tap empty space to add a point (max 16), select one to
/// delete it. Shows how many live writes the engine would make at the current pacing.
struct RampCurveEditor: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Binding var curve: RampCurve
    var durationS: Double
    var limits: ProfileLimits

    @State private var selected: Int?
    @State private var dragging: Int?

    private var maxT: Double { max(durationS, curve.durationS, 10) }
    private var lowF: Double { limits.minTempF }
    private var highF: Double { limits.rampCeilingF }

    var body: some View {
        let p = theme.palette
        let celsius = model.units == .celsius
        VStack(alignment: .leading, spacing: Space.m) {
            TSegmented(RampInterpolation.allCases, selection: $curve.interpolation, groupLabel: "Curve shape") { $0.label.capitalized }

            GeometryReader { geo in
                let size = geo.size
                ZStack(alignment: .topLeading) {
                    // Grid + ceiling line.
                    Path { path in
                        for i in 0...4 {
                            let y = size.height * CGFloat(i) / 4
                            path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y))
                        }
                    }
                    .stroke(p.track, lineWidth: 1)
                    curvePath(in: size)
                        .stroke(p.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    ForEach(Array(curve.boosts.enumerated()), id: \.offset) { _, b in
                        let x = CGFloat(min(b.atS / maxT, 1)) * size.width
                        Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) }
                            .stroke(p.warning, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    }
                    ForEach(Array(curve.keyframes.enumerated()), id: \.offset) { i, k in
                        keyframeHandle(i, k, size: size, celsius: celsius)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { loc in add(at: loc, in: size) }
            }
            .frame(height: 200)
            .padding(Space.s)
            .themedSurface(.control)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Ramp curve")

            AdaptiveRow {
                Text("\(ProfileFormat.temp(lowF, celsius: celsius)) – \(ProfileFormat.temp(highF, celsius: celsius)) · 0–\(Int(maxT)) s")
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
                Spacer()
                if let s = selected, s < curve.keyframes.count {
                    let k = curve.keyframes[s]
                    Text("\(Int(k.timeS)) s · \(ProfileFormat.temp(k.tempF, celsius: celsius))")
                        .font(theme.type.numeralsSmall).foregroundStyle(p.textPrimary)
                }
            }

            AdaptiveRow {
                TButton("Add point", systemImage: "plus", fullWidth: true) { addAfterSelection() }
                    .disabled(curve.keyframes.count >= RampCurve.maxKeyframes)
                TButton("Delete point", systemImage: "trash", kind: .destructive, fullWidth: true) {
                    if let s = selected, curve.keyframes.count > 2 { curve.keyframes.remove(at: s); selected = nil }
                }
                .disabled(selected == nil || curve.keyframes.count <= 2)
            }

            VStack(alignment: .leading, spacing: Space.s) {
                AdaptiveRow {
                    Text("Device boosts").font(theme.type.callout.weight(.semibold)).foregroundStyle(p.textPrimary)
                    Spacer()
                    TButton("Add", systemImage: "plus", kind: .chip) {
                        curve.boosts.append(RampBoost(atS: (maxT * 0.6).rounded()))
                    }
                    .disabled(curve.boosts.count >= 4)
                }
                ForEach(Array(curve.boosts.enumerated()), id: \.offset) { i, b in
                    HStack(spacing: Space.s) {
                        TStepper("Boost at", value: Binding(
                            get: { curve.boosts[min(i, curve.boosts.count - 1)].atS },
                            set: { v in if i < curve.boosts.count { curve.boosts[i].atS = min(max(v.rounded(), 0), maxT) } }),
                                 in: 0...maxT, step: 1) { "\(Int($0)) s" }
                        Button { if i < curve.boosts.count { curve.boosts.remove(at: i) } } label: {
                            HStack(spacing: Space.xs) {
                                if theme.surface == .plate { Image(systemName: "exclamationmark.triangle.fill") }
                                Image(systemName: "minus.circle.fill")
                            }
                            .font(theme.type.caption)
                            .foregroundStyle(p.danger)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TTapStyle())
                        .accessibilityLabel("Remove boost")
                    }
                }
                Text("A boost fires only if the device's boost stays under your warn limit.")
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
            }

            Text(previewLine).font(theme.type.caption).foregroundStyle(p.textSecondary)
        }
    }

    // MARK: Geometry

    private func point(_ k: RampKeyframe, in size: CGSize) -> CGPoint {
        let tFrac: Double = min(max(k.timeS / maxT, 0), 1)
        let span: Double = max(highF - lowF, 1)
        let fFrac: Double = min(max((k.tempF - lowF) / span, 0), 1)
        let x: CGFloat = CGFloat(tFrac) * size.width
        let y: CGFloat = CGFloat(1 - fFrac) * size.height
        return CGPoint(x: x, y: y)
    }

    private func value(at loc: CGPoint, in size: CGSize) -> RampKeyframe {
        let w: CGFloat = max(size.width, 1)
        let h: CGFloat = max(size.height, 1)
        let xFrac: CGFloat = min(max(loc.x / w, 0), 1)
        let yFrac: CGFloat = min(max(loc.y / h, 0), 1)
        let t: Double = Double(xFrac) * maxT
        let f: Double = lowF + Double(1 - yFrac) * (highF - lowF)
        return RampKeyframe(snapT(t), clampF(f))
    }

    // Split out of `body` so the Swift 6.0 type checker stays within its time budget.
    private func keyframeHandle(_ i: Int, _ k: RampKeyframe, size: CGSize, celsius: Bool) -> some View {
        let p = theme.palette
        let isSelected = selected == i
        let dot = Circle()
            .fill(isSelected ? p.accent : p.background)
            .overlay(Circle().stroke(p.accent, lineWidth: 3))
            .frame(width: 22, height: 22)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .position(point(k, in: size))
        let drag = DragGesture(minimumDistance: 2)
            .onChanged { g in
                dragging = i
                selected = i
                move(i, to: g.location, in: size)
            }
            .onEnded { _ in dragging = nil }
        return dot
            .gesture(drag)
            .onTapGesture { selected = (isSelected ? nil : i) }
            .modifier(KeyframeAccessibility(label: keyframeLabel(i, k, celsius: celsius), isSelected: isSelected,
                                            toggle: { selected = (selected == i ? nil : i) },
                                            step: { up in nudge(i, up: up) },
                                            shiftTime: { later in nudgeTime(i, later: later) }))
    }

    private func keyframeLabel(_ i: Int, _ k: RampKeyframe, celsius: Bool) -> String {
        let temp = ProfileFormat.temp(k.tempF, celsius: celsius)
        return "Point \(i + 1): \(Int(k.timeS)) seconds, \(temp)"
    }

    private func nudge(_ i: Int, up: Bool) {
        guard curve.keyframes.indices.contains(i) else { return }
        var kf = curve.keyframes[i]
        let delta = up ? RampCurve.snapTempF : -RampCurve.snapTempF
        kf.tempF = clampF(kf.tempF + delta)
        curve.keyframes[i] = kf
    }

    /// VoiceOver: move a point earlier or later by one snap step (1 s), so a curve can be authored without
    /// dragging. Temperature stays on the adjustable swipe.
    private func nudgeTime(_ i: Int, later: Bool) {
        guard curve.keyframes.indices.contains(i) else { return }
        var kf = curve.keyframes[i]
        kf.timeS = snapT(kf.timeS + (later ? RampCurve.snapTimeS : -RampCurve.snapTimeS))
        guard kf != curve.keyframes[i] else { return }
        curve.keyframes[i] = kf
        FeedbackCenter.send(.dialStep, theme: theme)
    }

    private func curvePath(in size: CGSize) -> Path {
        Path { path in
            let n = 80
            var first = true
            for i in 0...n {
                let t = maxT * Double(i) / Double(n)
                guard let f = curve.value(at: t) else { continue }
                let pt = point(RampKeyframe(t, min(max(f, lowF), highF)), in: size)
                if first { path.move(to: pt); first = false } else { path.addLine(to: pt) }
            }
        }
    }

    private func snapT(_ t: Double) -> Double { min(max((t / RampCurve.snapTimeS).rounded() * RampCurve.snapTimeS, 0), maxT) }

    private func clampF(_ f: Double) -> Double {
        let s = (f / RampCurve.snapTempF).rounded() * RampCurve.snapTempF
        return min(max(s, (lowF / RampCurve.snapTempF).rounded(.up) * RampCurve.snapTempF),
                   (highF / RampCurve.snapTempF).rounded(.down) * RampCurve.snapTempF)
    }

    // MARK: Edits

    private func move(_ i: Int, to loc: CGPoint, in size: CGSize) {
        guard i < curve.keyframes.count else { return }
        let new = value(at: loc, in: size)
        let old = curve.keyframes[i]
        guard new != old else { return }
        curve.keyframes[i] = new
        FeedbackCenter.send(.dialStep, theme: theme)
    }

    private func add(at loc: CGPoint, in size: CGSize) {
        guard dragging == nil, curve.keyframes.count < RampCurve.maxKeyframes else { return }
        let k = value(at: loc, in: size)
        curve.keyframes.append(k)
        selected = curve.keyframes.count - 1
        FeedbackCenter.send(.dialStep, theme: theme)
    }

    private func addAfterSelection() {
        guard curve.keyframes.count < RampCurve.maxKeyframes else { return }
        let sorted = curve.sortedKeyframes
        let lastT = sorted.last?.timeS ?? 0
        let t = snapT(min(lastT + 10, maxT))
        let f = clampF(curve.value(at: t) ?? sorted.last?.tempF ?? lowF)
        curve.keyframes.append(RampKeyframe(t, f))
        selected = curve.keyframes.count - 1
    }

    private var previewLine: String {
        let v = curve.validated(limits: limits)
        guard v.isValid, v.curve.keyframes.count >= 2 else { return "Add at least two points." }
        let schedule = RampEngine.schedule(.curve(v.curve), durationS: max(durationS, v.curve.durationS), limits: limits)
        var s = "About \(schedule.writes.count) live target writes over the cycle (no flash writes)."
        if !v.adjustments.isEmpty { s += " Some points were clamped to your limits." }
        return s
    }
}

/// VoiceOver for one ramp keyframe: label, selected trait, select action, ±5 °F adjust.
private struct KeyframeAccessibility: ViewModifier {
    let label: String
    let isSelected: Bool
    let toggle: () -> Void
    let step: (Bool) -> Void
    let shiftTime: (Bool) -> Void

    func body(content: Content) -> some View {
        let traits: AccessibilityTraits = isSelected ? .isSelected : []
        return content
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(traits)
            .accessibilityHint("Swipe up or down to change its temperature. Use the actions rotor to move it earlier or later. Double tap to select it for deleting.")
            .accessibilityAction { toggle() }
            .accessibilityAction(named: "One second later") { shiftTime(true) }
            .accessibilityAction(named: "One second earlier") { shiftTime(false) }
            .accessibilityAdjustableAction { dir in
                switch dir {
                case .increment: step(true)
                case .decrement: step(false)
                @unknown default: break
                }
            }
    }
}
