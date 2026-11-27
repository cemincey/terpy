import SwiftUI

enum TNoteTone: Sendable { case info, success, warning, error }

/// An inline result or status note that sits next to the control that caused it (v2 R1 B3), so the
/// owner never has to scroll to the top of a page to learn what a tap did. Icon + words, never colour
/// alone; optional dismiss with a 44 pt target; announced to VoiceOver when it appears.
struct TNote: View {
    @Environment(\.theme) private var theme
    var text: String
    var tone: TNoteTone = .info
    var onDismiss: (() -> Void)?

    init(_ text: String, tone: TNoteTone = .info, onDismiss: (() -> Void)? = nil) {
        self.text = text
        self.tone = tone
        self.onDismiss = onDismiss
    }

    var body: some View {
        let p = theme.palette
        let (icon, color): (String, Color) = switch tone {
        case .info: ("info.circle.fill", p.accentText)
        case .success: ("checkmark.circle.fill", p.success)
        case .warning: ("exclamationmark.triangle.fill", p.warning)
        case .error: ("xmark.octagon.fill", p.danger)
        }
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            StateGlyphView(glyph: stateGlyph, fallbackSymbol: icon)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            Text(text)
                .font(theme.type.callout)
                .foregroundStyle(p.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(p.textSecondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(TTapStyle())
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, onDismiss == nil ? Space.s : 0)
        .background(
            RoundedRectangle(cornerRadius: theme.shape.controlRadius, style: .continuous)
                .fill(theme.plate == nil ? color.opacity(theme.isDark ? 0.16 : 0.12) : p.background)
        )
        .accessibilityElement(children: .combine)
        .onAppear { AccessibilityNotification.Announcement(text).post() }
    }
    private var stateGlyph: StateGlyph {
        switch tone {
        case .info: .info
        case .success: .done
        case .warning, .error: .alarm
        }
    }

}
