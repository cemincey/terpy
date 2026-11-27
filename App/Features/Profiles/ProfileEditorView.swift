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
    @State private var hasRamp: Bool
    @State private var ramp: RampCurve
    @State private var clampNotes: [String] = []
    @State private var errorText: String?
    @State private var pickSlot = false
    private let isNew: Bool

    init(profile: Profile, isNew: Bool) {
        _draft = State(initialValue: profile)
        _tagsText = State(initialValue: profile.tags.filter { !$0.hasPrefix("preset:") }.joined(separator: ", "))
        _hasRamp = State(initialValue: profile.ramp != nil)
        _ramp = State(initialValue: profile.ramp ?? RampCurve(interpolation: .linear,
                                                             keyframes: [RampKeyframe(0, profile.tempF - 15),
                                                                         RampKeyframe(max(profile.timeS, 15), profile.tempF + 15)]))
        self.isNew = isNew
    }

    var body: some View {
        let store = ProfilesHub.store(for: model)
        let limits = store.limits
        let celsius = model.units == .celsius
        let p = theme.palette
        let bytes = ProfileName.byteCount(draft.name)
        TScreen(id: "profileEditor", title: isNew ? "New profile" : "Edit profile", showsNavBar: true) {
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
                HStack {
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

            TCard {
                HStack {
                    Text("Temperature ramp").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Spacer()
                    if hasRamp { EnhancedBadge() }
                }
                TToggle("Ramp through the cycle", isOn: $hasRamp)
                Text("Runs while Terpy is connected, by moving the running session's target. The device itself only stores the base temperature.")
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
                if hasRamp {
                    RampCurveEditor(curve: $ramp, durationS: draft.timeS, limits: limits)
                }
            }

            TCard {
                Text("Tags and notes").font(theme.type.headline).foregroundStyle(p.textPrimary)
                TextField("Tags, comma separated", text: $tagsText)
                    .textInputAutocapitalization(.never)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 44)
                    .themedSurface(.control)
                TextField("Notes", text: $draft.notes, axis: .vertical)
                    .lineLimit(2...5)
                    .padding(Space.m)
                    .themedSurface(.control)
                if let preset = draft.lightingPresetId {
                    Text("Lighting: \(preset) (applied while connected)").font(theme.type.caption).foregroundStyle(p.textSecondary)
                }
            }

            if let errorText {
                Label(errorText, systemImage: "exclamationmark.triangle.fill").font(theme.type.callout).foregroundStyle(p.danger)
            }
            ForEach(clampNotes, id: \.self) { n in
                Text(n).font(theme.type.caption).foregroundStyle(p.warning)
            }

            TButton(isNew ? "Add to library" : "Save", systemImage: "checkmark", kind: .primary, fullWidth: true) {
                if save(store) { dismiss() }
            }
            if !isNew {
                TButton("Save and write to a slot…", systemImage: "square.and.arrow.down", fullWidth: true) {
                    if save(store) { pickSlot = true }
                }
                .disabled(!model.deviceAvailable)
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

    private func save(_ store: ProfileStore) -> Bool {
        var p = draft
        p.tags = ProfileLibraryOps.cleanTags(tagsText.split(separator: ",").map(String.init))
            + draft.tags.filter { $0.hasPrefix("preset:") }
        p.ramp = hasRamp ? ramp : nil
        let v = store.save(p)
        guard v.isValid else {
            errorText = v.errors.map(\.message).joined(separator: " ")
            return false
        }
        errorText = nil
        clampNotes = v.adjustments.map { "Clamped \($0.field.rawValue): \($0.requested) → \($0.applied)" }
        if let saved = store.profile(id: p.id) { draft = saved }
        return true
    }
}
