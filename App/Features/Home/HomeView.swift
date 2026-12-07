import SwiftUI
import TerpyKit

/// Dab (V3 V2): two states, one job. While a cycle runs the instrument (`DabLiveView`) owns the
/// screen; otherwise the quiet Prep screen does. Same tab, no tab switch.
struct HomeView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    private var live: Bool { model.device.phase.isRunning }

    var body: some View {
        Group {
            if live {
                DabLiveView()
                    .transition(theme.featureTransition(.opacity))
            } else {
                DabPrepView()
                    .transition(theme.featureTransition(.opacity))
            }
        }
        .animation(theme.spring, value: live)
        .slotReviewSheet(ProfilesHub.flow(for: model))
        .task { ProfilesHub.start(model) }
    }
}

/// Slim status line: device, connection, battery and the gear. One line at default type.
struct StatusRail: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let dev = model.device
        HStack(spacing: Space.s) {
            Text(model.deviceAvailable ? dev.deviceName : "Terpy")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
                .accessibilityHidden(true)
            Text(statusText)
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
                .lineLimit(1)
            Spacer(minLength: Space.s)
            if model.deviceAvailable {
                BatteryPill(level: dev.battery, charging: dev.isCharging, dabsLeft: dev.dabsLeftEstimate)
            }
            SettingsGearButton()
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
    }

    private var dotColor: Color {
        let p = theme.palette
        if model.deviceAvailable { return p.success }
        if model.device.link == .keyMissing { return p.warning }
        return p.textSecondary
    }

    private var statusText: String {
        let dev = model.device
        if model.deviceAvailable { return model.demoMode ? "Demo" : "Connected" }
        if dev.link == .keyMissing { return "Key missing" }
        if dev.link == .none { return "Not connected" }
        return dev.link.label
    }
}

/// Battery + remaining-dab estimate. Compact enough for the slim status line.
struct BatteryPill: View {
    @Environment(\.theme) private var theme
    var level: Double
    var charging: Bool
    /// R8: "~9 dabs" from the owner's own battery-per-cycle history; nil when unknown.
    var dabsLeft: Int? = nil

    var body: some View {
        let p = theme.palette
        let pct = Int((level * 100).rounded())
        let symbol = charging ? "battery.100percent.bolt"
            : (level > 0.6 ? "battery.75percent" : (level > 0.3 ? "battery.50percent" : "battery.25percent"))
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
                .font(theme.type.body.weight(theme.symbolWeight))
                .foregroundStyle(level < 0.2 ? (theme.surface == .plate ? p.warning : p.danger) : p.textPrimary)
            Text("\(pct)%")
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textPrimary)
        }
        .fixedSize()
        .padding(.horizontal, Space.m)
        .frame(minHeight: 32)
        .themedSurface(.capsule, stickerShadow: p.accent2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(pct) percent\(charging ? ", charging" : "")\(dabsLeft.map { ", enough for about \($0) more dabs" } ?? "")")
    }
}

/// Contextual strip for the states the owner must not miss: a pending write, a device-button cycle,
/// a lost link or a timing disagreement. One strip, never a card in the scroll.
struct DabContextStrip: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let heat = dev.heat
        let deviceButton = heat.cycle?.source == .deviceButton
        if heat.pendingIntent != nil || deviceButton || dev.linkLostWhileHeating || dev.deviceRemainingDifference != nil {
            VStack(alignment: .leading, spacing: Space.s) {
                if heat.pendingIntent != nil {
                    HStack(spacing: Space.s) {
                        TLoader(small: true)
                        Text("Sending to the device…")
                            .font(theme.type.callout)
                            .foregroundStyle(p.textPrimary)
                    }
                }
                if deviceButton {
                    Label("Started on the device", systemImage: "hand.point.up.left.fill")
                        .font(theme.type.caption.weight(.semibold))
                        .foregroundStyle(p.textSecondary)
                }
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Space.s)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("dab.context")
        }
    }
}
