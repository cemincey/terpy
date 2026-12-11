import SwiftUI
import TerpyKit

/// Create / edit a library profile (§7.6). Values are clamped to the device on save; the name
/// counter counts UTF-8 bytes, which is what the device limits (16 on write).
struct ProfileEditorView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var draft: Profile
    @State private var tagsText: String
    @State private var clampNotes: [String] = []
    @State private var errorText: String?
    @State private var pickSlot = false
    /// What was last saved (or loaded): "unsaved changes" means the form differs from this.
    @State private var saved: Profile
    @State private var savedTags: String
    @State private var savedWithClamps = false
    @State private var confirmDiscard = false
    private let isNew: Bool

    init(profile: Profile, isNew: Bool) {
        let tags = profile.tags.filter { !$0.hasPrefix("preset:") }.joined(separator: ", ")
        _draft = State(initialValue: profile)
        _tagsText = State(initialValue: tags)
        _saved = State(initialValue: profile)
        _savedTags = State(initialValue: tags)
        self.isNew = isNew
    }

    /// True when the form differs from what was last saved. Closing then asks first.
    private var dirty: Bool {
        draft != saved || tagsText != savedTags
    }

    var body: some View {
        let store = ProfilesHub.store(for: model)
        let limits = store.limits
        let celsius = model.units == .celsius
        let p = theme.palette
        let bytes = ProfileName.byteCount(draft.name)
        TScreen(id: "profileEditor", title: isNew ? "New profile" : "Edit profile", showsNavBar: true, mode: .laboratory) {
            TCard {
                TextField("Name", text: $draft.name)
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 44)
                    .themedSurface(.control)
                    .accessibilityIdentifier("profileName")
                AdaptiveRow {
                    Text(bytes > limits.nameWriteMaxBytes ? "The device keeps the first \(limits.nameWriteMaxBytes) bytes." : "Shown on the device.")
                        .font(theme.type.caption)
                        .foregroundStyle(bytes > limits.nameWriteMaxBytes ? p.warning : p.textSecondary)
                    Spacer()
                    Text("\(bytes)/\(limits.nameWriteMaxBytes)")
                        .font(theme.type.numeralsSmall)
                        .foregroundStyle(bytes > limits.nameWriteMaxBytes ? p.warning : p.textSecondary)
                        .accessibilityLabel("\(bytes) of \(limits.nameWriteMaxBytes) bytes")
                }
                TToggle("Favorite", isOn: $draft.favorite)
            }
            .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            } message: {
                Text("This profile has changes that aren't saved.")
            }

            TCard {
                TSlider("Temperature", value: $draft.tempF, in: limits.minTempF...limits.maxTempF, step: 5,
                        showsRange: true, detail: ProfileFormat.fahrenheitDetail(celsius)) {
                    ProfileFormat.temp($0, celsius: celsius)
                }
                if draft.tempF > limits.warnTempF {
                    Text("Above your \(ProfileFormat.temp(limits.warnTempF, celsius: celsius)) warn limit.")
                        .font(theme.type.caption).foregroundStyle(p.warning)
                }
                TSlider("Time", value: $draft.timeS, in: limits.minTimeS...limits.maxTimeS, step: 1) { "\(Int($0)) s" }
                TSlider("Boost temperature", value: $draft.boostTempF, in: 0...limits.maxBoostTempF, step: 1) { ProfileFormat.delta($0, celsius: celsius) }
                TSlider("Boost time", value: $draft.boostTimeS, in: 0...limits.maxBoostTimeS, step: 1) { "+\(Int($0)) s" }
            }

            // Ramps are edited on the Ramp page's editor (v2 R2); this card only links to it.
            TCard {
                AdaptiveRow {
                    Text("Temperature ramp").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Spacer()
                    if store.profile(id: draft.id)?.ramp != nil { EnhancedBadge() }
                }
                if let r = store.profile(id: draft.id)?.ramp {
                    Text(ProfileFormat.rampSummary(r, celsius: celsius)).font(theme.type.caption).foregroundStyle(p.textSecondary)
                } else {
                    Text("No ramp on this profile.").font(theme.type.caption).foregroundStyle(p.textSecondary)
                }
                if isNew {
                    DisabledReason("Add the profile to your library first, then give it a ramp.")
                } else {
                    NavigationLink { RampEditorScreen(profileID: draft.id) } label: {
                        Label(store.profile(id: draft.id)?.ramp == nil ? "Add a ramp" : "Edit ramp", systemImage: "chart.line.uptrend.xyaxis")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TButtonStyle(kind: .secondary))
                    .accessibilityIdentifier("profileEditor.ramp")
                }
            }

            TCard {
                Text("Tags and notes").font(theme.type.headline).foregroundStyle(p.textPrimary)
                TextField("Tags, comma separated", text: $tagsText)
                    .font(theme.type.body)
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 44)
                    .themedSurface(.control)
                TextField("Notes", text: $draft.notes, axis: .vertical)
                    .font(theme.type.body)
                    .lineLimit(2...5)
                    .padding(Space.m)
                    .frame(minHeight: 44)
                    .themedSurface(.control)
                if let preset = draft.lightingPresetId {
                    // Honest: the preset loads into Lights when this profile's slot becomes active; it doesn't turn the lantern on.
                    let name = LightingPreset.resolve(id: preset, saved: []).map(\.name)
                    Text(name.map { "Lighting: \($0). Loads into Lights when you switch to this profile, and shows on the lantern if it is already on." }
                         ?? "Lighting “\(preset)” isn't a built-in lighting preset, so it does nothing unless you saved one with that name.")
                        .font(theme.type.caption).foregroundStyle(p.textSecondary)
                }
            }

            // Show the device-fit before the save, not only after it. Same validation path as
            // ProfileStore.save, but nothing is written.
            let preview = clampPreview(store)
            if dirty && !preview.isEmpty {
                TNote("This save will be adjusted to fit your device: " + preview.joined(separator: "; ") + ".",
                      tone: .warning)
            }

            // Results sit directly above the Save button that produced them.
            if let errorText {
                TNote(errorText, tone: .error) { self.errorText = nil }
            }
            if showsClampResult {
                TNote("Saved. Some values were adjusted to fit your device: " + clampNotes.joined(separator: "; ") + ".",
                      tone: .warning)
            }

            TButton(showsClampResult ? "Done" : (isNew ? "Add to library" : "Save"),
                    systemImage: "checkmark", kind: .primary, fullWidth: true) {
                if showsClampResult {
                    dismiss()
                } else if save(store) {
                    // Show what the device-fit changed before leaving; a clean save closes straight away.
                    if clampNotes.isEmpty { dismiss() } else { savedWithClamps = true }
                }
            }
            if !isNew {
                TButton("Save and write to a slot…", systemImage: "square.and.arrow.down", fullWidth: true) {
                    if save(store) { pickSlot = true }
                }
                .disabled(!model.deviceAvailable)
                if !model.deviceAvailable {
                    DisabledReason("Writing to a slot needs a connected device. Save works without one.")
                }
            }
        }
        // Unsaved changes: the system back button (and its swipe) gives way to one that asks first.
        .navigationBarBackButtonHidden(dirty)
        .toolbar {
            if dirty {
                ToolbarItem(placement: .topBarLeading) {
                    Button { confirmDiscard = true } label: {
                        Label("Back", systemImage: "chevron.left")
                    }
                    .accessibilityIdentifier("profileEditor.back")
                }
            }
        }

        .confirmationDialog("Write to which slot?", isPresented: $pickSlot, titleVisibility: .visible) {
            ForEach(0..<limits.slotCount, id: \.self) { slot in
                Button(ProfileFormat.slotChoice(slot, device: model.device)) {
                    guard let saved = store.profile(id: draft.id) else { return }
                    Task { await ProfilesHub.flow(for: model).begin(profile: saved, slot: slot) }
                }
            }
        }
    }

    /// The "values were adjusted" result stays up until the owner edits again or taps Done.
    private var showsClampResult: Bool { savedWithClamps && !dirty && !clampNotes.isEmpty }

    /// The clamps the save will apply, computed with the same rules as `ProfileStore.save`.
    private func clampPreview(_ store: ProfileStore) -> [String] {
        var p = draft
        p.tags = ProfileLibraryOps.cleanTags(tagsText.split(separator: ",").map(String.init))
            + draft.tags.filter { $0.hasPrefix("preset:") }
        p.ramp = store.profile(id: p.id)?.ramp ?? draft.ramp
        if let r = p.ramp {
            let rv = r.snapped().validated(limits: store.limits)
            p.ramp = rv.isValid && rv.curve.keyframes.count >= 2 ? rv.curve : nil
        }
        let v = ProfileValidator.validate(p, limits: store.limits)
        return v.adjustments.map { "\($0.field.rawValue.capitalized) \($0.requested) → \($0.applied)" }
    }

    /// A profile that already lives in a device slot is written there on Save: no slot picking, no
    /// review sheet. Temperature and time go through the same clamped, read-back-verified edit path
    /// as the Dab steppers; name, colour and boost still use "Save and write to a slot…".
    private func writeToBoundSlot(_ store: ProfileStore, id: String) {
        guard !isNew, let stored = store.profile(id: id),
              let slot = (0..<store.limits.slotCount).first(where: { store.boundProfile(slot: $0)?.id == id }) else { return }
        let dev = model.device
        guard let chip = dev.profiles.first(where: { $0.id == slot }) else { return }
        let changed = Double(chip.tempF) != stored.tempF || Double(chip.seconds) != stored.timeS
        guard changed else { return }
        if dev.applyLibraryValues(slot: slot, tempF: stored.tempF, seconds: stored.timeS) {
            dev.heat.showToast(.success, "Saved to slot \(slot + 1)", "\(stored.name) now holds \(Int(stored.tempF)) \u{00B0}F for \(Int(stored.timeS)) s.")
        } else {
            dev.heat.showToast(.info, "Saved to your library", "Slot \(slot + 1) wasn't updated: connect the device and stop any cycle, then save again.")
        }
    }

    private func save(_ store: ProfileStore) -> Bool {
        var p = draft
        p.tags = ProfileLibraryOps.cleanTags(tagsText.split(separator: ",").map(String.init))
            + draft.tags.filter { $0.hasPrefix("preset:") }
        // The ramp is edited on its own screen; keep whatever the library holds now.
        p.ramp = store.profile(id: p.id)?.ramp ?? draft.ramp
        let v = store.save(p)
        guard v.isValid else {
            errorText = v.errors.map(\.message).joined(separator: " ")
            return false
        }
        errorText = nil
        clampNotes = v.adjustments.map { "Clamped \($0.field.rawValue): \($0.requested) → \($0.applied)" }
        if let stored = store.profile(id: p.id) { draft = stored }
        // The form now matches what was saved, so closing needs no discard prompt.
        saved = draft
        savedTags = tagsText
        writeToBoundSlot(store, id: p.id)
        return true
    }
}
