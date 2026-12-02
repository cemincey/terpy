import SwiftUI
import TerpyKit

/// Colour selection under the hero: a hue ring, saturation and brightness sliders, hex entry, the
/// favourites/recents shelf (max 12, saved) and a few curated swatches. Every settled change writes the
/// lantern (the store debounces); the hero shows whether the device kept it.
struct ColorControlCard: View {
    @Environment(\.theme) private var theme
    @Bindable var store: LightingStore
    @State private var hsv = LightHSV(h: 24, s: 0.76, v: 1)
    @State private var hex = ""
    @State private var hexInvalid = false
    @FocusState private var hexFocused: Bool

    struct Swatch: Hashable {
        var name: String
        var color: LightColor
        init(_ name: String, _ hex: String) { self.name = name; self.color = LightColor(hex: hex) ?? .white }
    }

    static let curated: [Swatch] = [
        Swatch("Ice", "#7fe3ff"), Swatch("Ember", "#ff8a3d"), Swatch("Gold", "#ffc46b"), Swatch("Mint", "#5be49b"),
        Swatch("Violet", "#9b8cff"), Swatch("Rose", "#ff5c8a"), Swatch("Red", "#ff3b30"), Swatch("White", "#f4f1ea"),
    ]

    var body: some View {
        let p = theme.palette
        TCard {
            Text("Colour")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            if store.colors.count > 1 || store.kind == .mood { slots }
            HueRing(hue: hueBinding, color: store.selectedLightColor.color)
                .frame(maxWidth: 240)   // space-ok: control size cap
                .frame(maxWidth: .infinity)
            TSlider("Saturation", value: Binding(get: { hsv.s * 100 }, set: { hsv.s = $0 / 100; commit() }),
                    in: 0...100, step: 1) { "\(Int($0))%" }
            TSlider("Value", value: Binding(get: { hsv.v * 100 }, set: { hsv.v = $0 / 100; commit() }),
                    in: 0...100, step: 1) { "\(Int($0))%" }
            hexRow
            shelfRow
            curatedRow
        }
        .disabled(!store.canWrite)
        .onAppear(perform: syncFromStore)
        .onChange(of: store.selectedLightColor) { _, new in
            if new != LightColor(hsv: hsv) { hsv = new.hsv }
            if !hexFocused { hex = new.hex }
        }
        .onChange(of: store.selectedColor) { _, _ in syncFromStore() }
    }

    private var hueBinding: Binding<Double> {
        Binding(get: { hsv.h }, set: { hsv.h = $0; commit() })
    }

    private func syncFromStore() {
        hsv = store.selectedLightColor.hsv
        hex = store.selectedLightColor.hex
    }

    private func commit() {
        store.setColor(LightColor(hsv: hsv), at: store.selectedColor)
    }

    // MARK: Hex

    private var hexRow: some View {
        let p = theme.palette
        return VStack(alignment: .leading, spacing: Space.xs) {
            AdaptiveRow(spacing: Space.s) {
                TextField("Hex colour", text: $hex)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(p.textPrimary)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.done)
                    .focused($hexFocused)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 44)
                    .themedSurface(.control)
                    .onSubmit(applyHex)
                    .onChange(of: hex) { _, text in
                        // Apply as soon as six valid digits are typed; flag a bad entry on submit.
                        hexInvalid = false
                        guard hexFocused else { return }
                        if let c = LightColor(hex: text), text.trimmingCharacters(in: CharacterSet(charactersIn: "#")).count == 6 {
                            hsv = c.hsv
                            store.setColor(c, at: store.selectedColor)
                        }
                    }
                    .accessibilityLabel("Hex colour")
                    .accessibilityIdentifier("lights.hex")
                favouriteButton
            }
            if hexInvalid {
                Label("Use six hex digits, like ff8a3d.", systemImage: "exclamationmark.triangle.fill")
                    .font(theme.type.caption)
                    .foregroundStyle(p.warning)
            }
        }
    }

    private func applyHex() {
        guard let c = LightColor(hex: hex) else { hexInvalid = true; return }
        hexInvalid = false
        hsv = c.hsv
        store.setColor(c, at: store.selectedColor)
    }

    private var favouriteButton: some View {
        let c = store.selectedLightColor
        let pinned = store.shelf.isPinned(c)
        return Button { store.togglePinned(c) } label: {
            Image(systemName: pinned ? "star.fill" : "star")
                .font(theme.type.body.weight(theme.symbolWeight))
                .foregroundStyle(theme.palette.accentText)
                .frame(width: 44, height: 44)
                .themedSurface(.circle)
        }
        .buttonStyle(TTapStyle())
        .accessibilityLabel(pinned ? "Remove \(LightColorName.name(c)) from favourites" : "Save \(LightColorName.name(c)) as a favourite")
    }

    // MARK: Shelf + curated

    private var shelfRow: some View {
        let p = theme.palette
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text("Favourites and recent")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
            if store.shelf.items.isEmpty {
                Text("Colours you send show up here.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: Space.s) {
                        ForEach(store.shelf.items, id: \.color) { item in
                            swatchButton(item.color, label: LightColorName.name(item.color) + (item.pinned ? ", favourite" : ""), pinned: item.pinned)
                                .contextMenu {
                                    Button(item.pinned ? "Unpin" : "Pin as favourite", systemImage: item.pinned ? "star.slash" : "star") {
                                        store.togglePinned(item.color)
                                    }
                                    Button("Remove", systemImage: "trash", role: .destructive) { store.removeFromShelf(item.color) }
                                }
                        }
                    }
                    .padding(.vertical, Space.xs)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private var curatedRow: some View {
        let p = theme.palette
        return VStack(alignment: .leading, spacing: Space.xs) {
            Text("Quick colours")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: Space.s)], alignment: .leading, spacing: Space.s) {
                ForEach(Self.curated, id: \.self) { s in swatchButton(s.color, label: s.name, pinned: false) }
            }
        }
    }

    private func swatchButton(_ c: LightColor, label: String, pinned: Bool) -> some View {
        let p = theme.palette
        let selected = c == store.selectedLightColor
        return Button {
            hsv = c.hsv
            store.setColor(c, at: store.selectedColor)
        } label: {
            theme.featureCapsule
                .fill(c.color)
                .frame(width: 36, height: 36)   // space-ok: swatch inside a 44 pt target
                .overlay(theme.featureCapsule.stroke(theme.surface == .plate ? p.textSecondary : p.stroke, lineWidth: theme.surface == .sticker ? 3 : 1))
                .padding(Space.xs)
                .overlay(theme.featureCapsule.stroke(selected ? p.accentText : .clear, lineWidth: 2))
                .overlay {
                    // Selection and favourites are glyphs, not colour.
                    if selected {
                        Image(systemName: "checkmark").font(theme.type.caption.weight(.black))
                            .foregroundStyle(theme.surface == .plate ? p.textPrimary : Color(hex: 0x101010))
                            .background(theme.surface == .plate ? p.background : .clear)
                    } else if pinned {
                        Image(systemName: "star.fill").font(theme.type.caption)
                            .foregroundStyle(theme.surface == .plate ? p.textPrimary : Color(hex: 0x101010))
                            .background(theme.surface == .plate ? p.background : .clear)
                    }
                }
                .frame(width: 44, height: 44)   // space-ok: 44 pt target
        }
        .buttonStyle(TTapStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Colour slots (gradients and moods)

    private var slots: some View {
        let p = theme.palette
        let minimum = store.kind == .mood ? store.mood.minimumColors : 1
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: Space.s)], alignment: .leading, spacing: Space.s) {
            ForEach(Array(store.colors.enumerated()), id: \.offset) { i, c in
                let selected = i == store.selectedColor
                Button { store.selectedColor = i } label: {
                    theme.featureCapsule
                        .fill(c.color)
                        .frame(width: 36, height: 36)   // space-ok: swatch inside a 44 pt target
                        .overlay(theme.featureCapsule.stroke(theme.surface == .plate ? p.textSecondary : p.stroke, lineWidth: 1))
                        .padding(Space.xs)
                        .overlay(theme.featureCapsule.stroke(selected ? p.accentText : .clear, lineWidth: 2))
                        .overlay {
                            if selected {
                                Image(systemName: "checkmark").font(theme.type.caption.weight(.black))
                                    .foregroundStyle(theme.surface == .plate ? p.textPrimary : Color(hex: 0x101010))
                                    .background(theme.surface == .plate ? p.background : .clear)
                            }
                        }
                        .frame(width: 44, height: 44)   // space-ok: 44 pt target
                }
                .buttonStyle(TTapStyle())
                .accessibilityLabel("Colour \(i + 1) of \(store.colors.count), \(LightColorName.name(c))")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if store.colors.count < store.capability.maxColors {
                iconButton("plus", label: "Add a colour") { store.addColor() }
            }
            if store.colors.count > minimum {
                iconButton("minus", label: "Remove the selected colour") { store.removeColor(at: store.selectedColor) }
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
}

/// A hue ring: drag anywhere on the ring to set the hue. VoiceOver gets an adjustable control
/// (swipe up/down = ±10°) and the current colour name; the thumb carries an outline, not just colour.
struct HueRing: View {
    @Environment(\.theme) private var theme
    @Binding var hue: Double
    var color: Color

    private static let stops: [Color] = stride(from: 0.0, through: 360.0, by: 30.0).map {
        Color(hue: $0 / 360, saturation: 1, brightness: 1)
    }

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            let lineWidth = max(28, d * 0.14)   // space-ok: ring geometry
            let r = (d - lineWidth) / 2
            let angle = Angle.degrees(hue).radians
            ZStack {
                Circle()
                    .strokeBorder(AngularGradient(colors: Self.stops, center: .center), lineWidth: lineWidth)
                Circle()
                    .stroke(theme.palette.stroke, lineWidth: theme.shape.hairline)
                    .padding(lineWidth / 2)
                Circle()
                    .fill(color)
                    .overlay(Circle().stroke(theme.palette.textPrimary, lineWidth: 3))   // space-ok: thumb outline
                    .frame(width: lineWidth - 4, height: lineWidth - 4)   // space-ok: thumb geometry
                    .shadow(color: theme.palette.background.opacity(0.6), radius: 2)   // space-ok: thumb halo
                    .offset(x: cos(angle) * r, y: sin(angle) * r)
            }
            .frame(width: d, height: d)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let dx = v.location.x - d / 2, dy = v.location.y - d / 2
                guard dx != 0 || dy != 0 else { return }
                var deg = atan2(dy, dx) * 180 / .pi
                if deg < 0 { deg += 360 }
                hue = deg
            })
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hue")
        .accessibilityValue(LightColorName.name(LightColor(hsv: LightHSV(h: hue, s: 1, v: 1))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: hue = (hue + 10).truncatingRemainder(dividingBy: 360)
            case .decrement: hue = (hue + 350).truncatingRemainder(dividingBy: 360)
            @unknown default: break
            }
        }
    }
}
