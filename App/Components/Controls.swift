import SwiftUI

// MARK: - TButton

enum TButtonKind: Sendable { case primary, secondary, destructive, chip }

struct TButton: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.theme) private var theme
    var title: String
    var systemImage: String?
    var kind: TButtonKind = .secondary
    var isSelected = false
    var fullWidth = false
    /// True when tapping this button navigates to another screen. Themes with `primaryArrow`
    /// (Sage) then end a primary button with an arrow glyph; other themes ignore it.
    var navigates = false
    var action: () -> Void

    init(_ title: String, systemImage: String? = nil, kind: TButtonKind = .secondary,
         isSelected: Bool = false, fullWidth: Bool = false, navigates: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.kind = kind
        self.isSelected = isSelected
        self.fullWidth = fullWidth
        self.navigates = navigates
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                if theme.plate != nil && kind == .destructive {
                    StateGlyphView(glyph: .alarm, fallbackSymbol: "exclamationmark.triangle")
                } else if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
                // Wraps at accessibility sizes instead of truncating.
                Text(theme.plate == nil ? title : title.uppercased())
                    .lineLimit(dynamicType.isAccessibilitySize ? 3 : 1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
                if navigates && kind == .primary && theme.primaryArrow {
                    // Decorative; the button's label already says where it goes.
                    Image(systemName: "arrow.right").accessibilityHidden(true)
                }
            }
            .padding(.vertical, dynamicType.isAccessibilitySize ? Space.s : 0)
            .frame(maxWidth: fullWidth ? .infinity : nil)
        }
        .buttonStyle(TButtonStyle(kind: kind, isSelected: isSelected))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct TButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    var kind: TButtonKind
    var isSelected = false

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if theme.plate != nil {
            plateButton(configuration)
        } else {
            legacyButton(configuration)
        }
    }

    private func legacyButton(_ configuration: Configuration) -> some View {
        let p = theme.palette
        let filled = kind == .primary || kind == .destructive || (kind == .chip && isSelected)
        let fill: Color? = switch kind {
        case .primary: p.accent
        case .destructive: p.danger
        case .chip: isSelected ? p.accent : nil
        case .secondary: nil
        }
        let state: SurfaceState = configuration.isPressed ? .pressed : (isSelected ? .selected : .raised)
        return configuration.label
            .font(kind == .chip ? theme.type.callout.weight(.semibold) : theme.type.label)
            .foregroundStyle(filled ? (kind == .destructive && !theme.isDark ? Color.white : p.onAccent) : p.textPrimary)
            .padding(.horizontal, kind == .chip ? Space.m : Space.xl)
            .frame(minHeight: kind == .chip ? 44 : 54)
            .contentShape(Capsule())
            .themedSurface(theme.surface == .sticker ? .control : .capsule,
                           state: state,
                           stickerShadow: kind == .primary ? p.accent2 : nil,
                           fill: fill)
            // Glow (Grandaddy Purp) on the primary button and selected chips; dims while pressed.
            // Purp's pressed state also sinks `pressedSink` pt (0 elsewhere), kept under Reduce Motion
            // because it is a static offset, not an animation.
            .offset(y: configuration.isPressed ? theme.pressedSink : 0)
            .themeGlow(theme, active: isEnabled && (kind == .primary || (kind == .chip && isSelected)),
                       dimmed: configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && theme.surface == .glass && !theme.reduceMotion ? 0.97 : 1)
            .animation(theme.spring, value: configuration.isPressed)
            // Touch-down feedback inside the 100 ms budget, through the one Haptics service (Off is
            // silent). Stop gets a firmer tap; chips a selection tick. Actions need no haptic of their
            // own for the touch itself (they may still play a result haptic).
            .onChange(of: configuration.isPressed) { _, pressed in
                guard pressed else { return }
                switch kind {
                case .destructive: FeedbackCenter.send(.firmTouch, theme: theme)
                case .chip: FeedbackCenter.send(.touchDown, theme: theme)
                case .primary, .secondary: FeedbackCenter.send(.dialStep, theme: theme)
                }
            }
    }
    private func plateButton(_ configuration: Configuration) -> some View {
        let p = theme.palette
        let emphasis = kind == .primary || kind == .destructive || (kind == .chip && isSelected)
        let inverted = emphasis != configuration.isPressed
        let ink = kind == .destructive ? p.danger : p.textPrimary
        return configuration.label
            .font(theme.type.label)
            .tracking(0.8)
            .foregroundStyle(inverted ? p.background : ink)
            .padding(.horizontal, kind == .chip ? Space.m : Space.l)
            .padding(.vertical, Space.s)
            .frame(minHeight: kind == .chip ? 44 : 54)
            .background(inverted ? ink : p.background)
            .overlay(Rectangle().stroke(ink, lineWidth: theme.shape.hairline))
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.45)
            .animation(theme.spring, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { FeedbackCenter.send(.dialStep, theme: theme) }
            }
    }

}

/// Plain press style for tappable cards, rows and tiles that are not `TButton`s: a quick dim plus the
/// selection tick, so every tap answers. Replaces bare `.buttonStyle(.plain)` on things that act.
struct TTapStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let dim: Animation? = theme.reduceMotion ? nil : theme.motion.ease(0.08)
        return configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(dim, value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { _, pressed in
                if pressed { FeedbackCenter.send(.touchDown, theme: theme) }
            }
    }
}

// MARK: - TToggle

/// On/off is shown by knob position and an icon in the knob, never by color alone.
struct TToggleStyle: ToggleStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let p = theme.palette
        let on = configuration.isOn
        return Button {
            configuration.isOn.toggle()
            FeedbackCenter.send(.touchDown, theme: theme)
        } label: {
            HStack(spacing: Space.m) {
                configuration.label
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Group {
                if theme.plate != nil {
                    HStack(spacing: 0) {
                        toggleCell("checkmark", selected: on)
                        toggleCell("xmark", selected: !on)
                    }
                    .overlay(Rectangle().stroke(p.textPrimary, lineWidth: 1))
                    .accessibilityHidden(true)
                } else {
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule()
                        .fill(on ? p.accent : p.track)
                        .overlay(Capsule().stroke(theme.surface == .sticker ? p.stroke : Color.clear, lineWidth: 2))
                        .frame(width: 56, height: 32)
                        .themeGlow(theme, active: on)   // extra to the ✓/✕ knob and its position
                    Circle()
                        .fill(theme.surface == .sticker ? p.textPrimary : Color.white)
                        .shadow(color: .black.opacity(theme.surface == .sticker ? 0 : 0.25), radius: 2, y: 1)
                        .frame(width: 26, height: 26)
                        .overlay(
                            Image(systemName: on ? "checkmark" : "xmark")
                                .font(.system(size: 11, weight: .bold))   // fixed: sits in a fixed-size knob
                                .foregroundStyle(on ? p.onAccent : Color(hex: 0x5E5750))
                                .accessibilityHidden(true)
                        )
                        .accessibilityHidden(true)
                        .padding(Space.xs)
                }
                }
                }
                .animation(theme.spring, value: on)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityValue(on ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
    private func toggleCell(_ symbol: String, selected: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .frame(width: 32, height: 32)
            .foregroundStyle(selected ? theme.palette.background : theme.palette.textPrimary)
            .background(selected ? theme.palette.textPrimary : theme.palette.background)
    }

}

struct TToggle: View {
    var title: String
    @Binding var isOn: Bool
    var accessibilityID: String?

    init(_ title: String, isOn: Binding<Bool>, accessibilityID: String? = nil) {
        self.title = title
        self._isOn = isOn
        self.accessibilityID = accessibilityID
    }

    var body: some View {
        Toggle(title, isOn: $isOn)
            .toggleStyle(TToggleStyle())
            .accessibilityIdentifier(accessibilityID ?? title)
    }
}

// MARK: - TSlider

struct TSlider: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.isEnabled) private var isEnabled
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var format: (Double) -> String
    /// Optional second line under the value (e.g. the °F the device stores while showing °C).
    var detail: ((Double) -> String)?
    /// Show the range ends under the track.
    var showsRange: Bool

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
         showsRange: Bool = false, detail: ((Double) -> String)? = nil,
         format: @escaping (Double) -> String) {
        self.title = title
        self._value = value
        self.range = range
        self.step = step
        self.showsRange = showsRange
        self.detail = detail
        self.format = format
    }

    /// The step grid inside the range: the lowest/highest multiples of `step` that fit, so every
    /// value the slider can produce is on-grid (e.g. 5 °F) even if a device limit is not.
    private var gridRange: ClosedRange<Double> {
        guard step > 0, range.upperBound > range.lowerBound else { return range }
        let lo = (range.lowerBound / step).rounded(.up) * step
        let hi = (range.upperBound / step).rounded(.down) * step
        return lo <= hi ? lo...hi : range
    }

    private func snap(_ raw: Double) -> Double {
        let g = gridRange
        guard step > 0, raw.isFinite else { return g.lowerBound }
        let stepped = (raw / step).rounded() * step
        // Trim float noise from fractional steps (0.1 → 1.2000000000000002).
        let clean = (stepped * 1_000_000).rounded() / 1_000_000
        return min(max(clean, g.lowerBound), g.upperBound)
    }

    private var fraction: Double {
        guard range.upperBound > range.lowerBound else { return 0 }
        return (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound)
            / (range.upperBound - range.lowerBound)
    }

    /// The filled part of the track: the heat gradient, or a dither ramp of one ink for dither themes.
    @ViewBuilder private var sliderFill: some View {
        switch theme.heatFill {
        case .gradient:
            Capsule().fill(LinearGradient(colors: theme.palette.heatStops, startPoint: .leading, endPoint: .trailing))
        case .dither(let cell):
            DitherBarFill(cell: cell, ink: theme.palette.accent)
                .clipped()
        }
    }

    var body: some View {
        let p = theme.palette
        let ax = dynamicType.isAccessibilitySize
        let header = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.s))
        VStack(alignment: .leading, spacing: Space.s) {
            header {
                Text(title)
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                    .lineLimit(ax ? 3 : 1)
                    .minimumScaleFactor(ax ? 1 : 0.8)
                    .layoutPriority(0)
                if !ax { Spacer(minLength: Space.s) }
                VStack(alignment: ax ? .leading : .trailing, spacing: 0) {
                    Text(format(value))
                        .font(theme.type.numeralsSmall)
                        .monospacedDigit()
                        .foregroundStyle(p.accentText)
                        .lineLimit(1)
                        .fixedSize()
                        .contentTransition(theme.motion.stepped == nil ? .numericText() : .identity)
                    if let detail {
                        Text(detail(value))
                            .font(theme.type.caption)
                            .monospacedDigit()
                            .foregroundStyle(p.textSecondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .layoutPriority(1)
            }
            GeometryReader { geo in
                let w = geo.size.width
                let thumb: CGFloat = 28
                let trackH: CGFloat = 8
                let sticker = theme.surface == .sticker
                ZStack(alignment: .leading) {
                    // Plain track + fill drawn at the same size and position. (The track used to
                    // carry a themed surface: a glass blob on Glassware, an inset shadow wider than
                    // the 8 pt track on Soft Clay, and an offset hard shadow on Tagged, so the fill
                    // and thumb looked misaligned with the track.)
                    theme.surfaceShape(.capsule).fill(p.track)
                        .frame(height: trackH)
                    sliderFill
                        .frame(width: max(thumb / 2, (w - thumb) * fraction + thumb / 2), height: trackH)
                    theme.surfaceShape(.capsule)
                        .stroke(theme.plate != nil ? p.textPrimary : (sticker ? p.stroke : p.stroke.opacity(0.5)), lineWidth: sticker ? 1.5 : 0.5)
                        .frame(height: trackH)
                    if theme.plate != nil {
                        LedgerTicks(divisions: max(1, min(24, Int((range.upperBound - range.lowerBound) / max(step, 0.01))))).stroke(p.textSecondary, lineWidth: 1).frame(height: 20)
                        Rectangle().fill(p.background)
                            .overlay(Rectangle().stroke(p.textPrimary, lineWidth: 2))
                            .frame(width: thumb, height: thumb)
                            .offset(x: (w - thumb) * fraction)
                    } else {
                    Circle()
                        .fill(sticker ? p.textPrimary : Color.white)
                        .overlay(Circle().stroke(sticker ? p.accent : Color.black.opacity(0.12),
                                                 lineWidth: sticker ? 3 : 1))
                        .shadow(color: .black.opacity(sticker ? 0 : 0.22), radius: 3, y: 2)
                        .themeGlow(theme, active: isEnabled)
                        .frame(width: thumb, height: thumb)
                        .offset(x: (w - thumb) * fraction)
                    }
                }
                .frame(width: w, height: 44)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { g in
                        let f = min(max((g.location.x - thumb / 2) / max(w - thumb, 1), 0), 1)
                        let raw = range.lowerBound + Double(f) * (range.upperBound - range.lowerBound)
                        let next = snap(raw)
                        if next != value {
                            value = next
                            FeedbackCenter.send(.dialStep, theme: theme)
                        }
                    }
                )
            }
            .frame(height: 44)
            .opacity(isEnabled ? 1 : 0.5)
            if showsRange {
                HStack {
                    Text(format(gridRange.lowerBound))
                    Spacer()
                    Text(format(gridRange.upperBound))
                }
                .font(theme.type.caption)
                .monospacedDigit()
                .foregroundStyle(p.textSecondary)
                .lineLimit(1)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(detail.map { format(value) + ", " + $0(value) } ?? format(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = snap(value + step)
            case .decrement: value = snap(value - step)
            @unknown default: break
            }
        }
    }
}

// MARK: - TSegmented

struct TSegmented<Option: Hashable>: View {
    @Environment(\.theme) private var theme
    var options: [Option]
    @Binding var selection: Option
    var label: (Option) -> String
    /// Spoken name of the whole control (VoiceOver reads "<group>, <option>, selected").
    var groupLabel: String?
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Namespace private var ns

    init(_ options: [Option], selection: Binding<Option>, groupLabel: String? = nil,
         label: @escaping (Option) -> String) {
        self.options = options
        self._selection = selection
        self.groupLabel = groupLabel
        self.label = label
    }

    var body: some View {
        let p = theme.palette
        // Segments stack at accessibility sizes instead of squeezing into one row.
        let layout = dynamicType.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Space.xs))
                                                     : AnyLayout(HStackLayout(spacing: Space.xs))
        layout {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    withAnimation(theme.spring) { selection = option }
                    FeedbackCenter.send(.touchDown, theme: theme)
                } label: {
                    Text(label(option))
                        .font(theme.type.callout.weight(selected ? .bold : .medium))
                        .lineLimit(dynamicType.isAccessibilitySize ? 3 : 1)
                        .minimumScaleFactor(0.75)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, Space.xs)
                        .foregroundStyle(selected && theme.surface != .clay ? p.onAccent
                                         : (selected ? p.accentText : p.textSecondary))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selected {
                                selectedBackground
                                    .themeGlow(theme, active: true)   // extra to the fill + bold label
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(Space.xs)
        .themedSurface(.control, state: theme.surface == .clay ? .pressed : .raised,
                       stickerShadow: p.accent2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(groupLabel ?? "")
    }

    @ViewBuilder private var selectedBackground: some View {
        let p = theme.palette
        let r = max(theme.shape.controlRadius - 4, 6)
        switch theme.surface {
        case .glass:
            RoundedRectangle(cornerRadius: r, style: .continuous).fill(p.accent)
        case .clay:
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(p.surfaceRaised)
                .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).stroke(p.accent, lineWidth: 2))
                .shadow(color: p.shadowDepth, radius: 3, x: 2, y: 2)
                .shadow(color: p.shadowHighlight, radius: 3, x: -2, y: -2)
        case .sticker:
            RoundedRectangle(cornerRadius: r, style: .continuous).fill(p.accent)
        case .plate:
            // Selected = inversion: an ink block (labels read onAccent, the base colour).
            Rectangle().fill(p.accent)
        case .ruled:
            // Paper: the raised page plus an ink rule; the label keeps its accent text.
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(p.surfaceRaised)
                .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).stroke(p.accent, lineWidth: 1.5))
        }
    }
}

// MARK: - TBadge

enum TBadgeTone: Sendable { case neutral, accent, success, warning, danger }

/// Small status label. Always icon + text so state is never color-only.
struct TBadge: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    var text: String
    var systemImage: String?
    var tone: TBadgeTone = .neutral
    /// The semantic state this badge shows. A theme with a glyph set draws its own glyph for it
    /// (DESIGN.md §8.2); other themes keep `systemImage`. The text always carries the state.
    var glyph: StateGlyph?

    init(_ text: String, systemImage: String? = nil, tone: TBadgeTone = .neutral, glyph: StateGlyph? = nil) {
        self.text = text
        self.systemImage = systemImage
        self.tone = tone
        self.glyph = glyph
    }

    var body: some View {
        let p = theme.palette
        let color: Color = switch tone {
        case .neutral: p.textSecondary
        case .accent: p.accentText
        case .success: p.success
        case .warning: p.warning
        case .danger: p.danger
        }
        HStack(spacing: Space.xs) {
            if theme.glyphs != nil {
                StateGlyphView(glyph: glyph ?? semanticGlyph, fallbackSymbol: systemImage)
            } else if let systemImage {
                Image(systemName: systemImage).font(.caption.weight(theme.symbolWeight))
            }
            // State text wraps at accessibility sizes instead of truncating.
            Text(text).font(theme.type.caption.weight(.semibold))
                .lineLimit(dynamicType.isAccessibilitySize ? 3 : 1)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(color)
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.xs)
        .background(
            theme.surfaceShape(.capsule).fill(theme.plate != nil || theme.surface == .sticker ? p.background : color.opacity(theme.isDark ? 0.16 : 0.12))
        )
        .overlay(
            theme.surfaceShape(.capsule).stroke(theme.plate != nil || theme.surface == .sticker ? color : Color.clear, lineWidth: theme.plate != nil ? 1 : 2)
        )
        .rotationEffect(.degrees(theme.decorated && tone == .accent ? -2 : 0))
        .accessibilityElement(children: .combine)
    }
    private var semanticGlyph: StateGlyph {
        switch tone {
        case .neutral: .info
        case .accent: .live
        case .success: .done
        case .warning, .danger: .alarm
        }
    }

}


/// Fixed ruler divisions for square sliders. Marks show the snap grid without changing values.
private struct LedgerTicks: Shape {
    var divisions: Int
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for i in 0...divisions {
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(divisions)
            path.move(to: CGPoint(x: x, y: rect.midY - 4))
            path.addLine(to: CGPoint(x: x, y: rect.midY + (i % 3 == 0 ? 8 : 4)))
        }
        return path
    }
}
