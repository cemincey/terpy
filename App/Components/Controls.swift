import SwiftUI

// MARK: - TButton

enum TButtonKind: Sendable { case primary, secondary, destructive, chip }

struct TButton: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    var title: String
    var systemImage: String?
    var kind: TButtonKind = .secondary
    var isSelected = false
    var fullWidth = false
    var action: () -> Void

    init(_ title: String, systemImage: String? = nil, kind: TButtonKind = .secondary,
         isSelected: Bool = false, fullWidth: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.kind = kind
        self.isSelected = isSelected
        self.fullWidth = fullWidth
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage { Image(systemName: systemImage).accessibilityHidden(true) }
                // Wraps at accessibility sizes instead of truncating.
                Text(title)
                    .lineLimit(dynamicType.isAccessibilitySize ? 3 : 1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, dynamicType.isAccessibilitySize ? 8 : 0)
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

    func makeBody(configuration: Configuration) -> some View {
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
            .padding(.horizontal, kind == .chip ? 14 : 22)
            .frame(minHeight: kind == .chip ? 44 : 54)
            .contentShape(Capsule())
            .themedSurface(theme.surface == .sticker ? .control : .capsule,
                           state: state,
                           stickerShadow: kind == .primary ? p.accent2 : nil,
                           fill: fill)
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && theme.surface == .glass && !theme.reduceMotion ? 0.97 : 1)
            .animation(theme.spring, value: configuration.isPressed)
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
            Haptics.selection()
        } label: {
            HStack(spacing: 12) {
                configuration.label
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: on ? .trailing : .leading) {
                    Capsule()
                        .fill(on ? p.accent : p.track)
                        .overlay(Capsule().stroke(theme.surface == .sticker ? p.stroke : Color.clear, lineWidth: 2))
                        .frame(width: 56, height: 32)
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
                        .padding(3)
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
    var title: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var format: (Double) -> String

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
         format: @escaping (Double) -> String) {
        self.title = title
        self._value = value
        self.range = range
        self.step = step
        self.format = format
    }

    private var fraction: Double {
        guard range.upperBound > range.lowerBound else { return 0 }
        return (min(max(value, range.lowerBound), range.upperBound) - range.lowerBound)
            / (range.upperBound - range.lowerBound)
    }

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(theme.type.body).foregroundStyle(p.textPrimary)
                Spacer()
                Text(format(value)).font(theme.type.numeralsSmall).foregroundStyle(p.accentText)
            }
            GeometryReader { geo in
                let w = geo.size.width
                let thumb: CGFloat = 28
                ZStack(alignment: .leading) {
                    Capsule().fill(p.track).frame(height: 8)
                        .themedSurface(.capsule, state: theme.surface == .clay ? .pressed : .raised)
                    Capsule()
                        .fill(LinearGradient(colors: p.heatStops, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(thumb / 2, (w - thumb) * fraction + thumb / 2), height: 8)
                    Circle()
                        .fill(theme.surface == .sticker ? p.textPrimary : Color.white)
                        .overlay(Circle().stroke(theme.surface == .sticker ? p.accent : Color.black.opacity(0.08),
                                                 lineWidth: theme.surface == .sticker ? 3 : 1))
                        .shadow(color: .black.opacity(0.22), radius: 3, y: 2)
                        .frame(width: thumb, height: thumb)
                        .offset(x: (w - thumb) * fraction)
                }
                .frame(height: 44)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged { g in
                        let f = min(max((g.location.x - thumb / 2) / max(w - thumb, 1), 0), 1)
                        let raw = range.lowerBound + Double(f) * (range.upperBound - range.lowerBound)
                        let stepped = (raw / step).rounded() * step
                        if stepped != value {
                            value = min(max(stepped, range.lowerBound), range.upperBound)
                            Haptics.selection()
                        }
                    }
                )
            }
            .frame(height: 44)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(format(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + step, range.upperBound)
            case .decrement: value = max(value - step, range.lowerBound)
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
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Namespace private var ns

    init(_ options: [Option], selection: Binding<Option>, label: @escaping (Option) -> String) {
        self.options = options
        self._selection = selection
        self.label = label
    }

    var body: some View {
        let p = theme.palette
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    withAnimation(theme.spring) { selection = option }
                    Haptics.selection()
                } label: {
                    Text(label(option))
                        .font(theme.type.callout.weight(selected ? .bold : .medium))
                        .lineLimit(dynamicType.isAccessibilitySize ? 3 : 1)
                        .minimumScaleFactor(0.75)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 2)
                        .foregroundStyle(selected && theme.surface != .clay ? p.onAccent
                                         : (selected ? p.accentText : p.textSecondary))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background {
                            if selected {
                                selectedBackground
                                    .matchedGeometryEffect(id: "seg", in: ns)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .themedSurface(.control, state: theme.surface == .clay ? .pressed : .raised,
                       stickerShadow: p.accent2)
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
        }
    }
}

// MARK: - TBadge

enum TBadgeTone: Sendable { case neutral, accent, success, warning, danger }

/// Small status label. Always icon + text so state is never color-only.
struct TBadge: View {
    @Environment(\.theme) private var theme
    var text: String
    var systemImage: String?
    var tone: TBadgeTone = .neutral

    init(_ text: String, systemImage: String? = nil, tone: TBadgeTone = .neutral) {
        self.text = text
        self.systemImage = systemImage
        self.tone = tone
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
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage).font(.caption.weight(theme.symbolWeight))
            }
            Text(text).font(theme.type.caption.weight(.semibold)).lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule().fill(theme.surface == .sticker ? p.background : color.opacity(theme.isDark ? 0.16 : 0.12))
        )
        .overlay(
            Capsule().stroke(theme.surface == .sticker ? color : Color.clear, lineWidth: 2)
        )
        .rotationEffect(.degrees(theme.decorated && tone == .accent ? -2 : 0))
        .accessibilityElement(children: .combine)
    }
}
