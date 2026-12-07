import SwiftUI
import TerpyKit

/// Studio (V3): the workbench hub. Three live modules in one rack — Profile, Ramp, Light — each
/// showing what the device actually has and opening a full workbench. Nothing here writes to the
/// device or starts heat.
struct StudioView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    /// `-screen ramp` and old links keep resolving to this hub under the legacy marker.
    private var screenID: String { model.selectedTab == .ramp ? "ramp" : "studio" }

    var body: some View {
        TScreen(id: screenID, title: "Studio", subtitle: "Profile, ramp and light", showsGear: true,
                mode: .laboratory) {
            VStack(spacing: 0) {
                NavigationLink { ProfilesView() } label: {
                    StudioModule(title: "Profile") { StudioProfileModule() }
                }
                .buttonStyle(TTapStyle())
                .accessibilityIdentifier("studio.profile")

                NavigationLink { RampView() } label: {
                    StudioModule(title: "Ramp") { StudioRampModule() }
                }
                .buttonStyle(TTapStyle())
                .accessibilityIdentifier("studio.ramp")

                NavigationLink { LightsView() } label: {
                    StudioModule(title: "Light") { StudioLightModule() }
                }
                .buttonStyle(TTapStyle())
                .accessibilityIdentifier("studio.light")
            }
            .themedSurface(.card)

            Text("Nothing here starts heat. A ramp runs only inside a cycle you start.")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .task {
            ProfilesHub.start(model)
            model.device.lighting.refresh()   // read-only: show the lantern as the device reports it
        }
    }
}

/// One rack module: hairline rule, tracked label, chevron, live content.
private struct StudioModule<Content: View>: View {
    @Environment(\.theme) private var theme
    var title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(theme.palette.stroke)
                .frame(height: Swift.max(theme.shape.hairline, 1))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: theme.space.rowGap) {
                HStack(spacing: Space.s) {
                    SectionLabel(text: title)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(theme.type.caption.weight(.bold))
                        .foregroundStyle(theme.palette.textSecondary)
                        .accessibilityHidden(true)
                }
                content()
            }
            .padding(.horizontal, theme.space.cardPadding)
            .padding(.vertical, theme.space.cardPadding)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The active device profile, its library binding and the slot it occupies.
private struct StudioProfileModule: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = ProfilesHub.store(for: model)
        let dev = model.device
        let slot = dev.activeProfileID
        let chip = dev.activeProfile
        let bound = store.boundProfile(slot: slot)
        let celsius = model.units == .celsius

        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: theme.space.captionGap) {
                Text(chip.name)
                    .font(theme.type.title)
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text("\(ProfileFormat.temp(Double(chip.tempF), celsius: celsius)) · \(chip.seconds) s")
                    .font(theme.type.numeralsSmall)
                    .foregroundStyle(theme.palette.textPrimary)
                Text(bound.map { "Slot \(slot + 1) of \(store.limits.slotCount) · \($0.name)" }
                     ?? "Slot \(slot + 1) of \(store.limits.slotCount) · device only")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            RoundedRectangle(cornerRadius: theme.shape.hairline, style: .continuous)
                .fill(chip.color)
                .frame(width: 6, height: 64)
                .accessibilityHidden(true)
        }
    }
}

/// The real armed or running ramp for the active slot, drawn from its own curve.
private struct StudioRampModule: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let ramps = ProfilesHub.ramps(for: model)
        let slot = model.device.activeProfileID
        let held = ramps.rampProfile(slot: slot)
        let active = ramps.active
        let next = ramps.nextRamp
        let curve = active?.curve ?? next?.ramp ?? held?.ramp
        let name = active?.profileName ?? next?.name ?? held?.name
        let state = active != nil ? "Running"
            : (next != nil ? "Armed" : (held?.ramp != nil ? "Ramps off" : "None armed"))

        HStack(spacing: Space.m) {
            Group {
                if let curve {
                    StudioRampSparkline(curve: curve)
                        .stroke(theme.palette.accentText,
                                style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                } else {
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: 22))
                        path.addLine(to: CGPoint(x: 96, y: 22))
                    }
                    .stroke(theme.palette.track, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
            }
            .frame(width: 96, height: 44)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: theme.space.captionGap) {
                Text(name ?? "No ramp armed")
                    .font(theme.type.headline)
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(1)
                Text(state)
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(active != nil || next != nil ? theme.palette.accentText : theme.palette.textSecondary)
                if let curve {
                    Text(ProfileFormat.rampSummary(curve, celsius: model.units == .celsius))
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .lineLimit(2)
                } else {
                    Text("Choose a shape in the ramp workbench.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// A compact sample of a ramp curve for the rack (the full chart lives in the workbench).
private struct StudioRampSparkline: Shape {
    var curve: RampCurve

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let duration = Swift.max(curve.durationS, 1)
        let temps = curve.keyframes.map(\.tempF)
        guard let low = temps.min(), let high = temps.max(), high > low else {
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
        let steps = 32
        for i in 0...steps {
            let t = duration * Double(i) / Double(steps)
            guard let f = curve.value(at: t) else { continue }
            let x = rect.minX + rect.width * CGFloat(t / duration)
            let y = rect.maxY - rect.height * CGFloat((f - low) / (high - low))
            if path.isEmpty { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}

/// The lantern as the device reports it, with an honest "not verified yet" line until V4.
private struct StudioLightModule: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.device.lighting
        let look = store.lookID.flatMap { id in LightingLook.builtIns.first { $0.id == id } }
        let on = store.lantern.lanternOn

        HStack(spacing: Space.m) {
            StudioLightRing(colors: store.shownColors, on: on, truth: store.colorTruth)
            VStack(alignment: .leading, spacing: theme.space.captionGap) {
                Text(look?.name ?? "No look")
                    .font(theme.type.headline)
                    .foregroundStyle(theme.palette.textPrimary)
                Text("\(LightColorName.name(store.shownColors)) · \(on ? "on" : "off") · \(Int(store.brightness))%")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Label("Not verified yet", systemImage: "questionmark.circle")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Small lantern ring: the device colour, dimmed when off, dashed unless the device read it back.
private struct StudioLightRing: View {
    @Environment(\.theme) private var theme
    var colors: [LightColor]
    var on: Bool
    var truth: LightingStore.ColorTruth

    var body: some View {
        let fill = colors.first?.color ?? theme.palette.track
        let level = on ? 1.0 : 0.35
        ZStack {
            Circle().fill(theme.palette.track)
            Circle().fill(fill).opacity(level).padding(Space.xs)
            Circle()
                .stroke(theme.palette.textPrimary.opacity(0.8),
                        style: StrokeStyle(lineWidth: 1.5, dash: dash))
                .padding(Space.xs)
        }
        .frame(width: 44, height: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lantern")
        .accessibilityValue(colors.isEmpty ? "No colour known" : LightColorName.name(colors))
    }

    private var dash: [CGFloat] {
        switch truth {
        case .confirmed: []
        case .sentUnconfirmed: [5, 4]
        case .unknown: [2, 5]
        }
    }
}
