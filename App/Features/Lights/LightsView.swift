import SwiftUI

/// Lighting studio shell (§7.7). Values are local until M6 wires the device encoders.
struct LightsView: View {
    @Environment(\.theme) private var theme
    @State var phase: DialPhase = .ready
    @State var colors: [DialPhase: UInt32] = [
        .idle: 0x7FE3FF, .preheat: 0xFFC46B, .ready: 0x5BE49B, .active: 0xFF8A3D, .cooldown: 0x9B8CFF,
    ]
    @State var brightness: Double = 70
    @State var stealth = false

    struct Swatch: Hashable, Sendable {
        var name: String
        var hex: UInt32
    }

    static let swatches: [Swatch] = [
        Swatch(name: "Ice", hex: 0x7FE3FF), Swatch(name: "Ember", hex: 0xFF8A3D),
        Swatch(name: "Gold", hex: 0xFFC46B), Swatch(name: "Mint", hex: 0x5BE49B),
        Swatch(name: "Violet", hex: 0x9B8CFF), Swatch(name: "Rose", hex: 0xFF5C8A),
        Swatch(name: "Red", hex: 0xFF3B30), Swatch(name: "White", hex: 0xF4F1EA),
    ]

    var body: some View {
        let p = theme.palette
        let current = colors[phase] ?? 0xFFFFFF
        TScreen(id: "lights", title: "Lights", subtitle: "Color for every heat phase") {
            TCard {
                HStack(spacing: 18) {
                    LightOrb(color: Color(hex: current), brightness: stealth ? 0 : brightness / 100)
                        .frame(width: 96, height: 96)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(phase.label)
                            .font(theme.type.title)
                            .foregroundStyle(p.textPrimary)
                        Text(Self.swatches.first { $0.hex == current }?.name ?? "Custom")
                            .font(theme.type.callout)
                            .foregroundStyle(p.textSecondary)
                        TBadge(stealth ? "Stealth on" : "\(Int(brightness))% bright",
                               systemImage: stealth ? "eye.slash.fill" : "sun.max.fill",
                               tone: stealth ? .warning : .neutral)
                    }
                    Spacer(minLength: 0)
                }
            }

            TSectionLabel(text: "Phase")
            TSegmented(DialPhase.allCases, selection: $phase) { ph in
                switch ph {
                case .idle: "Idle"
                case .preheat: "Heat"
                case .ready: "Ready"
                case .active: "Active"
                case .cooldown: "Cool"
                }
            }

            TCard {
                Text("Color")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                    ForEach(Self.swatches, id: \.self) { swatch in
                        let hex = swatch.hex
                        let selected = hex == current
                        Button {
                            colors[phase] = hex
                            Haptics.selection()
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 44, height: 44)
                                .overlay(Circle().stroke(p.stroke, lineWidth: theme.surface == .sticker ? 3 : 1))
                                .overlay {
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.body.weight(.black))
                                            .foregroundStyle(Color(hex: 0x101010))
                                    }
                                }
                                .padding(3)
                                .overlay(Circle().stroke(selected ? p.accentText : .clear, lineWidth: 2))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(swatch.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                TSlider("Brightness", value: $brightness, in: 0...100, step: 5) { "\(Int($0))%" }
                TToggle("Stealth (LEDs off while heating)", isOn: $stealth)
            }

            HStack {
                Image(systemName: "square.stack.3d.up")
                    .foregroundStyle(p.textSecondary)
                Text("Saved lighting presets and per-device animation arrive in M6.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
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
                .padding(10)
        }
        .accessibilityHidden(true)
    }
}
