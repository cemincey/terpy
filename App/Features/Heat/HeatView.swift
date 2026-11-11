import SwiftUI

/// Heat control (§7.3) — composed shell for M2; real device control lands in M4, ramps in M5.
struct HeatView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let dev = model.device
        TScreen(id: "heat", title: "Heat", subtitle: "Cycle, timer and presets") {
            TCard {
                HStack(spacing: 18) {
                    TGauge(value: dev.progress, label: "Cycle",
                           valueText: dev.phase.isRunning ? "\(dev.timeRemaining)s" : "--",
                           tint: dev.activeProfile.color, size: 76)
                    VStack(alignment: .leading, spacing: 8) {
                        TBadge(dev.phase.label, systemImage: dev.phase.isRunning ? "flame.fill" : "moon.zzz.fill",
                               tone: dev.phase.isRunning ? .accent : .neutral)
                        Text("\(temp(dev.heaterF)) now · \(temp(dev.targetF)) target")
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textPrimary)
                        Text("Boosts this cycle: \(dev.boostCount)")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
            }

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

            HStack(spacing: 12) {
                if dev.phase.isRunning && dev.phase != .cooldown {
                    TButton("Stop", systemImage: "stop.fill", kind: .destructive, fullWidth: true) { dev.stopHeat() }
                    TButton("Boost", systemImage: "bolt.fill") { dev.boost() }
                } else {
                    TButton("Start heat", systemImage: "flame.fill", kind: .primary, fullWidth: true) {
                        dev.startHeat()
                    }
                    .disabled(!model.deviceAvailable || dev.phase == .cooldown)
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
    }

    private func temp(_ f: Double) -> String {
        model.units == .celsius ? "\(Int(((f - 32) * 5 / 9).rounded()))°C" : "\(Int(f.rounded()))°F"
    }
}
