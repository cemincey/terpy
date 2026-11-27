import Charts
import SwiftUI
import TerpyKit

// M4 heat-control pieces shared by Home and Heat: hold-to-start, Stop/Boost row, toast banner,
// live temperature graph, draw meter, timers card and recorded-cycle rows.

/// Start that arms only after a ~700 ms hold (§7.3). A quick tap explains instead of starting.
/// VoiceOver: the default action starts (an explicit, deliberate gesture — §12.1).
struct HoldToStartButton: View {
    @Environment(\.theme) private var theme
    var blockedReason: String?
    var onStart: () -> Void

    @GestureState private var holding = false
    @State private var fill: CGFloat = 0
    @State private var hint = false
    @State private var fired = false

    var body: some View {
        let p = theme.palette
        let enabled = blockedReason == nil
        VStack(spacing: Space.s) {
            Button {
                guard enabled else { return }
                if fired { fired = false; return }   // release after a completed hold
                hint = true
            } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: "flame.fill")
                    Text(holding ? "Keep holding…" : "Hold to start").lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(TButtonStyle(kind: .primary))
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    Capsule()
                        .fill(p.onAccent.opacity(0.28))
                        .frame(width: geo.size.width * fill)
                        .allowsHitTesting(false)
                }
                .clipShape(Capsule())
                .allowsHitTesting(false)
            }
            .simultaneousGesture(
                LongPressGesture(minimumDuration: HeatControlRules.holdToStartS, maximumDistance: 40)
                    .updating($holding) { value, state, _ in state = value }
                    .onEnded { _ in
                        guard enabled else { return }
                        fired = true
                        hint = false
                        onStart()
                    }
            )
            .disabled(!enabled)
            .onChange(of: holding) { _, now in
                if now && enabled {
                    withAnimation(.linear(duration: HeatControlRules.holdToStartS)) { fill = 1 }
                } else {
                    withAnimation(.easeOut(duration: 0.15)) { fill = 0 }
                }
            }
            .accessibilityLabel("Start heat")
            .accessibilityHint(enabled
                ? "Starts the heat cycle on your device right away. Without VoiceOver, press and hold the button to start."
                : (blockedReason ?? "Start is unavailable right now."))
            .accessibilityAction { if enabled { onStart() } }
            .accessibilityIdentifier("action.start")

            if let blockedReason {
                Label(blockedReason, systemImage: "lock.fill")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if hint {
                Text("Press and hold for a moment to start. Terpy never starts heat on its own.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// Stop (always reachable while running) + Boost (with its block reason).
struct StopBoostRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    var boostBlockedReason: String?
    var onStop: () -> Void
    var onBoost: () -> Void

    var body: some View {
        let layout = dynamicType.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.m))
                                                     : AnyLayout(HStackLayout(spacing: Space.m))
        VStack(alignment: .leading, spacing: Space.s) {
            layout {
                TButton("Stop", systemImage: "stop.fill", kind: .destructive, fullWidth: true, action: onStop)
                    .accessibilityLabel("Stop heat")
                    .accessibilityIdentifier("action.stop")
                TButton("Boost", systemImage: "bolt.fill", kind: .secondary, fullWidth: dynamicType.isAccessibilitySize, action: onBoost)
                    .disabled(boostBlockedReason != nil)
                    .accessibilityHint(boostBlockedReason ?? "Adds the profile's boost temperature and time.")
            }
            if let boostBlockedReason {
                Text(boostBlockedReason)
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
    }
}

/// The primary heat control for Home and Heat: hold-to-start when idle, Stop/Boost while running.
struct HeatActionArea: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        actions
            // Tell the shell whether this row is on screen (see `AppModel.inlineHeatActionsVisible`).
            // Outside a scroll view this never fires, so the strip simply stays.
            .onScrollVisibilityChange(threshold: 0.6) { visible in model.inlineHeatActionsVisible = visible }
            .onDisappear { model.inlineHeatActionsVisible = false }
    }

    @ViewBuilder private var actions: some View {
        let dev = model.device
        let heat = dev.heat
        if dev.phase.isRunning && dev.phase != .cooldown {
            StopBoostRow(boostBlockedReason: heat.boostBlockReason, onStop: { dev.stopHeat() }, onBoost: { dev.boost() })
        } else if dev.phase == .cooldown {
            VStack(alignment: .leading, spacing: Space.s) {
                // Stop stays reachable through cooldown too (a guard against a stuck heater state).
                TButton("Stop", systemImage: "stop.fill", kind: .secondary, fullWidth: true) { dev.stopHeat() }
                    .accessibilityLabel("Stop heat")
                    .accessibilityIdentifier("action.stop")
                Label("Cooling down. Start unlocks when the cycle ends.", systemImage: "lock.fill")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        } else {
            HoldToStartButton(blockedReason: model.screenshotMode ? nil : heat.startBlockReason) { dev.startHeat() }
        }
    }
}

/// Top-of-screen toast for emergency stops, refusals and cycle notes.
struct HeatToastBanner: View {
    @Environment(\.theme) private var theme
    let toast: HeatStore.Toast
    var onDismiss: () -> Void

    var body: some View {
        let p = theme.palette
        let (icon, tint): (String, Color) = switch toast.kind {
        case .emergency: ("exclamationmark.octagon.fill", p.danger)
        case .warning: ("exclamationmark.triangle.fill", p.warning)
        case .success: ("checkmark.circle.fill", p.success)
        case .info: ("info.circle.fill", p.accentText)
        }
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: icon)
                .font(.title3.weight(theme.symbolWeight))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(toast.title).font(theme.type.headline).foregroundStyle(p.textPrimary)
                Text(toast.message).font(theme.type.callout).foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(p.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(TTapStyle())
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, Space.m)
        .padding(.vertical, Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themedSurface(.card)
        .overlay(RoundedRectangle(cornerRadius: theme.shape.cardRadius).stroke(tint.opacity(0.6), lineWidth: toast.kind == .emergency ? 2 : 0))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("heat.toast")
    }
}

extension View {
    /// Shows `HeatStore.toast` over the screen and mirrors the app's units/haptics into the store.
    func heatToasts(_ model: AppModel) -> some View {
        modifier(HeatToastHost(model: model))
    }
}

private struct HeatToastHost: ViewModifier {
    @Environment(\.theme) private var theme
    let model: AppModel

    func body(content: Content) -> some View {
        let heat = model.device.heat
        content
            .overlay(alignment: .top) {
                if let t = heat.toast {
                    HeatToastBanner(toast: t) { heat.dismissToast() }
                        .padding(.horizontal, theme.space.margin)
                        .padding(.top, Space.xs)
                        .transition(theme.reduceMotion ? AnyTransition.opacity
                                                       : AnyTransition.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(theme.spring, value: heat.toast)
            .onAppear { sync() }
            .onChange(of: model.units) { _, _ in sync() }
            .onChange(of: model.haptics) { _, _ in sync() }
    }

    private func sync() {
        model.device.heat.useCelsius = model.units == .celsius
        model.device.heat.hapticsOn = model.haptics != .off
    }
}

/// Live temperature graph (°F or °C) with the target line and draws shaded.
struct HeatGraph: View {
    @Environment(\.theme) private var theme
    var points: [CyclePoint]
    var targetF: Double?
    var useCelsius: Bool
    var color: Color

    private func v(_ f: Double) -> Double { useCelsius ? Temperature.fToC(f) : f }

    var body: some View {
        let p = theme.palette
        let temps = points.compactMap { pt in pt.tempF.map { GraphPoint(t: pt.t, y: v($0)) } }
        let draws = points.filter { ($0.draw ?? 0) > 0.3 }
        let top = max(v(600), (temps.map(\.y).max() ?? 0) + 10)
        Chart {
            ForEach(draws, id: \.t) { d in
                RuleMark(x: .value("Draw", d.t))
                    .foregroundStyle(p.accent2.opacity(0.22))
                    .lineStyle(StrokeStyle(lineWidth: 4))
            }
            if let targetF {
                RuleMark(y: .value("Target", v(targetF)))
                    .foregroundStyle(p.textSecondary.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            ForEach(temps) { pt in
                LineMark(x: .value("Seconds", pt.t), y: .value("Temperature", pt.y))
                    .foregroundStyle(color)
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        }
        .chartYScale(domain: 0...top)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(p.track)
                AxisValueLabel().foregroundStyle(p.textSecondary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine().foregroundStyle(p.track)
                AxisValueLabel().foregroundStyle(p.textSecondary)
            }
        }
        .frame(height: 170)
        .accessibilityElement()
        .accessibilityLabel("Temperature graph")
        .accessibilityValue(temps.last.map { "Now \(Int($0.y.rounded())) degrees after \(Int($0.t)) seconds" } ?? "No data yet")
    }
}

private struct GraphPoint: Identifiable {
    let t: Double
    let y: Double
    var id: Double { t }
}

/// Draw indicator: a horizontal meter of the normalized draw (0…1), with the puff count.
struct DrawMeter: View {
    @Environment(\.theme) private var theme
    var level: Double
    var puffs: Int
    /// N1 §2.1: no draw value for > 2 s during a cycle.
    var noReading = false

    var body: some View {
        if noReading { NoDrawReading(label: "Draw") } else { meter }
    }

    private var meter: some View {
        let p = theme.palette
        let l = min(max(level, 0), 1)
        return HStack(spacing: Space.m) {
            Image(systemName: l > 0.3 ? "wind" : "wind.circle")
                .foregroundStyle(l > 0.3 ? p.accentText : p.textSecondary)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.track)
                    Capsule().fill(p.accent2).frame(width: max(8, geo.size.width * l))
                }
            }
            .frame(height: 10)
            .animation(.easeOut(duration: 0.2), value: l)
            Text(l > 0.3 ? "Drawing" : "Draw")
                .font(theme.type.caption.weight(.semibold))
                .foregroundStyle(p.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 58, alignment: .leading)
            Text("\(puffs)")
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textPrimary)
                .accessibilityLabel("\(puffs) puffs")
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Draw \(Int(l * 100)) percent, \(puffs) puffs this cycle")
    }
}

/// One recorded cycle in a list.
struct CycleRow: View {
    @Environment(\.theme) private var theme
    var cycle: RecordedCycle
    var useCelsius: Bool

    var body: some View {
        let p = theme.palette
        HStack(spacing: Space.m) {
            Circle().fill(Color(hex: cycle.profile.colorHex ?? 0xFFC46B)).frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Text(cycle.profile.name).font(theme.type.headline).foregroundStyle(p.textPrimary)
                    if cycle.source == .deviceButton {
                        Image(systemName: "hand.point.up.left.fill").font(.caption).foregroundStyle(p.textSecondary)
                            .accessibilityLabel("started on the device")
                    }
                }
                Text(detail).font(theme.type.caption).foregroundStyle(p.textSecondary)
            }
            Spacer(minLength: 0)
            if cycle.counted {
                TBadge("Counted", systemImage: "checkmark", tone: .success)
            } else {
                TBadge("Not counted", systemImage: "minus.circle", tone: .neutral)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(cycle.notCountedText ?? "")
    }

    private var detail: String {
        let peak = useCelsius ? "\(Int(Temperature.fToC(cycle.peakTempF).rounded()))°C" : "\(Int(cycle.peakTempF.rounded()))°F"
        var parts = [cycle.startedAt.formatted(date: .omitted, time: .shortened), "\(Int(cycle.durationS.rounded())) s", "peak \(peak)"]
        if cycle.boostCount > 0 { parts.append("\(cycle.boostCount) boost\(cycle.boostCount == 1 ? "" : "s")") }
        switch cycle.endReason {
        case .emergencyStop: parts.append("emergency stop")
        case .linkLost: parts.append("link lost")
        default: break
        }
        return parts.joined(separator: " · ")
    }
}

/// Reload countdown + multi-dab session timer (§7.3 "timers beyond the device cycle").
struct HeatTimersCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        let p = theme.palette
        let heat = model.device.heat
        let ax = dynamicType.isAccessibilitySize
        // Stack vertically at accessibility sizes so the toggle and stepper don't clip.
        let reloadRow = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
                           : AnyLayout(HStackLayout(spacing: Space.m))
        let sessionRow = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                            : AnyLayout(HStackLayout())
        TCard {
            Text("Timers").font(theme.type.headline).foregroundStyle(p.textPrimary)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let now = HeatStore.timerNow(ctx.date)
                VStack(alignment: .leading, spacing: Space.m) {
                    reloadRow {
                        TGauge(value: heat.reload.progress(at: now), label: "Reload",
                               valueText: heat.reload.remaining(at: now).map { DurationText.clock(Double($0)) } ?? "--",
                               tint: p.accent2, size: 64)
                        VStack(alignment: .leading, spacing: Space.xs) {
                            TToggle("Reload countdown", isOn: Binding(get: { heat.reloadEnabled }, set: { heat.reloadEnabled = $0 }),
                                    accessibilityID: "heat.reloadToggle")
                            TStepper("Between dabs", value: Binding(get: { heat.reloadDurationS }, set: { heat.reloadDurationS = $0 }),
                                     in: ReloadCountdown.allowedRangeS, step: 15) { DurationText.clock($0) }
                                .disabled(!heat.reloadEnabled)
                        }
                    }
                    Rectangle().fill(p.track).frame(height: 1)
                    sessionRow {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("Session").font(theme.type.caption).foregroundStyle(p.textSecondary)
                            Text(heat.multiDab.elapsed(at: now).map(DurationText.clock) ?? "--")
                                .font(theme.type.numerals).foregroundStyle(p.textPrimary)
                        }
                        if !ax { Spacer() }
                        VStack(alignment: ax ? .leading : .trailing, spacing: Space.xs) {
                            Text("\(heat.multiDab.cycles) cycles · \(heat.multiDab.countedDabs) counted")
                                .font(theme.type.caption).foregroundStyle(p.textSecondary)
                            if heat.multiDab.isActive(at: now) {
                                Button("End session") { heat.endMultiDabSession() }
                                    .font(theme.type.callout.weight(.semibold))
                                    .foregroundStyle(p.accentText)
                                    .frame(minHeight: 44)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text("The session ends on its own after 15 minutes without a cycle. Timers never start heat.")
                .font(theme.type.caption).foregroundStyle(p.textSecondary)
        }
    }
}

// MARK: - M5 ramps

/// Ramp status on the Heat tab (§7.5): on/off, which ramp the next cycle on this slot runs, the
/// running ramp with "Stop ramp" (the cycle continues), and the last run ("ramp interrupted" when
/// the link dropped).
struct RampStatusCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let ramps = ProfilesHub.ramps(for: model)
        @Bindable var bindable = ramps
        let celsius = model.units == .celsius
        TCard {
            AdaptiveRow {
                Text("Temperature ramping").font(theme.type.headline).foregroundStyle(p.textPrimary)
                Spacer()
                if ramps.active != nil { TBadge("Running", systemImage: "waveform.path.ecg", tone: .accent) }
            }
            TToggle("Run ramps on cycles", isOn: $bindable.enabled)
            if let a = ramps.active {
                Text(a.profileName).font(theme.type.callout.weight(.semibold)).foregroundStyle(p.textPrimary)
                Text(ProfileFormat.rampSummary(a.curve, celsius: celsius)).font(theme.type.caption).foregroundStyle(p.textSecondary)
                Text(a.status).font(theme.type.caption).foregroundStyle(p.textSecondary)
                TButton("Stop ramp", systemImage: "stop.circle", fullWidth: true) { ramps.cancel() }
                    .accessibilityHint("The cycle keeps running at the device's own target")
            } else if let next = ramps.nextRamp, let r = next.ramp {
                Text("The next cycle on slot \(model.device.activeProfileID + 1) runs \(next.name)'s ramp — started from Terpy or the device button.")
                    .font(theme.type.callout).foregroundStyle(p.textSecondary)
                Text(ProfileFormat.rampSummary(r, celsius: celsius)).font(theme.type.caption).foregroundStyle(p.textSecondary)
            } else {
                Text("Give a profile a ramp, then write it to a slot. Ramps move the running session's target while Terpy is connected; they never start heat or write the slot.")
                    .font(theme.type.callout).foregroundStyle(p.textSecondary)
            }
            if let last = ramps.lastRun, ramps.active == nil {
                Label("Last: \(last.profileName) — \(last.outcome)",
                      systemImage: last.interrupted ? "exclamationmark.triangle.fill" : "clock")
                    .font(theme.type.caption)
                    .foregroundStyle(last.interrupted ? p.warning : p.textSecondary)
            }
        }
    }
}
