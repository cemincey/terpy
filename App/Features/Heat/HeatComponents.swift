import Charts
import SwiftUI
import TerpyKit

// M4 heat-control pieces shared by Home and Heat: hold-to-start, Stop/Boost row, toast banner,
// live temperature graph, draw meter, timers card and recorded-cycle rows.

/// Start that arms only after a ~700 ms hold (§7.3). A quick tap explains instead of starting.
/// VoiceOver: the default action starts (an explicit, deliberate gesture — §12.1).
struct HoldToStartButton: View {
    @Environment(\.theme) private var theme
    var title: String = "Hold to start"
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
                    Text(holding ? "Keep holding…" : title).lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(TButtonStyle(kind: .primary))
            .overlay(alignment: .leading) {
                if theme.surface == .plate {
                    // A separate, non-interactive ledger below the label: never cover the Start text.
                    TMeter(fraction: Double(fill), height: 6, fill: p.accent,
                           track: p.track, emptyShowsMin: false)
                        .background(p.background)
                        .padding(.horizontal, Space.m)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, Space.xs)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                } else {
                    GeometryReader { geo in
                        theme.featureCapsule
                            .fill(p.onAccent.opacity(0.28))
                            .frame(width: geo.size.width * fill)
                    }
                    .clipShape(theme.featureCapsule)
                    .allowsHitTesting(false)
                }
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
                if theme.surface == .plate {
                    fill = 0
                } else if now && enabled {
                    withAnimation(.linear(duration: HeatControlRules.holdToStartS)) { fill = 1 }
                } else {
                    withAnimation(theme.motion.ease(0.15)) { fill = 0 }
                }
            }
            .task(id: holding) {
                // Presentation only. The original LongPressGesture remains the sole start gate.
                // Cancelling/releasing cancels this task; elapsed time never invokes onStart.
                // R10: the four hold detents are now the planner's, so the commit feels the same
                // as every other confirmation in the app.
                guard holding, enabled else { return }
                let began = Date()
                var lastStep = 0
                while !Task.isCancelled && holding {
                    let p = min(max(Date().timeIntervalSince(began) / HeatControlRules.holdToStartS, 0), 1)
                    if theme.surface == .plate, !theme.reduceMotion { fill = CGFloat(p) }
                    let step = Int((p * Double(FeedbackPlanner.holdDetents)).rounded(.up))
                    if step > lastStep {
                        lastStep = step
                        FeedbackCenter.send(.holdProgress(p), theme: theme)
                    }
                    do { try await Task.sleep(for: .milliseconds(60)) } catch { return }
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
    var startTitle: String = "Hold to start"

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
        VStack(alignment: .leading, spacing: Space.s) {
            if dev.phase.isRunning && dev.phase != .cooldown {
                StopBoostRow(boostBlockedReason: heat.boostBlockReason, onStop: { dev.stopHeat(source: .userCard) }, onBoost: { dev.boost() })
            } else if dev.phase == .cooldown {
                VStack(alignment: .leading, spacing: Space.s) {
                    // Stop stays reachable through cooldown too (a guard against a stuck heater state).
                    TButton("Stop", systemImage: "stop.fill", kind: theme.surface == .plate ? .destructive : .secondary, fullWidth: true) { dev.stopHeat(source: .userCard) }
                        .accessibilityLabel("Stop heat")
                        .accessibilityIdentifier("action.stop")
                    Label("Cooling down. Start unlocks when the cycle ends.", systemImage: "lock.fill")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            } else {
                HoldToStartButton(title: startTitle, blockedReason: model.screenshotMode ? nil : heat.startBlockReason) { dev.startHeat() }
            }
            HeatLimitsInline()
        }
    }
}

/// R14: the never-exceed / warn caps are one rule for the whole app, but every screen that starts
/// or boosts heat can read and change them right here. No detour to Settings, and no silent clamp.
struct HeatLimitsInline: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var expanded = false

    var body: some View {
        let settings = M8Hub.settings(model)
        let unit = model.units
        let profileF = Double(model.device.activeProfile.tempF)
        VStack(alignment: .leading, spacing: Space.s) {
            Button {
                withAnimation(theme.motion.ease(0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: "gauge.with.dots.needle.67percent")
                        .foregroundStyle(theme.palette.textSecondary)
                        .accessibilityHidden(true)
                    Text("Caps · never exceed \(M8Format.temp(settings.neverExceedF, unit))")
                        .font(theme.type.caption.weight(.semibold))
                        .foregroundStyle(theme.palette.textSecondary)
                    Spacer(minLength: 0)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(theme.type.caption.weight(.bold))
                        .foregroundStyle(theme.palette.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("heat.capsInline")
            .accessibilityHint("Adjust the heat caps without leaving this screen")
            if profileF > settings.neverExceedF {
                Text("\(model.device.activeProfile.name) is \(M8Format.temp(profileF, unit)); this cap starts it at \(M8Format.temp(settings.neverExceedF, unit)).")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if expanded {
                TSlider("Warn above", value: Binding(get: { settings.warnAboveF },
                                                     set: { settings.setCaps(warn: $0, never: settings.neverExceedF) }),
                        in: SettingsStore.capRange, step: 5) { M8Format.temp($0, unit) }
                TSlider("Never exceed", value: Binding(get: { settings.neverExceedF },
                                                       set: { settings.setCaps(warn: min(settings.warnAboveF, $0), never: $0) }),
                        in: SettingsStore.capRange, step: 5) { M8Format.temp($0, unit) }
                SettingsNote("One cap for every screen; \(M8Format.temp(590, unit)) is the ceiling.")
            }
        }
    }
}

/// R14: the chamber pearl size is calibrated on the meter that shows the reading, so a rattle can
/// be fixed without visiting Settings. One value app-wide.
struct PearlMenu: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = M8Hub.settings(model)
        Menu {
            ForEach(TerpPearlSize.allCases, id: \.self) { size in
                Button {
                    settings.terpPearls = size
                    FeedbackCenter.send(.touchDown, theme: theme)
                } label: {
                    if size == settings.terpPearls {
                        Label(size.label, systemImage: "checkmark")
                    } else {
                        Text(size.label)
                    }
                }
            }
        } label: {
            Image(systemName: "circle.grid.3x3.fill")
                .font(theme.type.caption.weight(.bold))
                .foregroundStyle(theme.palette.textSecondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Terp pearls")
        .accessibilityValue(settings.terpPearls.label)
        .accessibilityHint("Calibrates the draw reading for the pearl in the chamber")
        .accessibilityIdentifier("draw.pearls")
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
                .font(theme.type.headline.weight(theme.symbolWeight))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(toast.title).font(theme.type.headline).foregroundStyle(p.textPrimary)
                Text(toast.message).font(theme.type.callout).foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button(action: onDismiss) {
                Image(systemName: "xmark").font(theme.type.caption.weight(.bold)).foregroundStyle(p.textSecondary)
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
                        .transition(theme.featureTransition(.move(edge: .top).combined(with: .opacity)))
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
        let draws = points.filter { ($0.draw ?? 0) >= PullThresholds.markLevel }
        let top = max(v(600), (temps.map(\.y).max() ?? 0) + 10)
        let graphInk: Color = switch theme.heatFill {
        case .gradient: color
        case .dither: p.accent
        }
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
                    .foregroundStyle(graphInk)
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
    /// Live hit time while a pull is in progress.
    var seconds: Double = 0
    /// N1 2.1: no draw value for > 2 s during a cycle.
    var noReading = false
    /// R6 F2: values arrive but never move during the cycle.
    var flat = false

    var body: some View {
        if noReading { NoDrawReading(label: "Draw") }
        else if flat {
            NoDrawReading(label: "Draw", title: "Draw sensor looks flat",
                          detail: "The value isn't changing. Pull firmly, or see Sensor check.")
        } else { meter }
    }

    private var meter: some View {
        let p = theme.palette
        let l = min(max(level, 0), 1)
        let pulling = l >= PullThresholds.markLevel || seconds > 0
        let label = seconds > 0 ? String(format: "Hit %.1f s", seconds) : (pulling ? "Drawing" : "Draw")
        return HStack(spacing: Space.s) {
            HStack(spacing: Space.m) {
                Image(systemName: pulling ? "wind" : "wind.circle")
                    .foregroundStyle(pulling ? p.accentText : p.textSecondary)
                TMeter(fraction: l, height: 10, fill: p.accent2, minFill: 8)
                    .animation(theme.motion.track, value: l)
                Text(label)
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
            .accessibilityLabel("Draw \(Int(l * 100)) percent, \(seconds > 0 ? String(format: "hit %.1f seconds, ", seconds) : "")\(puffs) puffs this cycle")
            Spacer(minLength: 0)
            PearlMenu()
        }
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
            theme.featureCapsule.fill(Color(hex: cycle.profile.colorHex ?? 0xFFC46B))
                .frame(width: 12, height: 12)
                .overlay(theme.featureCapsule.stroke(theme.surface == .plate ? p.textSecondary : .clear, lineWidth: 1))
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Text(cycle.profile.name).font(theme.type.headline).foregroundStyle(p.textPrimary)
                    if cycle.source == .deviceButton {
                        Image(systemName: "hand.point.up.left.fill").font(theme.type.caption).foregroundStyle(p.textSecondary)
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
                            Text("Session · at temperature").font(theme.type.caption).foregroundStyle(p.textSecondary)
                            Text(heat.multiDab.holdElapsed(at: now).map(DurationText.clock) ?? "--")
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
