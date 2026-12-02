import SwiftUI
import TerpyKit

/// The hero of the Lights screen: the lantern's colour as the device reports it (or as last sent, said
/// plainly), the big On/Off switch, brightness, the state of the last write with retry, and a small
/// stealth switch. Everything else on the screen is quieter than this.
struct LanternHero: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Bindable var store: LightingStore
    var openWrites: () -> Void

    var body: some View {
        let p = theme.palette
        TCard {
            LanternDisplay(colors: store.shownColors, on: store.lantern.lanternOn, brightness: store.brightness / 100,
                           truth: store.canWrite ? store.colorTruth : .unknown, applying: store.applyState == .applying)
                .frame(maxWidth: .infinity)
            truthLine
            LanternSwitch(isOn: store.lantern.lanternOn, enabled: store.canWrite && !store.heating) { store.setLantern($0) }
            TSlider("Brightness", value: Binding(get: { store.brightness }, set: { store.setBrightness($0) }),
                    in: 5...100, step: 5) { "\(Int($0))%" }
                .disabled(!store.canWrite)
            applyLine
            ForEach(store.warnings, id: \.self) { w in
                Label(w, systemImage: "info.circle")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TToggle("Stealth", isOn: Binding(get: { store.lantern.stealthOn }, set: { store.setStealth($0) }),
                    accessibilityID: "lights.stealth")
                .disabled(!store.canWrite)
            Text("LEDs stay dark while heating. Stealth and the lantern can't both be on.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
            if let reason = disabledReason { DisabledReason(reason) }
        }
        .accessibilityElement(children: .contain)
    }

    private var isFailed: Bool {
        if case .failed = store.applyState { return true }
        return false
    }

    private var disabledReason: String? {
        if !store.canWrite {
            return model.device.isConnected ? "The device is busy, so the lantern controls wait."
                                            : "Not connected: the lantern controls are off."
        }
        if store.heating { return "A heat cycle is running. Only per-phase lighting writes until it ends." }
        return nil
    }

    /// What the big display is showing, in words (never colour alone).
    private var truthLine: some View {
        let p = theme.palette
        let (symbol, text): (String, String) = {
            guard store.canWrite else { return ("wifi.slash", "Not connected. Showing nothing from the device.") }
            switch store.colorTruth {
            case .confirmed: return ("checkmark.seal.fill", store.lantern.lanternOn ? "Colour on the device: \(LightColorName.name(store.shownColors))" : "Lantern is off. Last colour on the device: \(LightColorName.name(store.shownColors))")
            case .sentUnconfirmed: return ("questionmark.circle", "Sent, not confirmed: \(LightColorName.name(store.shownColors)). The device took it but won't say what it shows.")
            case .unknown: return ("circle.dashed", "Colour unknown. Pick one below and Terpy sends it to the lantern.")
            }
        }()
        return Label(text, systemImage: symbol)
            .font(theme.type.callout)
            .foregroundStyle(store.colorTruth == .confirmed && store.canWrite ? p.textPrimary : p.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("lights.truth")
    }

    /// Applying / confirmed / failed, with the retry that belongs to it.
    @ViewBuilder private var applyLine: some View {
        let p = theme.palette
        switch store.applyState {
        case .idle:
            EmptyView()
        case .applying:
            HStack(spacing: Space.s) {
                TLoader(small: true)
                Text("Sending to the lantern…").font(theme.type.callout).foregroundStyle(p.textSecondary)
            }
            .accessibilityElement(children: .combine)
        case .confirmed:
            Label(store.note ?? "Confirmed by the device", systemImage: "checkmark.circle.fill")
                .font(theme.type.callout).foregroundStyle(p.success)
        case .sentUnconfirmed:
            VStack(alignment: .leading, spacing: Space.s) {
                Label("Sent. Check the lantern by eye; the device can't read this colour back.", systemImage: "questionmark.circle")
                    .font(theme.type.callout).foregroundStyle(p.warning)
                    .fixedSize(horizontal: false, vertical: true)
                AdaptiveRow(spacing: Space.s) {
                    TButton("Try another format", systemImage: "arrow.triangle.2.circlepath", kind: .chip) { store.retry() }
                    TButton("Test lantern", systemImage: "wand.and.stars", kind: .chip, action: openWrites)
                }
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: Space.s) {
                Label(message, systemImage: "xmark.octagon.fill")
                    .font(theme.type.callout).foregroundStyle(p.danger)
                    .fixedSize(horizontal: false, vertical: true)
                AdaptiveRow(spacing: Space.s) {
                    TButton("Retry", systemImage: "arrow.clockwise", kind: .chip) { store.retry() }
                    TButton("See last writes", systemImage: "list.bullet", kind: .chip, action: openWrites)
                }
            }
        }
        if let error = store.error, !isFailed {
            TNote(error, tone: .error) { store.error = nil }
        }
    }
}

/// The big On/Off control. A switch that says what it is in words and a glyph, 56 pt tall.
struct LanternSwitch: View {
    @Environment(\.theme) private var theme
    var isOn: Bool
    var enabled: Bool
    var set: (Bool) -> Void

    var body: some View {
        TButton(isOn ? "Lantern on" : "Lantern off", systemImage: isOn ? "lightbulb.fill" : "lightbulb",
                kind: isOn ? .primary : .secondary, fullWidth: true) { set(!isOn) }
            .disabled(!enabled)
            .accessibilityLabel("Lantern")
            .accessibilityValue(isOn ? "On" : "Off")
            .accessibilityHint(isOn ? "Double tap to turn the lantern off" : "Double tap to turn the lantern on")
            .accessibilityAddTraits(.isToggle)
            .accessibilityIdentifier("lights.lantern")
    }
}

/// The large colour display. Solid ring = the device said so; dashed ring = sent, not confirmed;
/// dotted ring with a question mark = unknown. Off dims the colour and shows a power glyph.
struct LanternDisplay: View {
    @Environment(\.theme) private var theme
    var colors: [LightColor]
    var on: Bool
    var brightness: Double
    var truth: LightingStore.ColorTruth
    var applying: Bool

    private var fill: [Color] {
        let cs = colors.map(\.color)
        return cs.count == 1 ? [cs[0], cs[0]] : cs
    }

    private var dash: [CGFloat] {
        switch truth {
        case .confirmed: []
        case .sentUnconfirmed: [8, 6]
        case .unknown: [2, 6]
        }
    }

    var body: some View {
        let p = theme.palette
        let level = on ? max(0.25, brightness) : 0.12
        Group {
            if theme.surface == .plate {
                Rectangle()
                    .fill(colors.isEmpty ? AnyShapeStyle(p.track) : AnyShapeStyle(LinearGradient(colors: fill, startPoint: .leading, endPoint: .trailing)))
                    .opacity(colors.isEmpty ? 1 : level)
                    .frame(height: 120)   // space-ok: display geometry
                    .overlay(Rectangle().stroke(p.textPrimary, style: StrokeStyle(lineWidth: theme.shape.outline, dash: dash)))
                    .overlay { glyph }
            } else {
                ZStack {
                    Circle().fill(p.track)
                    if !colors.isEmpty {
                        Circle()
                            .fill(RadialGradient(colors: [(colors.first?.color ?? .clear).opacity(0.55 * level), .clear],
                                                 center: .center, startRadius: 40, endRadius: 150))   // space-ok: glow geometry
                            .blur(radius: 6)   // space-ok: glow geometry
                    }
                    Circle()
                        .fill(colors.isEmpty ? AnyShapeStyle(p.surface) : AnyShapeStyle(LinearGradient(colors: fill, startPoint: .topLeading, endPoint: .bottomTrailing)))
                        .opacity(colors.isEmpty ? 1 : level)
                        .padding(Space.xl)
                    Circle()
                        .stroke(p.textPrimary.opacity(0.85), style: StrokeStyle(lineWidth: 3, dash: dash))   // space-ok: ring geometry
                        .padding(Space.l)
                    glyph
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 260)   // space-ok: hero size cap
            }
        }
        .opacity(applying ? 0.7 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Lantern colour")
        .accessibilityValue(valueText)
    }

    /// Centre glyph: the state in a shape, so it never depends on the colour.
    @ViewBuilder private var glyph: some View {
        let p = theme.palette
        if colors.isEmpty {
            Image(systemName: "questionmark").font(theme.type.title).foregroundStyle(p.textSecondary)
        } else if !on {
            Image(systemName: "power").font(theme.type.title).foregroundStyle(p.textPrimary)
        } else if truth == .sentUnconfirmed {
            Image(systemName: "questionmark").font(theme.type.title).foregroundStyle(p.textPrimary)
                .shadow(color: p.background, radius: 2)   // space-ok: legibility halo
        }
    }

    private var valueText: String {
        let name = LightColorName.name(colors)
        let state = on ? "on" : "off"
        switch truth {
        case .confirmed: return "\(name), \(state), confirmed by the device"
        case .sentUnconfirmed: return "\(name), \(state), sent but not confirmed"
        case .unknown: return colors.isEmpty ? "Unknown, \(state)" : "\(name), \(state), not confirmed"
        }
    }
}
