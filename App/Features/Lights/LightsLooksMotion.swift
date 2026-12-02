import SwiftUI
import TerpyKit

// Looks and Motion sections. Both write the lantern through the store (debounced), like the colour control.

struct LightsLooksContent: View {
    @Environment(\.theme) private var theme
    var store: LightingStore
    @Binding var touched: LightsSection?

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            ScrollView(.horizontal) {
                HStack(spacing: Space.m) {
                    ForEach(LightingLook.builtIns) { look in
                        let selected = store.lookID == look.id
                        Button { touched = .looks; store.selectLook(look) } label: {
                            VStack(spacing: Space.xs) {
                                LightingGradientStrip(colors: look.colors)
                                    .frame(width: 72, height: 40)   // space-ok: swatch preview
                                    .overlay(theme.featureCapsule.stroke(selected ? p.accentText : p.stroke, lineWidth: selected ? 2 : 1))
                                    .overlay(alignment: .topTrailing) {
                                        // Not colour alone: the chosen look also carries a check.
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(theme.type.caption)
                                                .foregroundStyle(p.accentText, p.background)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                Text(look.name)
                                    .font(theme.type.caption)
                                    .foregroundStyle(selected ? p.accentText : p.textSecondary)
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 76, minHeight: 44)
                        }
                        .buttonStyle(TTapStyle())
                        .accessibilityLabel("\(look.name) look")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, Space.xs)
                .padding(.vertical, Space.xs)
            }
            .scrollIndicators(.hidden)
            Text(store.capability == .proxyCBOR
                 ? "Tapping a look sends it to the lantern. Gradients need a Proxy; other devices get the first colour."
                 : "Tapping a look sends its first colour to the lantern.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
            CollectionUnlockedLooks(store: store)   // §5.4: looks unlocked in the Collection
            LightingResultNote(store: store, section: .looks, touched: touched)
        }
    }
}

struct LightsMotionContent: View {
    @Environment(\.theme) private var theme
    @Bindable var store: LightingStore
    @Binding var touched: LightsSection?

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            if store.isProxy {
                TSegmented(LightingStore.EditorKind.allCases, selection: $store.kind, groupLabel: "Still or mood") { $0.label }
                if store.kind == .mood {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.s)], spacing: Space.s) {
                        ForEach(store.capability.availableMoods, id: \.self) { m in
                            TButton(m.displayName, kind: .chip, isSelected: m == store.mood) { touched = .motion; store.mood = m }
                        }
                    }
                    Text("Moods run on the device itself, so they keep going when Terpy is closed. They need at least \(store.mood.minimumColors) colour\(store.mood.minimumColors == 1 ? "" : "s"); add more in the colour card above.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                    TSlider("Tempo", value: $store.tempo, in: 0...1, step: 0.05) { "\(Int(($0 * 100).rounded()))%" }
                    if let range = store.mood.densityRange {
                        TSlider("Density", value: $store.density, in: range, step: 1) { "\(Int($0))" }
                    }
                } else {
                    Text("A still shows your colour as it is. Several colours make a gradient.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
                TToggle("React to inhale", isOn: $store.inhaleReactive)
                Text("The lantern glows brighter while you draw. Terpy asks for this; whether your firmware honours it is not confirmed.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            } else {
                Text("Mode")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: Space.s)], spacing: Space.s) {
                    ForEach(store.capability.legacyModes, id: \.self) { m in
                        TButton(m.displayName, kind: .chip, isSelected: m == store.legacyMode) { touched = .motion; store.legacyMode = m }
                    }
                }
                Text("Moods, tempo and inhale glow need a Proxy.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            LightingResultNote(store: store, section: .motion, touched: touched)
        }
    }

    static func summary(_ store: LightingStore) -> String {
        guard store.isProxy else { return store.legacyMode.displayName }
        return store.kind == .mood ? "\(store.mood.displayName) · tempo \(Int((store.tempo * 100).rounded()))%" : "Still"
    }
}

struct LightsAutoOffContent: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Bindable var store: LightingStore
    @Binding var touched: LightsSection?

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Auto-off")
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                TSegmented(LightingStore.autoOffChoices, selection: $store.autoOffMinutes, groupLabel: "Auto-off") { m in
                    m < 60 ? "\(m)m" : "\(m / 60)h"
                }
                Text("Set when the lantern turns on. Picking another colour doesn't restart it.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            Divider().overlay(p.stroke)
            Text("Sunset fade")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            if let run = store.sunset {
                Text("Dimming from \(run.startPercent)% to off by \(run.endsAt.formatted(date: .omitted, time: .shortened)) · now \(run.currentPercent)%")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                TButton("Cancel fade", systemImage: "xmark", kind: .destructive, fullWidth: true) {
                    touched = .autoOff
                    store.cancelSunset(note: "Sunset fade cancelled.")
                }
            } else {
                TSegmented([15, 30, 60], selection: $store.sunsetMinutes, groupLabel: "Sunset length") { "\($0) min" }
                TButton("Start sunset fade", systemImage: "sunset.fill", kind: .primary, fullWidth: true) {
                    touched = .autoOff
                    store.startSunset()
                }
                .disabled(!store.canWrite || !store.lantern.lanternOn)
                if store.canWrite && !store.lantern.lanternOn {
                    DisabledReason("Turn the lantern on first. The fade dims it, then turns it off.")
                }
                Text("Dims the lantern every 30 s, then turns it off. Stops if the device disconnects or you change the light by hand. Keep Terpy open while it runs.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            if let note = store.sunsetNote {
                Text(note)
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            LightingResultNote(store: store, section: .autoOff, touched: touched)
        }
    }

    static func summary(_ store: LightingStore) -> String {
        let m = store.autoOffMinutes
        return "Auto-off " + (m < 60 ? "\(m) min" : "\(m / 60) h") + (store.sunset != nil ? " · sunset fade running" : "")
    }
}
