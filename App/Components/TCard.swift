import SwiftUI
import UIKit

/// Themed container. Data cards never rotate; Tagged stickers may (`sticker: true`, ±1.5°).
struct TCard<Content: View>: View {
    @Environment(\.theme) private var theme
    var padding: CGFloat = 16
    var sticker = false
    var stickerShadow: Color?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themedSurface(.card, stickerShadow: stickerShadow)
            .rotationEffect(.degrees(sticker && theme.decorated ? -1.5 : 0))
    }
}

/// Screen title. Tagged uses the display face plus a marker underline (decoration in headers only).
struct TScreenHeader: View {
    @Environment(\.theme) private var theme
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(theme.type.display)
                .foregroundStyle(theme.palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .background(alignment: .bottomLeading) {
                    if theme.decorated {
                        MarkerUnderline()
                            .stroke(theme.palette.accent2, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .frame(height: 10)
                            .offset(y: 6)
                            .accessibilityHidden(true)
                    }
                }
            if let subtitle {
                Text(subtitle)
                    .font(theme.type.callout)
                    .foregroundStyle(theme.palette.textSecondary)
                    .padding(.top, theme.decorated ? 6 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Section label above a group of cards.
struct TSectionLabel: View {
    @Environment(\.theme) private var theme
    var text: String

    var body: some View {
        Text(text.uppercased())
            .font(theme.type.caption.weight(.semibold))
            .tracking(1.2)
            .foregroundStyle(theme.palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Themed sheet: re-injects the theme and uses the theme backdrop.
struct TSheet<SheetContent: View>: ViewModifier {
    @Environment(\.theme) private var theme
    @Binding var isPresented: Bool
    var title: String
    @ViewBuilder var sheetContent: () -> SheetContent

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(title)
                        .font(theme.type.title)
                        .foregroundStyle(theme.palette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button {
                        isPresented = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(theme.symbolWeight))
                            .foregroundStyle(theme.palette.textPrimary)
                            .frame(width: 44, height: 44)
                            .themedSurface(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                }
                sheetContent()
                Spacer(minLength: 0)
            }
            .padding(20)
            .environment(\.theme, theme)
            .environment(\.tabBarClearance, 0)   // sheets cover the tab bar
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationBackground {
                ThemedBackdrop(animated: false).environment(\.theme, theme)
            }
            .preferredColorScheme(theme.colorScheme)
        }
    }
}

extension View {
    func tSheet<C: View>(isPresented: Binding<Bool>, title: String,
                         @ViewBuilder content: @escaping () -> C) -> some View {
        modifier(TSheet(isPresented: isPresented, title: title, sheetContent: content))
    }
}

/// Theme-flavoured haptics (subtle by default; settings wire the off/subtle/full switch later).
@MainActor
enum Haptics {
    static func tick(_ theme: Theme) {
        let style: UIImpactFeedbackGenerator.FeedbackStyle = switch theme.haptic {
        case .soft: .soft
        case .physical: .rigid
        case .snappy: .medium
        }
        UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: 0.7)
    }

    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
}
