import SwiftUI
import TerpyKit

/// Heat tab "Temperature ramps": the built-in ramp presets (MinceWare parametric shapes and the
/// §7.4 preset curves), each with a one-line intent and a mini curve. Tapping one arms it on the
/// active slot through `RampStore.arm` (library profile + slot binding). It never starts heat; the
/// ramp runs only inside the next cycle the owner starts (§12.1).
struct RampPresetsSection: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var intensity: Double = 1
    @State private var loaded = false

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let ramps = ProfilesHub.ramps(for: model)
        let slot = dev.activeProfileID
        let armed = ramps.armedPreset(slot: slot)
        let locked = dev.phase.isRunning || !model.deviceAvailable
        let celsius = model.units == .celsius

        TSectionLabel(text: "Temperature ramps")
        TCard {
            Text("Pick a ramp for slot \(slot + 1) (\(dev.activeProfile.name), \(ProfileFormat.temp(Double(dev.activeProfile.tempF), celsius: celsius))). It moves the target during the next cycle you start; Terpy never starts heat.")
                .font(theme.type.callout)
                .foregroundStyle(p.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            TSlider("Intensity", value: $intensity, in: RampPreset.minIntensity...RampPreset.maxIntensity, step: 0.1) {
                "\(Int(($0 * 100).rounded())) %"
            }
            .disabled(locked)
            .onChange(of: intensity) { _, k in
                // Tweaking intensity re-arms the armed preset at the new strength.
                guard loaded, let a = ramps.armedPreset(slot: slot), abs(a.intensity - k) > 0.01,
                      let preset = BuiltInRampPresets.preset(id: a.presetID) else { return }
                ramps.arm(preset, intensity: k)
            }
            if let a = armed, let preset = BuiltInRampPresets.preset(id: a.presetID) {
                HStack {
                    TBadge("Armed: \(preset.name)", systemImage: "checkmark.seal.fill", tone: .accent)
                    Spacer(minLength: 8)
                    TButton("Remove", systemImage: "xmark") { ramps.disarm() }
                        .disabled(locked)
                }
            }
            if dev.phase.isRunning {
                Text("Stop the cycle to change the ramp.")
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
            } else if !model.deviceAvailable {
                Text("Connect your device (or turn on Demo mode) to arm a ramp.")
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
            } else if !ramps.enabled {
                Text("Ramps are off. Arming one turns “Run ramps on cycles” back on.")
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
            }
        }
        VStack(spacing: Space.m) {
            ForEach(BuiltInRampPresets.all) { preset in
                RampPresetRow(preset: preset, intensity: intensity, armed: armed?.presetID == preset.id) {
                    ramps.arm(preset, intensity: intensity)
                }
                .disabled(locked)
            }
        }
        .onAppear {
            guard !loaded else { return }
            if let a = armed { intensity = a.intensity }
            loaded = true
        }
        .onChange(of: slot) { _, s in
            if let a = ramps.armedPreset(slot: s) { intensity = a.intensity }
        }
    }
}

private struct RampPresetRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var preset: RampPreset
    var intensity: Double
    var armed: Bool
    var action: () -> Void

    var body: some View {
        let p = theme.palette
        Button(action: action) {
            HStack(spacing: Space.m) {
                RampPresetSparkline(points: preset.previewPoints(count: 24, intensity: intensity))
                    .stroke(armed ? p.accentText : p.textPrimary,
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    .frame(width: 64, height: 34)
                    .padding(Space.xs)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(p.track.opacity(0.5)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(preset.name)
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                    Text(preset.intent)
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if armed {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(p.accentText)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.m)
            .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .themedSurface(.control, state: armed ? .selected : .raised)
            .opacity(isEnabled ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Arms this ramp for the next cycle you start")
        .accessibilityAddTraits(armed ? .isSelected : [])
        .accessibilityIdentifier("rampPreset." + preset.id)
    }
}

/// Mini curve: normalized (x, y) points drawn with y up.
struct RampPresetSparkline: Shape {
    var points: [(x: Double, y: Double)]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (i, pt) in points.enumerated() {
            let cg = CGPoint(x: rect.minX + rect.width * pt.x, y: rect.maxY - rect.height * pt.y)
            if i == 0 { path.move(to: cg) } else { path.addLine(to: cg) }
        }
        return path
    }
}
