import SwiftUI
import TerpyKit

/// Heat control (a hidden route in R10): hold-to-start / Stop / Boost, live telemetry (graph, phase,
/// elapsed/remaining, draw), reload + session timers and the recorded cycles. Ramps are in Studio.
/// The visible Dab tab carries the same live graph and details, so this screen remains for deep
/// links and the screenshot harness, not for everyday use.
struct HeatView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var editSlot = false

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let heat = dev.heat
        let celsius = model.units == .celsius
        let ax = dynamicType.isAccessibilitySize
        // At accessibility sizes, side-by-side rows stack so nothing clips (§8.1).
        let statusRow = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
                           : AnyLayout(HStackLayout(spacing: Space.l))
        let badgeRow = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                          : AnyLayout(HStackLayout(spacing: Space.xs))
        let available = model.deviceAvailable
        TScreen(id: "heat", title: "Live", subtitle: "This cycle, timers and history", showsGear: true, mode: .laboratory) {
            // Live status.
            TCard {
                statusRow {
                    TGauge(value: dev.progress, label: dev.phase == .preheat ? "Preheat" : "Cycle",
                           valueText: dev.phase.isRunning ? "\(dev.timeRemaining)s" : "--",
                           tint: dev.activeProfile.color, size: 76)
                    VStack(alignment: .leading, spacing: Space.s) {
                        badgeRow {
                            TBadge(dev.phase.label, systemImage: dev.phase.isRunning ? "flame.fill" : "moon.zzz.fill",
                                   tone: dev.phase.isRunning ? .accent : .neutral)
                            if !available && !dev.isDemo {
                                TBadge("Not connected", systemImage: "antenna.radiowaves.left.and.right.slash", tone: .warning)
                            } else if dev.isDemo && !model.screenshotMode {
                                TBadge("Demo", systemImage: "play.circle", tone: .neutral)
                            }
                            if heat.pendingIntent != nil { TLoader(small: true).accessibilityLabel("Sending to the device") }
                            if heat.cycle?.source == .deviceButton {
                                TBadge("Device button", systemImage: "hand.point.up.left.fill", tone: .neutral)
                            }
                        }
                        Text(available ? "\(temp(dev.heaterF)) now · \(temp(dev.targetF)) target" : "-- now · -- target")
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(timingLine)
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                        if dev.linkLostWhileHeating {
                            Label("Link lost, device may still be heating", systemImage: "antenna.radiowaves.left.and.right.slash")
                                .font(theme.type.caption)
                                .foregroundStyle(p.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let d = dev.deviceRemainingDifference {
                            Text("Device says \(d)s left. \(TimingDisagreement.explanation)")
                                .font(theme.type.caption)
                                .foregroundStyle(p.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !ax { Spacer(minLength: 0) }
                }
                if !available {
                    OfflineActions(message: "Heat controls need your Proxy, or Demo mode.")
                }
                if model.deviceAvailable {
                    HeatGraph(points: heat.livePoints.isEmpty ? (heat.lastFinished?.points ?? []) : heat.livePoints,
                              targetF: dev.phase.isRunning ? (heat.liveTargetF ?? dev.targetF) : heat.lastFinished?.targetTempF,
                              useCelsius: celsius, color: dev.activeProfile.color)
                    DrawMeter(level: heat.drawLevel, puffs: heat.liveDrawCount, seconds: heat.drawSeconds,
                              noReading: model.device.drawReadingMissing,
                              flat: model.device.drawHealthFlat, paused: heat.drawSensorPaused)
                }
            }

            HeatActionArea()

            // N3 cycle recap: inline under the controls, so it never covers Stop or the readout.
            CycleRecapSlot(live: heat.recap, running: dev.phase.isRunning, useCelsius: celsius) { heat.dismissRecap() }

            if dev.isDemo && !model.screenshotMode && model.deviceAvailable {
                TCard {
                    Text("Demo device").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Text("Try the virtual Proxy's own controls: a device-button cycle is recorded like any other.")
                        .font(theme.type.callout).foregroundStyle(p.textSecondary)
                    AdaptiveRow {
                        TButton("Device button", systemImage: "hand.point.up.left.fill", fullWidth: true) { dev.demoPressDeviceButton() }
                        TButton("Take a draw", systemImage: "wind", fullWidth: true) { dev.demoTakeDraw() }
                            .disabled(!dev.phase.isRunning)
                    }
                }
            }

            HeatTimersCard()

            TSectionLabel(text: "Preset")
            TSegmented(dev.profiles.map(\.id),
                       selection: Binding(get: { dev.activeProfileID }, set: { dev.selectProfile($0) }),
                       groupLabel: "Preset") { id in
                dev.profiles.first { $0.id == id }?.name ?? ""
            }
            .disabled(!available || dev.phase.isRunning)
            if dev.phase.isRunning {
                DisabledReason("Stop the cycle to switch presets.")
            } else if !available {
                DisabledReason("Presets can't be switched while Terpy isn't connected. Connect, or use Demo mode.")
            }

            AdaptiveRow {
                TButton("Edit slot", systemImage: "slider.horizontal.3", fullWidth: true) { editSlot = true }
                    .disabled(!available || dev.phase.isRunning)
                NavigationLink { ProfilesView() } label: {
                    Label("Profiles", systemImage: "books.vertical")
                        .lineLimit(ax ? 3 : 1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TButtonStyle(kind: .secondary))
            }
            if !available {
                DisabledReason("Edit slot needs a connected device.")
            } else if dev.phase.isRunning {
                DisabledReason("Edit slot is unavailable while a cycle runs.")
            }

            // Ramps live on their own tab now (v2 R2). Heat keeps one line when one is armed or running.
            if ProfilesHub.ramps(for: model).active != nil || ProfilesHub.ramps(for: model).nextRamp != nil {
                TCard(compact: true) { RampHintLine() }
            }

            TSectionLabel(text: "Recent cycles")
            TCard {
                let recent = Array(dev.sessions.recent.prefix(6))
                if recent.isEmpty {
                    Text("Every cycle lands here, whether it starts in Terpy or on the device. Cycles under 20 s or 450 °F are logged but not counted.")
                        .font(theme.type.callout).foregroundStyle(p.textSecondary)
                    .environment(\.screenMode, .ritual)
                } else {
                    ForEach(recent) { c in CycleRow(cycle: c, useCelsius: celsius) }
                }
                if let err = dev.sessions.lastError {
                    TNote(err, tone: .warning)
                }
            }
            .environment(\.screenMode, dev.sessions.recent.isEmpty ? .ritual : .laboratory)

        }
        .animation(theme.spring, value: heat.recap)
        .tSheet(isPresented: $editSlot, title: "Edit \(dev.activeProfile.name)", scrolls: true) {
            SlotQuickEditView { editSlot = false }
        }
        .slotReviewSheet(ProfilesHub.flow(for: model))
        .task { ProfilesHub.start(model) }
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
