import SwiftUI
import TerpyKit

/// Dab Live (V3 V2): the instrument. A smaller dial, the largest timer, the full-width graph and
/// draw meter, a contextual briefing, and pinned Stop + Boost. Same tab as Prep.
struct DabLiveView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var showTimers = false

    var body: some View {
        let dev = model.device
        TScreen(id: "home", mode: .laboratory) {
            StatusRail()
            DabContextStrip()
            DabLiveBriefingLine()
            liveHero(dev)
            telemetry(dev)
            sessionLine(dev)
            if dev.heat.reloadEnabled || dev.heat.multiDab.cycles > 0 {
                timersRow
            }
        }
        // The dock lifts itself above the tab bar, so the scroll margin for the bar is not added twice.
        .environment(\.tabBarClearance, 0)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DabLiveDock()
        }
        .onAppear { model.inlineHeatActionsVisible = true }
        .onDisappear { model.inlineHeatActionsVisible = false }
        .tSheet(isPresented: $showTimers, title: "Timers & reload", scrolls: true) {
            HeatTimersCard()
        }
    }

    /// The dial shrinks; the timer becomes the biggest number on the screen.
    @ViewBuilder private func liveHero(_ dev: DeviceStore) -> some View {
        let ax = dynamicType.isAccessibilitySize
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
                        : AnyLayout(HStackLayout(alignment: .center, spacing: Space.l))
        let adjust: ((Double) -> Void)? = dev.canEditProfiles ? { dev.setActiveProfileTemp($0) } : nil
        layout {
            TDial(
                heaterF: model.deviceAvailable ? dev.heaterF : 0,
                targetF: dev.targetF,
                phase: model.deviceAvailable ? dev.phase : .idle,
                progress: dev.progress,
                timeRemaining: dev.timeRemaining,
                boostCount: dev.boostCount,
                profileColor: dev.activeProfile.color,
                useCelsius: model.units == .celsius,
                heaterKnown: model.deviceAvailable,
                animated: !model.screenshotMode,
                diameter: ax ? 220 : 190,
                showsTimer: false,   // the countdown is the big number beside the dial
                onAdjust: adjust,
                onLongPress: nil
            )
            // R15: the same halo, scaled to the live dial.
            .background {
                SessionAura(mood: SessionMood.read(phase: model.deviceAvailable ? dev.phase : .idle,
                                                   draw: dev.heat.drawLevel,
                                                   drawing: dev.heat.isDrawing),
                            draw: dev.heat.drawLevel,
                            diameter: ax ? 220 : 190,
                            animated: !model.screenshotMode)
            }
            .environment(\.theme, theme.cappingDynamicType(at: .xLarge))

            VStack(alignment: .leading, spacing: Space.xs) {
                SectionLabel(text: dev.phase.label)
                NumberDisplay(value: CycleStrip.clock(dev.timeRemaining), hero: true)
                Text("\(CycleRecapCard.temp(dev.targetF, celsius: model.units == .celsius)) · \(dev.activeProfile.name)")
                    .font(theme.type.callout)
                    .foregroundStyle(theme.palette.textSecondary)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Full-bleed graph + draw meter. The meter is unchanged from v2.4.4 (pulls, hit time, paused).
    @ViewBuilder private func telemetry(_ dev: DeviceStore) -> some View {
        if model.deviceAvailable {
            let heat = dev.heat
            VStack(alignment: .leading, spacing: Space.m) {
                HeatGraph(points: heat.livePoints.isEmpty ? (heat.lastFinished?.points ?? []) : heat.livePoints,
                          targetF: heat.liveTargetF ?? dev.targetF,
                          useCelsius: model.units == .celsius,
                          color: dev.activeProfile.color)
                    .padding(.horizontal, -theme.space.margin) // space-ok: full-bleed instrument graph
                DrawMeter(level: heat.drawLevel, puffs: heat.liveDrawCount, seconds: heat.drawSeconds,
                          noReading: dev.drawReadingMissing, flat: dev.drawHealthFlat)
            }
            .accessibilityIdentifier("home.liveTelemetry")
        }
    }

    /// One sitting, not one cycle: only while a multi-dab session is genuinely under way.
    @ViewBuilder private func sessionLine(_ dev: DeviceStore) -> some View {
        let heat = dev.heat
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let now = HeatStore.timerNow(ctx.date)
            if heat.multiDab.isActive(at: now) && (heat.multiDab.cycles >= 2 || heat.reload.isRunning(at: now)) {
                HStack(spacing: Space.s) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Session · \(heat.multiDab.cycles) \(heat.multiDab.cycles == 1 ? "cycle" : "cycles")")
                            .font(theme.type.callout.weight(.semibold))
                            .foregroundStyle(theme.palette.textPrimary)
                        if let left = heat.reload.remaining(at: now) {
                            Text("Next dab in \(CycleRecap.clock(Double(left)))")
                                .font(theme.type.caption)
                                .foregroundStyle(theme.palette.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Button("End session") { heat.endMultiDabSession() }
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(theme.palette.accentText)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("home.endSession")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
            }
        }
    }

    private var timersRow: some View {
        Button { showTimers = true } label: {
            HStack(spacing: Space.s) {
                Image(systemName: "timer")
                    .foregroundStyle(theme.palette.accentText)
                    .accessibilityHidden(true)
                Text("Timers & reload")
                    .font(theme.type.callout.weight(.semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(theme.palette.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(TTapStyle())
        .accessibilityIdentifier("home.timers")
    }
}

/// While a cycle runs: what it is holding at, a calm heat-up estimate from the owner's own cycles,
/// and one line of advice. A strip, never a card, and never over Stop.
struct DabLiveBriefingLine: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        if dev.phase.isRunning, dev.phase != .cooldown, model.deviceAvailable {
            let celsius = model.units == .celsius
            let target = dev.targetF
            let typical = HeatUpEstimate.typicalReadySeconds(targetF: Double(dev.activeProfile.tempF),
                                                             cycles: dev.sessions.recent)
            let elapsed = dev.heat.cycle?.elapsedS ?? 0
            let eta: Int? = {
                guard dev.phase == .preheat, let typical else { return nil }
                return max(0, Int((typical - elapsed).rounded()))
            }()
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text(eta.map { $0 > 0 ? "Ready in ~\($0) s" : "Ready" } ?? "Heating")
                        .font(theme.type.headline)
                        .foregroundStyle(theme.palette.textPrimary)
                    Spacer(minLength: 0)
                    Text("\(CycleRecapCard.temp(target, celsius: celsius)) · \(dev.timeRemaining) s")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
                }
                if let advice = dev.heat.recap?.advice {
                    Text(AdviceText.tip(advice))
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if dev.phase == .preheat {
                    Text("Wait for Ready, then draw — early pulls run cooler.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Space.s)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Pinned instrument dock: the live ± steppers (R16) over Stop + Boost, or Stop through cooldown.
/// The shell's cycle strip hides while this is on screen, so Stop is never shown twice.
struct DabLiveDock: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.tabBarHeight) private var tabBarHeight

    var body: some View {
        let dev = model.device
        let heat = dev.heat
        VStack(spacing: Space.s) {
            if dev.phase.isRunning && dev.phase != .cooldown {
                LiveNudgeRow()
                StopBoostRow(boostBlockedReason: heat.boostBlockReason,
                             onStop: { dev.stopHeat(source: .userCard) },
                             onBoost: { dev.boost() })
            } else {
                TButton("Stop", systemImage: "stop.fill",
                        kind: theme.surface == .plate ? .destructive : .secondary, fullWidth: true) {
                    dev.stopHeat(source: .userCard)
                }
                .accessibilityLabel("Stop heat")
                .accessibilityIdentifier("action.stop")
                Label("Cooling down. Start unlocks when the cycle ends.", systemImage: "lock.fill")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
        .padding(.horizontal, theme.space.margin)
        .padding(.vertical, Space.s)
        .frame(maxWidth: .infinity)
        .background {
            Rectangle()
                .fill(theme.palette.background.opacity(0.94))
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(theme.palette.stroke)
                        .frame(height: max(theme.shape.hairline, 1)) // space-ok: hairline rule
                }
        }
        // Lifted above the tab bar (not painted under it): the bar's glass must not sit over Stop and
        // Boost, which showed through it as a red smear. The solid band covers the dock only.
        .padding(.bottom, tabBarHeight)
        .accessibilityElement(children: .contain)
    }
}
