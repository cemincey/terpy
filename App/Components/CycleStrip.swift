import SwiftUI

/// The live-cycle strip (v2 R1 A1): while a cycle runs it sits directly above the tab bar on every
/// tab, so Stop is one tap away wherever the owner is. Hidden when idle. Stop is the full-height
/// right-hand control; during cooldown it stays reachable but quieter (same rule as `HeatActionArea`).
/// It only calls `DeviceStore.stopHeat()`; it never starts or extends heat.
struct CycleStrip: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        // Dab Live carries its own Stop in the dock, so the strip stays out of its way there (also
        // covers the frame between the Prep and Live screens, where the inline flag lags a beat).
        let dabLiveOwnsStop = model.selectedTab == .home && !model.showSettings
        if dev.phase.isRunning && !model.inlineHeatActionsVisible && !dabLiveOwnsStop {
            let p = theme.palette
            let cooling = dev.phase == .cooldown
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 0) {
                    Text((dev.phase.label + (ProfilesHub.ramps(for: model).active != nil ? " · Ramp" : "")).uppercased())
                        .font(theme.type.caption.weight(.semibold))
                        .tracking(1.2)
                        .foregroundStyle(p.textSecondary)
                        .lineLimit(1)
                    HStack(spacing: Space.s) {
                        Text(model.deviceAvailable ? Self.degrees(dev.heaterF, celsius: model.units == .celsius) : "--")
                            .font(theme.type.numerals)
                            .foregroundStyle(p.textPrimary)
                        if !cooling {
                            Text(Self.clock(dev.timeRemaining))
                                .font(theme.type.numeralsSmall)
                                .foregroundStyle(p.accentText)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Heat cycle")
                .accessibilityValue(Self.spoken(dev, celsius: model.units == .celsius, available: model.deviceAvailable))
                Spacer(minLength: 0)
                TButton("Stop", systemImage: "stop.fill", kind: cooling && theme.plate == nil ? .secondary : .destructive) { dev.stopHeat(source: .strip) }
                    .accessibilityLabel("Stop heat")
                    .accessibilityIdentifier("strip.stop")
            }
            .padding(.leading, Space.l)
            .padding(.trailing, Space.s)
            .padding(.vertical, Space.s)
            .frame(maxWidth: .infinity)
            // Solid backing under the glass: screenshots showed scrolled content showing through and
            // fighting the readout and Stop. The strip must read at a glance.
            .background(
                RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous)
                    .fill(p.background.opacity(0.9))
            )
            .themedSurface(.card)
            .padding(.horizontal, Space.m)   // same inset as the tab bar below it
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("cycleStrip")
            .transition(theme.plate != nil ? theme.revealTransition : (theme.reduceMotion ? AnyTransition.opacity
                                           : AnyTransition.move(edge: .bottom).combined(with: .opacity)))
        }
    }

    static func degrees(_ f: Double, celsius: Bool) -> String {
        "\(Int((celsius ? (f - 32) * 5 / 9 : f).rounded()))°"
    }

    static func clock(_ seconds: Int) -> String {
        let s = Swift.max(seconds, 0)
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }

    private static func spoken(_ dev: DeviceStore, celsius: Bool, available: Bool) -> String {
        var parts = [dev.phase.label]
        if available { parts.append("\(degrees(dev.heaterF, celsius: celsius).dropLast()) degrees") }
        if dev.phase != .cooldown { parts.append("\(Swift.max(dev.timeRemaining, 0)) seconds left") }
        return parts.joined(separator: ", ")
    }
}

/// A failed device action (a refused Start or Stop, a slot write) shown above the tab bar on every
/// tab, so the owner sees it wherever they are instead of only on Home. Dismissable.
struct ActionErrorBanner: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        if let err = dev.actionError {
            let p = theme.palette
            HStack(alignment: .top, spacing: Space.m) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(theme.plate == nil ? p.warning : p.danger)
                    .accessibilityHidden(true)
                Text(err)
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { dev.actionError = nil } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(p.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(TTapStyle())
                .accessibilityLabel("Dismiss")
            }
            .padding(.leading, Space.l)
            .padding(.vertical, Space.xs)
            .frame(maxWidth: .infinity)
            .themedSurface(.card)
            .padding(.horizontal, Space.m)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("actionError")
            .transition(theme.plate != nil ? theme.revealTransition : (theme.reduceMotion ? AnyTransition.opacity
                                           : AnyTransition.move(edge: .bottom).combined(with: .opacity)))
        }
    }
}
