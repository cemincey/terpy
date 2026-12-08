import SwiftUI
import TerpyKit

/// The Ramp page's presets (§7.5): the built-in ramp presets (MinceWare parametric shapes and the
/// §7.4 preset curves), each with a one-line intent and a mini curve, plus the 50-150 % intensity.
/// Tapping one arms it on the active slot through `RampStore.arm` (library profile + slot binding) and
/// says exactly what that did, with Undo. It never starts heat; the ramp runs only inside the next cycle
/// the owner starts (§12.1).
struct RampPresetsSection: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Binding var note: RampNote?
    @State private var intensity: Double = 1
    @State private var loaded = false
    @State private var armChoice = false

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let ramps = ProfilesHub.ramps(for: model)
        let slot = dev.activeProfileID
        let armed = ramps.armedPreset(slot: slot)
        let locked = dev.phase.isRunning || !model.deviceAvailable
        let celsius = model.units == .celsius

        TSectionLabel(text: "Presets")
        TCard {
            Text("Arms on the active slot: slot \(slot + 1), \(dev.activeProfile.name), \(ProfileFormat.temp(Double(dev.activeProfile.tempF), celsius: celsius)). Switch slots in Dab. A ramp moves the target during the next cycle you start; Terpy never starts heat.")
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
                TBadge("Armed: \(preset.name)", systemImage: "checkmark.seal.fill", tone: .accent)
            }
            if dev.phase.isRunning {
                DisabledReason("Stop the cycle to change the ramp.")
            } else if !model.deviceAvailable {
                DisabledReason("Connect your device, or turn on Demo mode, to arm a ramp.")
            } else if !ramps.enabled {
                Text("Ramps are off. Arming one turns “Run ramps on cycles” back on.")
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
            }
            if let note, note.place == .presets { RampNoteView(note: note) { self.note = nil } }
        }
        VStack(spacing: Space.m) {
            ForEach(BuiltInRampPresets.all) { preset in
                RampPresetRow(preset: preset, intensity: intensity, armed: armed?.presetID == preset.id) {
                    arm(preset, slot: slot, ramps: ramps)
                }
                .disabled(locked)
            }
        }

        // R15 M6: one cycle only. Nothing is edited in the library and nothing reaches the device
        // until the cycle is running; the arm clears itself when that cycle ends.
        TSectionLabel(text: "One cycle")
        TCard {
            Text("Arm a ramp for the next cycle only. It clears itself when that cycle ends, and a Faceoff round never runs it.")
                .font(theme.type.callout)
                .foregroundStyle(p.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let oneCycle = ramps.oneCycleArm {
                TBadge("Armed: \(oneCycle.profileName) · one cycle",
                       systemImage: "1.circle.fill", tone: .accent)
                TButton("Cancel one-cycle arm", systemImage: "xmark.circle", fullWidth: true) {
                    ramps.clearOneCycleArm(log: "one-cycle arm cancelled by you")
                    note = RampNote(place: .presets, text: "One-cycle arm cancelled. Nothing was changed.", tone: .info)
                }
                .accessibilityIdentifier("ramp.oneCycleCancel")
            } else {
                TButton("Arm for one cycle", systemImage: "1.circle", fullWidth: true) {
                    armChoice = true
                }
                .disabled(locked)
                .accessibilityIdentifier("ramp.oneCycleArm")
            }
            if dev.phase.isRunning {
                DisabledReason("A running cycle keeps the arm it started with.")
            }
        }
        .confirmationDialog("Arm which ramp for one cycle?", isPresented: $armChoice, titleVisibility: .visible) {
            ForEach(BuiltInRampPresets.all) { preset in
                Button(preset.name) { armOneCycle(preset, ramps: ramps) }
            }
            Button("Cancel", role: .cancel) {}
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

    /// Arms the preset and says what changed: a replaced ramp or a new library profile is never silent,
    /// and Undo puts the profile back the way it was.
    private func arm(_ preset: RampPreset, slot: Int, ramps: RampStore) {        let store = ProfilesHub.store(for: model)
        let before = store.boundProfile(slot: slot)
        let hadPreset = ramps.armedPreset(slot: slot) != nil
        guard let saved = ramps.arm(preset, intensity: intensity) else {
            note = RampNote(place: .presets,
                            text: "Couldn't arm that ramp. Check the device is connected and no cycle is running.",
                            tone: .error)
            FeedbackCenter.send(.error)
            return
        }
        FeedbackCenter.send(.confirmed)
        var text = "Armed \(preset.name) on slot \(slot + 1) (\(saved.name)). It runs on the next cycle you start."
        if before == nil {
            text += " Terpy added a library profile for this slot."
        } else if before?.ramp != nil && !hadPreset {
            text += " It replaced the ramp this profile had."
        }
        let savedID = saved.id
        note = RampNote(place: .presets, text: text, tone: .success) {
            if let before {
                store.save(before)
                ramps.clearArmedRecord(forProfile: before.id)
            } else {
                store.bind(slot: slot, to: nil)
                store.delete(savedID)
                ramps.clearArmedRecord(forProfile: savedID)
            }
        }
    }

    /// R15 M6: arm the chosen preset for one cycle. Library and device are untouched.
    private func armOneCycle(_ preset: RampPreset, ramps: RampStore) {
        if ramps.armForOneCycle(preset, intensity: intensity) {
            FeedbackCenter.send(.confirmed)
            note = RampNote(place: .presets,
                            text: "Armed \(preset.name) for one cycle on slot \(model.device.activeProfileID + 1). It clears when that cycle ends.",
                            tone: .success)
        } else {
            FeedbackCenter.send(.error)
            note = RampNote(place: .presets,
                            text: "Couldn't arm that for one cycle. Check the device is connected and no cycle is running.",
                            tone: .error)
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
                    .background(RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous).fill(p.track.opacity(0.5)))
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
        .buttonStyle(TTapStyle())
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
