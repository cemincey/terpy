import SwiftUI
import TerpyKit

/// Built-in presets (§7.4) plus the owner's own. Values are clamped to the connected device's
/// limits; a "Clamped" badge says which value moved and why.
struct PresetsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var writePreset: Preset?
    /// "Added" results, shown on the card that was tapped (not at the top of the page).
    @State private var addedNotes: [Preset.ID: String] = [:]

    var body: some View {
        let store = ProfilesHub.store(for: model)
        TScreen(id: "presets", title: "Presets", subtitle: "Starting points, clamped to your device", showsNavBar: true, mode: .laboratory) {
            if !model.deviceAvailable {
                TCard {
                    Label("No device connected", systemImage: "antenna.radiowaves.left.and.right.slash")
                        .font(theme.type.headline)
                        .foregroundStyle(theme.palette.textPrimary)
                    OfflineActions(message: "You can add presets to your library now. Writing one to a slot needs a connected device.")
                }
            }
            ForEach(store.builtInPresets) { preset in card(preset, store: store, isUser: false) }
            if !store.userPresets.isEmpty {
                TSectionLabel(text: "Your presets")
                ForEach(store.userPresets) { preset in card(preset, store: store, isUser: true) }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { ProfileNoticeBanner(store: store) }
        .confirmationDialog("Write \(writePreset?.name ?? "") to which slot?",
                            isPresented: Binding(get: { writePreset != nil }, set: { if !$0 { writePreset = nil } }),
                            titleVisibility: .visible) {
            ForEach(0..<4, id: \.self) { slot in
                Button(ProfileFormat.slotChoice(slot, device: model.device)) {
                    if let preset = writePreset, let profile = store.addFromPreset(preset) {
                        Task { await ProfilesHub.flow(for: model).begin(profile: profile, slot: slot) }
                    }
                    writePreset = nil
                }
            }
        } message: {
            Text("Saving a preset to a slot adds it to your library first. This is the only time a preset touches the device's memory.")
        }
    }

    private func card(_ preset: Preset, store: ProfileStore, isUser: Bool) -> some View {
        let p = theme.palette
        let celsius = model.units == .celsius
        let v = store.presetProfile(preset)
        let prof = v.profile
        return TCard {
            AdaptiveRow(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: theme.space.captionGap) {
                    Text(preset.name).font(theme.type.headline).foregroundStyle(p.textPrimary)
                    if let nick = preset.nickname {
                        Text("“\(nick)”").font(theme.type.caption).foregroundStyle(p.textSecondary)
                    }
                }
                Spacer()
                if v.wasClamped { TBadge("Clamped", systemImage: "arrow.down.right.and.arrow.up.left", tone: .warning) }
                if !preset.countsTowardStats { TBadge("Care", systemImage: "sparkle", tone: .neutral) }
            }
            Text(Self.valueLine(preset, prof, celsius: celsius))
                .font(theme.type.numeralsSmall).foregroundStyle(p.textPrimary)
            if let r = prof.ramp {
                AdaptiveRow(spacing: Space.xs) {
                    EnhancedBadge()
                    Text(ProfileFormat.rampSummary(r, celsius: celsius)).font(theme.type.caption).foregroundStyle(p.textSecondary)
                }
            }
            if let intent = preset.intent {
                Text(intent).font(theme.type.callout).foregroundStyle(p.textSecondary)
            }
            ForEach(Array(v.adjustments.enumerated()), id: \.offset) { _, a in
                Text("\(a.field.rawValue.capitalized): \(a.requested) → \(a.applied) (\(reason(a.reason)))")
                    .font(theme.type.caption).foregroundStyle(p.warning)
            }
            AdaptiveRow {
                TButton("Add to library", systemImage: "plus", fullWidth: true) {
                    if store.addFromPreset(preset) != nil {
                        addedNotes[preset.id] = "Added “\(preset.name)” to your library."
                    }
                }
                TButton("Write to slot…", systemImage: "square.and.arrow.down", kind: .primary, fullWidth: true) {
                    writePreset = preset
                }
                .disabled(!model.deviceAvailable)
            }
            if let note = addedNotes[preset.id] {
                TNote(note, tone: .success) { addedNotes[preset.id] = nil }
            }
            if !model.deviceAvailable {
                DisabledReason("Write to slot needs a connected device.")
            }
            if isUser {
                TButton("Delete preset", systemImage: "trash", kind: .destructive, fullWidth: true) {
                    store.deleteUserPreset(preset.id)
                }
            }
        }
    }

    static func valueLine(_ preset: Preset, _ prof: Profile, celsius: Bool) -> String {
        guard preset.usesDeviceMinimum else { return ProfileFormat.summary(prof, celsius: celsius) }
        return "Device minimum (" + ProfileFormat.temp(prof.tempF, celsius: celsius) + ") · \(Int(prof.timeS)) s"
    }

    private func reason(_ r: ProfileAdjustment.Reason) -> String {
        switch r {
        case .belowMinimum: return "below the device minimum"
        case .aboveMaximum: return "above your limit"
        case .truncated: return "shortened for the device"
        case .boostExceedsMax: return "boost would pass the max"
        case .snapped: return "snapped"
        case .reordered: return "reordered"
        case .droppedDuplicate: return "duplicate dropped"
        }
    }
}
