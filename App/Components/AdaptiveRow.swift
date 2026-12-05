import SwiftUI

/// A row that lays its children out side by side and stacks them at accessibility text sizes, so
/// two-up button rows and "label + value" rows never squeeze or clip. Use it instead of a bare
/// `HStack` for anything holding text or buttons.
struct AdaptiveRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.theme) private var theme
    var spacing: CGFloat?
    var alignment: VerticalAlignment = .center
    @ViewBuilder var content: () -> Content

    var body: some View {
        let gap = spacing ?? theme.space.rowGap
        let layout = dynamicType.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: gap))
            : AnyLayout(HStackLayout(alignment: alignment, spacing: gap))
        layout { content() }
    }
}

/// A themed − / + stepper with 44 pt targets (the system `Stepper` is about 32 pt). One adjustable
/// element for VoiceOver. Works for `Int` and `Double`.
struct TStepper<V: Comparable & AdditiveArithmetic>: View {
    @Environment(\.theme) private var theme
    var title: String
    @Binding var value: V
    var range: ClosedRange<V>
    var step: V
    var format: (V) -> String

    init(_ title: String, value: Binding<V>, in range: ClosedRange<V>, step: V,
         format: @escaping (V) -> String) {
        self.title = title
        self._value = value
        self.range = range
        self.step = step
        self.format = format
    }

    private func nudge(up: Bool) {
        let next = up ? value + step : value - step
        let clamped = Swift.min(Swift.max(next, range.lowerBound), range.upperBound)
        guard clamped != value else { return }
        value = clamped
        FeedbackCenter.send(.dialStep, theme: theme)
    }

    var body: some View {
        let p = theme.palette
        AdaptiveRow {
            Text(title)
                .font(theme.type.body)
                .foregroundStyle(p.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: Space.s) {
                stepButton("minus", up: false)
                Text(format(value))
                    .font(theme.type.numeralsSmall)
                    .monospacedDigit()
                    .foregroundStyle(p.accentText)
                    .lineLimit(1)
                    .frame(minWidth: 56)
                stepButton("plus", up: true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(format(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: nudge(up: true)
            case .decrement: nudge(up: false)
            @unknown default: break
            }
        }
    }

    private func stepButton(_ symbol: String, up: Bool) -> some View {
        Button { nudge(up: up) } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(theme.palette.textPrimary)
                .frame(width: 44, height: 44)
                .themedSurface(.circle)
        }
        .buttonStyle(TTapStyle())
        .disabled(up ? value >= range.upperBound : value <= range.lowerBound)
        .opacity((up ? value >= range.upperBound : value <= range.lowerBound) ? 0.45 : 1)
        .accessibilityHidden(true)   // the adjustable action above covers VoiceOver
    }
}
