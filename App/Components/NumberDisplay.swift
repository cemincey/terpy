import SwiftUI

/// V3 NumberDisplay: the one dominant numeric style.
struct NumberDisplay: View {
    @Environment(\.theme) private var theme
    var value: String
    var unit: String? = nil
    var hero: Bool = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Text(value)
                .font(hero ? theme.type.heroNumber : theme.type.displayNumber)
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(theme.motion.stepped == nil && !theme.reduceMotion
                                   ? .numericText() : .identity)
                .animation(theme.motion.track, value: value)
            if let unit, !unit.isEmpty {
                Text(unit)
                    .font(theme.type.callout.weight(.medium))
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(unit.map { "\(value) \($0)" } ?? value)
    }
}
