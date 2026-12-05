import SwiftUI

/// Tune (R9): the one place for how the device behaves. Profiles, ramps and lights used to be
/// three separate destinations (and two of them tabs); they are one task, so they share a screen.
/// Everything here is navigation — nothing writes to the device from this hub.
struct TuneView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        TScreen(id: "ramp", title: "Tune", subtitle: "Profiles, ramps and lights", showsGear: true,
                mode: .laboratory) {
            TCard(role: .hero) {
                Text("Set it up once.")
                    .font(theme.type.title)
                    .foregroundStyle(p.textPrimary)
                Text("A profile is the target. A ramp changes it during the cycle. A light is what you see on the device. None of them start heat.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            NavigationLink { ProfilesView() } label: {
                TuneRow(title: "Profiles",
                        detail: "Library, presets and the four device slots",
                        systemImage: "books.vertical")
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("tune.profiles")

            NavigationLink { RampView() } label: {
                TuneRow(title: "Ramps",
                        detail: "Change temperature during a cycle",
                        systemImage: "chart.line.uptrend.xyaxis")
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("tune.ramp")

            NavigationLink { LightsView() } label: {
                TuneRow(title: "Lights",
                        detail: "Colour, brightness, motion and per-phase lighting",
                        systemImage: "lightbulb.max.fill")
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("tune.lights")

            if let hint = rampHint {
                TCard(compact: true) {
                    Text(hint)
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .task { ProfilesHub.start(model) }
    }

    private var rampHint: String? {
        let ramps = ProfilesHub.ramps(for: model)
        if ramps.active != nil { return "A ramp is running with this cycle." }
        if ramps.nextRamp != nil { return "A ramp is armed for the next cycle." }
        return nil
    }
}

/// One row in the Tune hub.
struct TuneRow: View {
    @Environment(\.theme) private var theme
    var title: String
    var detail: String
    var systemImage: String

    var body: some View {
        let p = theme.palette
        TCard(compact: true) {
            HStack(spacing: Space.m) {
                Image(systemName: systemImage)
                    .font(theme.type.body.weight(theme.symbolWeight))
                    .foregroundStyle(p.accentText)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(title)
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                    Text(detail)
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
