import SwiftUI

/// Heat control (§7.3) — composed shell for M2; real device control lands in M4, ramps in M5.
struct HeatView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let demo = model.demo
        TScreen(id: "heat", title: "Heat", subtitle: "Cycle, timer and presets") {
            TCard {
                HStack(spacing: 18) {
                    TGauge(value: demo.progress, label: "Cycle",
                           valueText: demo.phase.isRunning ? "\(demo.timeRemaining)s" : "--",
                           tint: demo.activeProfile.color, size: 76)
                    VStack(alignment: .leading, spacing: 8) {
                        TBadge(demo.phase.label, systemImage: demo.phase.isRunning ? "flame.fill" : "moon.zzz.fill",
                               tone: demo.phase.isRunning ? .accent : .neutral)
                        Text("\(temp(demo.heaterF)) now · \(temp(demo.targetF)) target")
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textPrimary)
                        Text("Boosts this cycle: \(demo.boostCount)")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
            }

            TSectionLabel(text: "Preset")
            TSegmented(demo.profiles.map(\.id),
                       selection: Binding(get: { demo.activeProfileID }, set: { demo.selectProfile($0) })) { id in
                demo.profiles.first { $0.id == id }?.name ?? ""
            }
            if demo.phase.isRunning {
                Text("Stop the cycle to switch presets.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }

            TCard {
                TSlider("Temperature", value: Binding(get: { demo.targetF }, set: { demo.targetF = $0 }),
                        in: DemoDeviceSource.tempRangeF, step: 5) { temp($0) }
                TSlider("Time", value: Binding(
                    get: { Double(demo.activeProfile.seconds) },
                    set: { v in
                        if let i = demo.profiles.firstIndex(where: { $0.id == demo.activeProfileID }) {
                            demo.profiles[i].seconds = Int(v)
                        }
                    }), in: 15...120, step: 5) { "\(Int($0)) s" }
            }
            .disabled(demo.phase.isRunning || !model.deviceAvailable)

            HStack(spacing: 12) {
                if demo.phase.isRunning && demo.phase != .cooldown {
                    TButton("Stop", systemImage: "stop.fill", kind: .destructive, fullWidth: true) { demo.stopHeat() }
                    TButton("Boost", systemImage: "bolt.fill") { demo.boost() }
                } else {
                    TButton("Start heat", systemImage: "flame.fill", kind: .primary, fullWidth: true) {
                        demo.startHeat()
                    }
                    .disabled(!model.deviceAvailable || demo.phase == .cooldown)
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
