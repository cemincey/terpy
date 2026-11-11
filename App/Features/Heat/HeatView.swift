import SwiftUI
import TerpyKit

/// Heat control (§7.3): hold-to-start / Stop / Boost, live telemetry (graph, phase,
/// elapsed/remaining, draw), reload + session timers, and the recorded cycles. Ramps arrive in M5.
struct HeatView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let heat = dev.heat
        let celsius = model.units == .celsius
        TScreen(id: "heat", title: "Heat", subtitle: "Cycle, timers and history") {
            // Live status.
            TCard {
                HStack(spacing: 18) {
                    TGauge(value: dev.progress, label: dev.phase == .preheat ? "Preheat" : "Cycle",
                           valueText: dev.phase.isRunning ? "\(dev.timeRemaining)s" : "--",
                           tint: dev.activeProfile.color, size: 76)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            TBadge(dev.phase.label, systemImage: dev.phase.isRunning ? "flame.fill" : "moon.zzz.fill",
                                   tone: dev.phase.isRunning ? .accent : .neutral)
                            if heat.pendingIntent != nil { ProgressView().controlSize(.small) }
                            if heat.cycle?.source == .deviceButton {
                                TBadge("Device button", systemImage: "hand.point.up.left.fill", tone: .neutral)
                            }
                        }
                        Text("\(temp(dev.heaterF)) now · \(temp(dev.targetF)) target")
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textPrimary)
                        Text(timingLine)
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                if model.deviceAvailable {
                    HeatGraph(points: heat.livePoints.isEmpty ? (heat.lastFinished?.points ?? []) : heat.livePoints,
                              targetF: dev.phase.isRunning ? (heat.liveTargetF ?? dev.targetF) : heat.lastFinished?.targetTempF,
                              useCelsius: celsius, color: dev.activeProfile.color)
                    DrawMeter(level: heat.drawLevel, puffs: heat.liveDrawCount)
                }
            }

            HeatActionArea()

            if dev.isDemo && !model.screenshotMode && model.deviceAvailable {
                TCard {
                    Text("Demo device").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Text("Try the virtual Proxy's own controls: a device-button cycle is recorded like any other.")
                        .font(theme.type.callout).foregroundStyle(p.textSecondary)
                    HStack(spacing: 12) {
                        TButton("Device button", systemImage: "hand.point.up.left.fill", fullWidth: true) { dev.demoPressDeviceButton() }
                        TButton("Take a draw", systemImage: "wind", fullWidth: true) { dev.demoTakeDraw() }
                            .disabled(!dev.phase.isRunning)
                    }
                }
            }

            HeatTimersCard()

            TSectionLabel(text: "Preset")
            TSegmented(dev.profiles.map(\.id),
                       selection: Binding(get: { dev.activeProfileID }, set: { dev.selectProfile($0) })) { id in
                dev.profiles.first { $0.id == id }?.name ?? ""
            }
            if dev.phase.isRunning {
                Text("Stop the cycle to switch presets.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }

            TCard {
                TSlider("Temperature", value: Binding(get: { dev.targetF }, set: { dev.setActiveProfileTemp($0) }),
                        in: DeviceStore.tempRangeF, step: 5) { temp($0) }
                TSlider("Time", value: Binding(
                    get: { Double(dev.activeProfile.seconds) },
                    set: { dev.setActiveProfileSeconds($0) }), in: 15...120, step: 5) { "\(Int($0)) s" }
            }
            .disabled(!dev.canEditProfiles)
            if model.deviceAvailable && !dev.isDemo {
                Text("Editing profiles on the device arrives with profile sync (M5). Demo mode lets you try it.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }

            TSectionLabel(text: "Recent cycles")
            TCard {
                let recent = Array(dev.sessions.recent.prefix(6))
                if recent.isEmpty {
                    Text("Every cycle lands here, whether it starts in Terpy or on the device. Cycles under 20 s or 450 °F are logged but not counted.")
                        .font(theme.type.callout).foregroundStyle(p.textSecondary)
                } else {
                    ForEach(recent) { c in CycleRow(cycle: c, useCelsius: celsius) }
                }
                if let err = dev.sessions.lastError {
                    Text(err).font(theme.type.caption).foregroundStyle(p.warning)
                }
            }

            TCard {
                HStack {
                    Text("Temperature ramping")
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                    Spacer()
                    TBadge("M5", systemImage: "clock", tone: .neutral)
                }
                Text("Step the temperature through a session from a curve you draw. Arrives with profiles and presets.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
            }
        }
        .heatToasts(model)
    }

    private var timingLine: String {
        let dev = model.device
        let heat = dev.heat
        var parts: [String] = []
        if let e = heat.elapsedS { parts.append("Elapsed \(DurationText.clock(e))") }
        if dev.phase == .active || dev.phase == .ready { parts.append("\(dev.timeRemaining)s left") }
        parts.append("Boosts \(dev.boostCount)")
        return parts.joined(separator: " · ")
    }

    private func temp(_ f: Double) -> String {
        model.units == .celsius ? "\(Int(((f - 32) * 5 / 9).rounded()))°C" : "\(Int(f.rounded()))°F"
    }
}
