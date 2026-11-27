import SwiftUI
import TerpyKit
import UIKit

/// Lighting Studio (§7.7, M6). Every device change goes through `LightingStore`, which routes
/// TerpyKit's lighting plans through `DeviceSession` with read-back. Works in Demo mode.
struct LightsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = model.device.lighting
        TScreen(id: "lights", title: "Lights", subtitle: "Lighting Studio") {
            LightingStatusCard(store: store)
            TSectionLabel(text: "Lantern")
            LightingLanternCard(store: store)
            TSectionLabel(text: "Studio")
            LightingStudioCard(store: store)
            TSectionLabel(text: "Looks")
            LightingLooksRow(store: store)
            CollectionUnlockedLooks(store: store)   // §5.4: looks unlocked in the Collection
            TSectionLabel(text: "Heat phases")
            LightingPhaseCard(store: store)
            TSectionLabel(text: "Saved presets")
            LightingPresetsCard(store: store)
        }
    }
}

// MARK: - Status

struct LightingStatusCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: LightingStore

    var body: some View {
        let p = theme.palette
        let first = store.colors.first ?? .white
        let dark = store.lantern.stealthOn && store.heating
        TCard {
            HStack(spacing: Space.l) {
                LightOrb(color: first.color, brightness: dark ? 0 : store.brightness / 100)
                    .frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(statusTitle)
                        .font(theme.type.title)
                        .foregroundStyle(p.textPrimary)
                    LightingGradientStrip(colors: store.colors)
                        .frame(height: 10)
                    HStack(spacing: Space.xs) {
                        TBadge(store.isProxy ? "Proxy lighting" : "Legacy lighting", systemImage: "cpu", tone: .neutral)
                        if store.busy { ProgressView().controlSize(.small).accessibilityLabel("Writing to device") }
                    }
                    HStack(spacing: Space.xs) {
                        TBadge(store.lantern.lanternOn ? "Lantern on" : "Lantern off",
                               systemImage: store.lantern.lanternOn ? "lightbulb.fill" : "lightbulb",
                               tone: store.lantern.lanternOn ? .accent : .neutral)
                        if store.lantern.stealthOn { TBadge("Stealth", systemImage: "eye.slash.fill", tone: .warning) }
                    }
                }
                Spacer(minLength: 0)
            }
            if let error = store.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(theme.type.callout)
                    .foregroundStyle(p.danger)
            } else if let note = store.note {
                Label(note, systemImage: "checkmark.circle")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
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
                    TButton("Retry now", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
                }
            }
            if !model.demoMode {
                TButton("Use Demo mode", systemImage: "play.circle", fullWidth: true) { model.setDemoMode(true) }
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
    @Bindable var store: LightingStore

    var body: some View {
        let p = theme.palette
        TCard {
            TToggle("Lantern", isOn: Binding(get: { store.lantern.lanternOn }, set: { store.setLantern($0) }),
                    accessibilityID: "lights.lantern")
                .disabled(!store.canWrite)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Auto-off")
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                TSegmented(LightingStore.autoOffChoices, selection: $store.autoOffMinutes) { m in
                    m < 60 ? "\(m)m" : "\(m / 60)h"
                }
                Text("Used the next time the lantern turns on.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            TSlider("Brightness", value: Binding(get: { store.brightness }, set: { store.setBrightness($0) }),
                    in: 5...100, step: 5) { "\(Int($0))%" }
                .disabled(!store.canWrite)
            TToggle("Stealth (LEDs off while heating)",
                    isOn: Binding(get: { store.lantern.stealthOn }, set: { store.setStealth($0) }),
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
                    store.cancelSunset(note: "Sunset fade cancelled.")
                }
            } else {
                TSegmented([15, 30, 60], selection: $store.sunsetMinutes) { "\($0) min" }
                TButton("Start sunset fade", systemImage: "sunset.fill", kind: .primary, fullWidth: true) {
                    store.startSunset()
                }
                .disabled(!store.canWrite || !store.lantern.lanternOn)
                Text("Dims the lantern every 30 s, then turns it off. Stops if the device disconnects or you change the light by hand. Keep Terpy open while it runs.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            if let note = store.sunsetNote {
                Text(note)
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
        }
    }
}

// MARK: - Studio (colors, moods)

struct LightingStudioCard: View {
    @Environment(\.theme) private var theme
    @Bindable var store: LightingStore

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
                TSegmented(LightingStore.EditorKind.allCases, selection: $store.kind) { $0.label }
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
                    systemImage: "lightbulb.fill", kind: .primary, fullWidth: true) { store.showOnLantern() }
                .disabled(!store.canWrite)
            if store.capability.supportsProfileColor {
                TButton("Use as \(store.activeProfileName) color", systemImage: "paintpalette", fullWidth: true) {
                    store.writeProfileColor()
                }
                .disabled(!store.canWrite || store.heating)
            }
        }
    }

    private var customBinding: Binding<Color> {
        Binding(get: { (store.colors[safe: store.selectedColor] ?? .white).color },
                set: { store.setColor(LightColor($0), at: store.selectedColor) })
    }

    private var colorSlots: some View {
        let p = theme.palette
        let minimum = store.kind == .mood ? store.mood.minimumColors : 1
        return HStack(spacing: Space.m) {
            ForEach(Array(store.colors.enumerated()), id: \.offset) { i, c in
                let selected = i == store.selectedColor
                Button { store.selectedColor = i; Haptics.selection() } label: {
                    Circle()
                        .fill(c.color)
                        .frame(width: 36, height: 36)
                        .overlay(Circle().stroke(p.stroke, lineWidth: theme.surface == .sticker ? 3 : 1))
                        .padding(Space.xs)
                        .overlay(Circle().stroke(selected ? p.accentText : .clear, lineWidth: 2))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Color \(i + 1), \(c.hex)")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if store.colors.count < store.capability.maxColors {
                iconButton("plus", label: "Add a color") { store.addColor() }
            }
            if store.colors.count > minimum {
                iconButton("minus", label: "Remove the selected color") { store.removeColor(at: store.selectedColor) }
            }
            Spacer(minLength: 0)
        }
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(theme.symbolWeight))
                .foregroundStyle(theme.palette.textPrimary)
                .frame(width: 44, height: 44)
                .themedSurface(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var paletteGrid: some View {
        let p = theme.palette
        let current = store.colors[safe: store.selectedColor]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.m), count: 4), spacing: Space.m) {
            ForEach(Self.palette, id: \.self) { swatch in
                let selected = swatch.color == current
                Button {
                    store.setColor(swatch.color, at: store.selectedColor)
                    Haptics.selection()
                } label: {
                    Circle()
                        .fill(swatch.color.color)
                        .frame(width: 44, height: 44)
                        .overlay(Circle().stroke(p.stroke, lineWidth: theme.surface == .sticker ? 3 : 1))
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.black))
                                    .foregroundStyle(Color(hex: 0x101010))
                            }
                        }
                        .padding(Space.xs)
                        .overlay(Circle().stroke(selected ? p.accentText : .clear, lineWidth: 2))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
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
                    Haptics.selection()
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

    var body: some View {
        let p = theme.palette
        ScrollView(.horizontal) {
            HStack(spacing: Space.m) {
                ForEach(LightingLook.builtIns) { look in
                    let selected = store.lookID == look.id
                    Button { store.selectLook(look); Haptics.selection() } label: {
                        VStack(spacing: Space.xs) {
                            LightingGradientStrip(colors: look.colors)
                                .frame(width: 72, height: 40)
                                .overlay(Capsule().stroke(selected ? p.accentText : p.stroke, lineWidth: selected ? 2 : 1))
                            Text(look.name)
                                .font(theme.type.caption)
                                .foregroundStyle(selected ? p.accentText : p.textSecondary)
                                .lineLimit(1)
                        }
                        .frame(minWidth: 76, minHeight: 44)
                    }
                    .buttonStyle(.plain)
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

    var body: some View {
        let p = theme.palette
        let configured = store.phases.effects[store.editingPhase]
        TCard {
            TToggle("Change with the heat phase",
                    isOn: Binding(get: { store.phasesEnabled }, set: { store.setPhasesEnabled($0) }),
                    accessibilityID: "lights.phases")
            Text("Saved for \(store.activeProfileName). Terpy writes one color when the cycle enters each phase; nothing animates from the phone.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
            TSegmented(LightingPhase.allCases, selection: $store.editingPhase) { ph in
                switch ph {
                case .idle: "Idle"
                case .preheat: "Heat"
                case .ready: "Ready"
                case .active: "Active"
                case .cooldown: "Cool"
                }
            }
            HStack(spacing: Space.m) {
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
                    store.setPhaseEffect(store.currentEffect, for: store.editingPhase)
                }
                TButton(store.editingPhase == .idle ? "Leave alone" : "Same as idle", kind: .chip) {
                    store.setPhaseEffect(nil, for: store.editingPhase)
                }
                if let configured {
                    TButton("Edit in studio", systemImage: "slider.horizontal.3", kind: .chip) { store.load(configured) }
                }
            }
        }
    }
}

// MARK: - Presets

struct LightingPresetsCard: View {
    @Environment(\.theme) private var theme
    var store: LightingStore
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        let p = theme.palette
        TCard {
            if store.savedPresets.isEmpty {
                Text("Save the studio's colors, mood, brightness and phase set as a preset to reuse it.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
            }
            ForEach(store.savedPresets) { preset in
                HStack(spacing: Space.m) {
                    Button { store.apply(preset) } label: {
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
                    .buttonStyle(.plain)
                    .accessibilityLabel("Apply preset \(preset.name)")
                    Button { store.deletePreset(preset) } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(p.textSecondary)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Delete preset \(preset.name)")
                }
            }
            TButton("Save current as preset", systemImage: "square.and.arrow.down", fullWidth: true) {
                name = ""
                naming = true
            }
        }
        .tSheet(isPresented: $naming, title: "Name this preset") {
            TextField("Preset name", text: $name)
                .font(theme.type.body)
                .foregroundStyle(theme.palette.textPrimary)
                .padding(Space.m)
                .themedSurface(.control)
                .submitLabel(.done)
                .onSubmit(save)
            TButton("Save preset", systemImage: "checkmark", kind: .primary, fullWidth: true, action: save)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func save() {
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
        Capsule()
            .fill(LinearGradient(colors: cs.count == 1 ? [cs[0], cs[0]] : cs, startPoint: .leading, endPoint: .trailing))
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
