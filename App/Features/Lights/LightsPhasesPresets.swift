import SwiftUI
import TerpyKit

// Per-phase lighting and presets / profile colour sections.

struct LightsPhaseContent: View {
    @Environment(\.theme) private var theme
    @Bindable var store: LightingStore
    @Binding var touched: LightsSection?

    var body: some View {
        let p = theme.palette
        let configured = store.phases.effects[store.editingPhase]
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            TToggle("Change with the heat phase",
                    isOn: Binding(get: { store.phasesEnabled }, set: { touched = .phases; store.setPhasesEnabled($0) }),
                    accessibilityID: "lights.phases")
            Text("Saved for \(store.activeProfileName). Terpy writes one colour to the lantern when a cycle enters each phase, nothing animates from the phone, and when the cycle ends the lantern goes back to how it was (or to your idle colour, if you set one). The lantern has to be on to show it.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            TSegmented(LightingPhase.allCases, selection: $store.editingPhase, groupLabel: "Heat phase") { ph in
                switch ph {
                case .idle: "Idle"
                case .preheat: "Heat"
                case .ready: "Ready"
                case .active: "Active"
                case .cooldown: "Cool"
                }
            }
            AdaptiveRow {
                LightingGradientStrip(colors: LightingDescriptions.colors(configured ?? store.phases.effect(for: store.editingPhase)))
                    .frame(width: 56, height: 28)
                Text(LightingDescriptions.summary(configured, phase: store.editingPhase,
                                                   fallback: store.phases.effect(for: store.editingPhase)))
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: Space.s)], spacing: Space.s) {
                TButton("Use current colour", systemImage: "arrow.down.circle", kind: .chip) {
                    touched = .phases
                    store.setPhaseEffect(store.currentEffect, for: store.editingPhase)
                }
                TButton(store.editingPhase == .idle ? "Leave alone" : "Same as idle", kind: .chip) {
                    touched = .phases
                    store.setPhaseEffect(nil, for: store.editingPhase)
                }
                if let configured {
                    // Loads into the picker without writing the lantern.
                    TButton("Edit in picker", systemImage: "slider.horizontal.3", kind: .chip) { store.load(configured, apply: false) }
                }
            }
            LightingResultNote(store: store, section: .phases, touched: touched)
        }
    }

    static func summary(_ store: LightingStore) -> String {
        store.phasesEnabled ? "On for \(store.activeProfileName)" : "Off"
    }
}

struct LightsPresetsContent: View {
    @Environment(\.theme) private var theme
    @Bindable var store: LightingStore
    @Binding var touched: LightsSection?
    @State private var naming = false
    @State private var name = ""
    @State private var deleting: LightingPreset?

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            if store.savedPresets.isEmpty {
                Text("Save the current colour, mood, brightness and phase set as a preset to reuse it.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
            }
            ForEach(store.savedPresets) { preset in
                HStack(spacing: Space.m) {
                    Button { touched = .presets; store.apply(preset) } label: {
                        HStack(spacing: Space.m) {
                            LightingGradientStrip(colors: LightingDescriptions.colors(preset.phases.effect(for: .idle)))
                                .frame(width: 44, height: 24)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(preset.name)
                                    .font(theme.type.body)
                                    .foregroundStyle(p.textPrimary)
                                Text(LightingDescriptions.summary(preset.phases.effect(for: .idle), phase: .idle, fallback: nil))
                                    .font(theme.type.caption)
                                    .foregroundStyle(p.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TTapStyle())
                    .accessibilityLabel("Apply preset \(preset.name)")
                    Button { deleting = preset } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(p.textSecondary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(TTapStyle())
                    .accessibilityLabel("Delete preset \(preset.name)")
                }
            }
            TButton("Save current as preset", systemImage: "square.and.arrow.down", fullWidth: true) {
                name = ""
                naming = true
            }
            if store.capability.supportsProfileColor {
                Divider().overlay(p.stroke)
                Text("Profile colour")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Text("The colour your device shows for \(store.activeProfileName) during its own heat animation. Separate from the lantern.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                TButton("Use as \(store.activeProfileName) colour", systemImage: "paintpalette", fullWidth: true) {
                    touched = .presets
                    store.writeProfileColor()
                }
                .disabled(!store.canWrite || store.heating)
                if store.canWrite && store.heating {
                    DisabledReason("Wait for the heat cycle to finish before changing the profile colour.")
                }
            }
            LightingResultNote(store: store, section: .presets, touched: touched)
        }
        .confirmationDialog("Delete this preset?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { preset in
            Button("Delete “\(preset.name)”", role: .destructive) {
                touched = .presets
                store.deletePreset(preset)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The saved colours and phase settings in it are removed. Your current lights don't change.")
        }
        .tSheet(isPresented: $naming, title: "Name this preset") {
            TextField("Preset name", text: $name)
                .font(theme.type.body)
                .foregroundStyle(theme.palette.textPrimary)
                .padding(Space.m)
                .frame(minHeight: 44)
                .themedSurface(.control)
                .submitLabel(.done)
                .onSubmit(save)
            TButton("Save preset", systemImage: "checkmark", kind: .primary, fullWidth: true, action: save)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    static func summary(_ store: LightingStore) -> String {
        store.savedPresets.isEmpty ? "None saved" : "\(store.savedPresets.count) saved"
    }

    private func save() {
        touched = .presets
        store.saveCurrentAsPreset(named: name)
        naming = false
    }
}
