import SwiftUI
import TerpyKit
import UIKit

/// Lighting Studio (§7.7, M6). Every device change goes through `LightingStore`, which routes
/// TerpyKit's lighting plans through `DeviceSession` with read-back. Works in Demo mode.
struct LightsView: View {
    @Environment(AppModel.self) private var model
    /// The card whose control wrote last, so the result shows there and not only at the top of the page.
    @State private var touched: LightsSection?

    var body: some View {
        let store = model.device.lighting
        TScreen(id: "lights", title: "Lights", subtitle: "Lighting Studio", showsGear: true, mode: .laboratory) {
            LightingStatusCard(store: store, touched: touched)
            TSectionLabel(text: "Lantern")
            LightingLanternCard(store: store, touched: $touched)
            TSectionLabel(text: "Studio")
            LightingStudioCard(store: store, touched: $touched)
            TSectionLabel(text: "Looks")
            LightingLooksRow(store: store, touched: $touched)
            LightingResultNote(store: store, section: .looks, touched: touched)
            CollectionUnlockedLooks(store: store)   // §5.4: looks unlocked in the Collection
            TSectionLabel(text: "Heat phases")
            LightingPhaseCard(store: store, touched: $touched)
            TSectionLabel(text: "Saved presets")
            LightingPresetsCard(store: store, touched: $touched)
        }
    }
}

/// Which card a Lights write came from.
enum LightsSection: Hashable { case lantern, studio, looks, phases, presets }

/// The result of the last Lights write (or its error), shown inside the card whose control caused it.
/// Icon + words; errors can be dismissed.
struct LightingResultNote: View {
    var store: LightingStore
    var section: LightsSection
    var touched: LightsSection?

    var body: some View {
        if touched == section {
            if let error = store.error {
                TNote(error, tone: .error) { store.error = nil }
            } else if let note = store.note {
                TNote(note, tone: .info)
            }
        }
    }
}

/// Spoken names for light colours, so VoiceOver says "Orange", not "#ff8a3d".
enum LightColorName {
    static func name(_ c: LightColor) -> String {
        let r = Double(c.r) / 255, g = Double(c.g) / 255, b = Double(c.b) / 255
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        let s = mx == 0 ? 0 : d / mx
        if mx < 0.12 { return "Black" }
        if s < 0.12 { return mx > 0.85 ? "White" : (mx > 0.45 ? "Gray" : "Dark gray") }
        var h = 0.0
        if d > 0 {
            if mx == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == g { h = 60 * ((b - r) / d + 2) }
            else { h = 60 * ((r - g) / d + 4) }
        }
        if h < 0 { h += 360 }
        let base: String
        switch h {
        case ..<15: base = "Red"
        case ..<40: base = "Orange"
        case ..<65: base = "Yellow"
        case ..<165: base = "Green"
        case ..<200: base = "Cyan"
        case ..<255: base = "Blue"
        case ..<290: base = "Violet"
        case ..<340: base = "Pink"
        default: base = "Red"
        }
        if mx < 0.5 { return "Dark " + base.lowercased() }
        if s < 0.45 { return "Pale " + base.lowercased() }
        return base
    }
}

// MARK: - Status

struct LightingStatusCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: LightingStore
    /// When a card below owns the last result, it shows there; unattributed ones (connection, preview) show here.
    var touched: LightsSection? = nil

    var body: some View {
        let p = theme.palette
        let first = store.colors.first ?? .white
        let dark = store.lantern.stealthOn && store.heating
        TCard {
            AdaptiveRow(spacing: Space.l) {
                LightOrb(color: first.color, brightness: dark ? 0 : store.brightness / 100)
                    .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(statusTitle)
                        .font(theme.type.title)
                        .foregroundStyle(p.textPrimary)
                    LightingGradientStrip(colors: store.colors)
                        .frame(height: 10)
                    AdaptiveRow(spacing: Space.xs) {
                        TBadge(store.isProxy ? "Proxy lighting" : "Legacy lighting", systemImage: "cpu", tone: .neutral)
                        if store.busy { TLoader(small: true).accessibilityLabel("Writing to device") }
                    }
                    AdaptiveRow(spacing: Space.xs) {
                        TBadge(store.lantern.lanternOn ? "Lantern on" : "Lantern off",
                               systemImage: store.lantern.lanternOn ? "lightbulb.fill" : "lightbulb",
                               tone: store.lantern.lanternOn ? .accent : .neutral)
                        if store.lantern.stealthOn { TBadge("Stealth", systemImage: "eye.slash.fill", tone: .warning) }
                    }
                }
                Spacer(minLength: 0)
            }
            if touched == nil {
                if let error = store.error {
                    TNote(error, tone: .error) { store.error = nil }
                } else if let note = store.note {
                    TNote(note, tone: .info)
                }
            }
            offlineActions
        }
        .accessibilityElement(children: .contain)
    }

    /// N1 U5: the same way back Home offers (Retry / Demo), and a retry after a failed write.
    @ViewBuilder private var offlineActions: some View {
        let dev = model.device
        if !model.deviceAvailable {
            if case .device(_) = dev.source {
                Text(dev.link.detail ?? "Wake your \(dev.deviceName) with a button press; Terpy connects when it's in range.")
                    .font(theme.type.callout)
                    .foregroundStyle(theme.palette.textSecondary)
                if dev.link != .keyMissing {
                    TButton("Retry connection", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
                }
            }
            if !model.demoMode {
                TButton("Try Demo mode", systemImage: "play.circle", fullWidth: true) { model.setDemoMode(true) }
            } else if dev.link.detail != nil {
                TButton("Restart Demo", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
            }
        } else if store.error != nil {
            TButton("Try again", systemImage: "arrow.clockwise", fullWidth: true) { store.retry() }
                .accessibilityHint("Clears the error and reads the device's lighting again")
        }
    }

    private var statusTitle: String {
        if !store.canWrite { return model.device.isConnected ? "Device busy" : "Not connected" }
        return model.device.isDemo ? "Demo Proxy" : model.device.deviceName
    }
}

// MARK: - Lantern, brightness, stealth, sunset

struct LightingLanternCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Bindable var store: LightingStore
    @Binding var touched: LightsSection?

    var body: some View {
        let p = theme.palette
        TCard {
            TToggle("Lantern", isOn: Binding(get: { store.lantern.lanternOn }, set: { touched = .lantern; store.setLantern($0) }),
                    accessibilityID: "lights.lantern")
                .disabled(!store.canWrite)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Auto-off")
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                TSegmented(LightingStore.autoOffChoices, selection: $store.autoOffMinutes, groupLabel: "Auto-off") { m in
                    m < 60 ? "\(m)m" : "\(m / 60)h"
                }
                Text("Used the next time the lantern turns on.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            TSlider("Brightness", value: Binding(get: { store.brightness }, set: { touched = .lantern; store.setBrightness($0) }),
                    in: 5...100, step: 5) { "\(Int($0))%" }
                .disabled(!store.canWrite)
            TToggle("Stealth (LEDs off while heating)",
                    isOn: Binding(get: { store.lantern.stealthOn }, set: { touched = .lantern; store.setStealth($0) }),
                    accessibilityID: "lights.stealth")
                .disabled(!store.canWrite)
            Text("Stealth and the lantern can't both be on: turning one on turns the other off.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)

            Divider().overlay(p.stroke)
            Text("Sunset fade")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            if let run = store.sunset {
                Text("Dimming from \(run.startPercent)% to off by \(run.endsAt.formatted(date: .omitted, time: .shortened)) · now \(run.currentPercent)%")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                TButton("Cancel fade", systemImage: "xmark", kind: .destructive, fullWidth: true) {
                    touched = .lantern
                    store.cancelSunset(note: "Sunset fade cancelled.")
                }
            } else {
                TSegmented([15, 30, 60], selection: $store.sunsetMinutes, groupLabel: "Sunset length") { "\($0) min" }
                TButton("Start sunset fade", systemImage: "sunset.fill", kind: .primary, fullWidth: true) {
                    touched = .lantern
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
            if !store.canWrite {
                DisabledReason(model.device.isConnected ? "The device is busy, so the lantern controls wait."
                                                       : "Not connected: the lantern controls are off. Retry or try Demo mode at the top.")
            }
            LightingResultNote(store: store, section: .lantern, touched: touched)
        }
    }
}

// MARK: - Studio (colors, moods)

struct LightingStudioCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Bindable var store: LightingStore
    @Binding var touched: LightsSection?

    struct Swatch: Hashable {
        var name: String
        var color: LightColor
        init(_ name: String, _ hex: String) { self.name = name; self.color = LightColor(hex: hex) ?? .white }
    }

    static let palette: [Swatch] = [
        Swatch("Ice", "#7fe3ff"), Swatch("Ember", "#ff8a3d"), Swatch("Gold", "#ffc46b"), Swatch("Mint", "#5be49b"),
        Swatch("Violet", "#9b8cff"), Swatch("Rose", "#ff5c8a"), Swatch("Red", "#ff3b30"), Swatch("White", "#f4f1ea"),
    ]

    var body: some View {
        let p = theme.palette
        TCard {
            if store.isProxy {
                TSegmented(LightingStore.EditorKind.allCases, selection: $store.kind, groupLabel: "Editor") { $0.label }
            }
            Text(store.isProxy ? "Colors (up to \(store.capability.maxColors))" : "Color")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            colorSlots
            paletteGrid
            ColorPicker("Custom color", selection: customBinding, supportsOpacity: false)
                .font(theme.type.body)
                .foregroundStyle(p.textPrimary)

            if store.isProxy, store.kind == .mood { moodControls }
            if !store.isProxy { legacyControls }

            if store.isProxy {
                TToggle("Inhale-reactive glow", isOn: $store.inhaleReactive)
                TToggle("Live preview on the device", isOn: $store.livePreview)
                if store.livePreview && store.heating {
                    Text("Preview pauses during a heat cycle.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }

            TButton(store.lantern.lanternOn ? "Show on lantern" : "Turn lantern on with this",
                    systemImage: "lightbulb.fill", kind: .primary, fullWidth: true) { touched = .studio; store.showOnLantern() }
                .disabled(!store.canWrite)
            if !store.canWrite {
                DisabledReason(model.device.isConnected ? "The device is busy. Try again in a moment."
                                                       : "Not connected, so colors can't be shown on the device. Retry or try Demo mode at the top.")
            }
            if store.capability.supportsProfileColor {
                TButton("Use as \(store.activeProfileName) color", systemImage: "paintpalette", fullWidth: true) {
                    touched = .studio
                    store.writeProfileColor()
                }
                .disabled(!store.canWrite || store.heating)
                if store.canWrite && store.heating {
                    DisabledReason("Wait for the heat cycle to finish before changing the profile color.")
                }
            }
            LightingResultNote(store: store, section: .studio, touched: touched)
        }
    }

    private var customBinding: Binding<Color> {
        Binding(get: { (store.colors[safe: store.selectedColor] ?? .white).color },
                set: { touched = .studio; store.setColor(LightColor($0), at: store.selectedColor) })
    }

    private var colorSlots: some View {
        let p = theme.palette
        let minimum = store.kind == .mood ? store.mood.minimumColors : 1
        // Wraps onto a second line instead of running off the card (6 colours + add + remove > 318 pt).
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: Space.s)], alignment: .leading, spacing: Space.s) {
            ForEach(Array(store.colors.enumerated()), id: \.offset) { i, c in
                let selected = i == store.selectedColor
                Button { store.selectedColor = i } label: {
                    theme.featureCapsule
                        .fill(c.color)
                        .frame(width: 36, height: 36)   // space-ok: swatch inside a 44 pt target
                        .overlay(theme.featureCapsule.stroke(theme.surface == .plate ? p.textSecondary : p.stroke, lineWidth: theme.surface == .sticker ? 3 : 1))
                        .padding(Space.xs)
                        .overlay(theme.featureCapsule.stroke(selected ? p.accentText : .clear, lineWidth: 2))
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(theme.type.caption.weight(.black))
                                    .foregroundStyle(theme.surface == .plate ? p.textPrimary : Color(hex: 0x101010))
                                    .background(theme.surface == .plate ? p.background : .clear)
                            }
                        }
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(TTapStyle())
                .accessibilityLabel("Color \(i + 1), \(LightColorName.name(c))")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if store.colors.count < store.capability.maxColors {
                iconButton("plus", label: "Add a color") { touched = .studio; store.addColor() }
            }
            if store.colors.count > minimum {
                iconButton("minus", label: "Remove the selected color") { touched = .studio; store.removeColor(at: store.selectedColor) }
            }
        }
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(theme.type.body.weight(theme.symbolWeight))
                .foregroundStyle(theme.palette.textPrimary)
                .frame(width: 44, height: 44)
                .themedSurface(.circle)
        }
        .buttonStyle(TTapStyle())
        .accessibilityLabel(label)
    }

    private var paletteGrid: some View {
        let p = theme.palette
        let current = store.colors[safe: store.selectedColor]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.m), count: 4), spacing: Space.m) {
            ForEach(Self.palette, id: \.self) { swatch in
                let selected = swatch.color == current
                Button {
                    touched = .studio
                    store.setColor(swatch.color, at: store.selectedColor)
                } label: {
                    theme.featureCapsule
                        .fill(swatch.color.color)
                        .frame(width: 44, height: 44)
                        .overlay(theme.featureCapsule.stroke(theme.surface == .plate ? p.textSecondary : p.stroke, lineWidth: theme.surface == .sticker ? 3 : 1))
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(theme.type.body.weight(.black))
                                    .foregroundStyle(theme.surface == .plate ? p.textPrimary : Color(hex: 0x101010))
                                    .background(theme.surface == .plate ? p.background : .clear)
                            }
                        }
                        .padding(Space.xs)
                        .overlay(theme.featureCapsule.stroke(selected ? p.accentText : .clear, lineWidth: 2))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TTapStyle())
                .accessibilityLabel(swatch.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var moodControls: some View {
        let p = theme.palette
        Text("Mood")
            .font(theme.type.headline)
            .foregroundStyle(p.textPrimary)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.s)], spacing: Space.s) {
            ForEach(store.capability.availableMoods, id: \.self) { m in
                TButton(m.displayName, kind: .chip, isSelected: m == store.mood) {
                    store.mood = m
                }
            }
        }
        Text("Runs on the device itself, so it keeps going when Terpy is closed.")
            .font(theme.type.caption)
            .foregroundStyle(p.textSecondary)
        TSlider("Tempo", value: $store.tempo, in: 0...1, step: 0.05) { "\(Int(($0 * 100).rounded()))%" }
        if let range = store.mood.densityRange {
            TSlider("Density", value: $store.density, in: range, step: 1) { "\(Int($0))" }
        }
    }

    @ViewBuilder private var legacyControls: some View {
        Text("Mode")
            .font(theme.type.headline)
            .foregroundStyle(theme.palette.textPrimary)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: Space.s)], spacing: Space.s) {
            ForEach(store.capability.legacyModes, id: \.self) { m in
                TButton(m.displayName, kind: .chip, isSelected: m == store.legacyMode) { store.legacyMode = m }
            }
        }
    }
}

// MARK: - Looks

struct LightingLooksRow: View {
    @Environment(\.theme) private var theme
    var store: LightingStore
    @Binding var touched: LightsSection?

    var body: some View {
        let p = theme.palette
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
    }
}

// MARK: - Per-phase

struct LightingPhaseCard: View {
    @Environment(\.theme) private var theme
    @Bindable var store: LightingStore
    @Binding var touched: LightsSection?

    var body: some View {
        let p = theme.palette
        let configured = store.phases.effects[store.editingPhase]
        TCard {
            TToggle("Change with the heat phase",
                    isOn: Binding(get: { store.phasesEnabled }, set: { touched = .phases; store.setPhasesEnabled($0) }),
                    accessibilityID: "lights.phases")
            Text("Saved for \(store.activeProfileName). Terpy writes one color when the cycle enters each phase; nothing animates from the phone.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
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
                TButton("Use studio", systemImage: "arrow.down.circle", kind: .chip) {
                    touched = .phases
                    store.setPhaseEffect(store.currentEffect, for: store.editingPhase)
                }
                TButton(store.editingPhase == .idle ? "Leave alone" : "Same as idle", kind: .chip) {
                    touched = .phases
                    store.setPhaseEffect(nil, for: store.editingPhase)
                }
                if let configured {
                    TButton("Edit in studio", systemImage: "slider.horizontal.3", kind: .chip) { store.load(configured) }
                }
            }
            LightingResultNote(store: store, section: .phases, touched: touched)
        }
    }
}

// MARK: - Presets

struct LightingPresetsCard: View {
    @Environment(\.theme) private var theme
    var store: LightingStore
    @Binding var touched: LightsSection?
    @State private var naming = false
    @State private var name = ""
    @State private var deleting: LightingPreset?

    var body: some View {
        let p = theme.palette
        TCard {
            if store.savedPresets.isEmpty {
                Text("Save the studio's colors, mood, brightness and phase set as a preset to reuse it.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .environment(\.screenMode, .ritual)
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

    private func save() {
        touched = .presets
        store.saveCurrentAsPreset(named: name)
        naming = false
    }
}

// MARK: - Shared pieces

/// A capsule showing a palette left to right (a still preview; no animation).
struct LightingGradientStrip: View {
    @Environment(\.theme) private var theme
    var colors: [LightColor]

    var body: some View {
        let cs = colors.isEmpty ? [theme.palette.track] : colors.map(\.color)
        Group {
            if theme.surface == .plate {
                HStack(spacing: 0) {
                    ForEach(cs.indices, id: \.self) { i in Rectangle().fill(cs[i]) }
                }
                .overlay(Rectangle().stroke(theme.palette.textSecondary, lineWidth: theme.shape.hairline))
            } else {
                theme.featureCapsule
                    .fill(LinearGradient(colors: cs.count == 1 ? [cs[0], cs[0]] : cs, startPoint: .leading, endPoint: .trailing))
            }
        }
        .accessibilityHidden(true)
    }
}

enum LightingDescriptions {
    static func colors(_ e: LightingEffect?) -> [LightColor] {
        switch e {
        case .solid(let c, _): c
        case .mood(let m): m.colors
        case .legacy(let c, _): [c]
        case .off, nil: []
        }
    }

    static func summary(_ e: LightingEffect?, phase: LightingPhase, fallback: LightingEffect?) -> String {
        switch e {
        case .solid(let c, let inhale): return (c.count == 1 ? "Still color" : "Still gradient, \(c.count) colors") + (inhale ? " · inhale glow" : "")
        case .mood(let m): return "\(m.mood.displayName) mood · tempo \(Int((m.tempo * 100).rounded()))%"
        case .legacy(_, let mode): return "\(mode.displayName) (legacy)"
        case .off: return "Off"
        case nil:
            if phase == .idle { return "Leave the device's lighting alone" }
            return fallback == nil ? "Same as idle (nothing set)" : "Same as idle"
        }
    }
}

/// Procedural preview of the device glow (no product imagery).
struct LightOrb: View {
    @Environment(\.theme) private var theme
    var color: Color
    var brightness: Double

    var body: some View {
        Group {
            if theme.surface == .plate {
                VStack(spacing: Space.s) {
                    Rectangle().fill(color)
                        .frame(width: 44, height: 32)
                        .overlay(Rectangle().stroke(theme.palette.textSecondary, lineWidth: theme.shape.hairline))
                    TMeter(fraction: brightness, height: 8, emptyShowsMin: false)
                }
                .padding(Space.s)
            } else {
                legacyOrb
            }
        }
        .accessibilityHidden(true)
    }

    private var legacyOrb: some View {
        ZStack {
            Circle()
                .fill(theme.palette.track)
            Circle()
                .fill(RadialGradient(colors: [color.opacity(0.95 * brightness), color.opacity(0.25 * brightness), .clear],
                                     center: .center, startRadius: 4, endRadius: 50))
                .blur(radius: 2)
            Circle()
                .stroke(color.opacity(0.4 + 0.6 * brightness), lineWidth: 3)
                .padding(Space.m)
        }
        .accessibilityHidden(true)
    }
}

extension LightColor {
    var color: Color { Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255) }

    /// From a SwiftUI color (the system color picker), clamped to 8-bit sRGB.
    init(_ color: Color) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
        self.init(clamping: Double(r) * 255, Double(g) * 255, Double(b) * 255)
    }
}

fileprivate extension Array {
    /// nil instead of a crash for an out-of-range index.
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
