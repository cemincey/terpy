import SwiftUI
import UIKit

/// How much weight a card carries on a screen (R9). Hierarchy is spacing, not a new ornament:
/// one hero, a few panels, many rows. `compact` still wins when a caller needs the old density.
enum CardRole: Sendable {
    case hero
    case panel
    case row
}

/// Themed container. Data cards never rotate; Tagged stickers may (`sticker: true`, ±1.5°).
/// Padding comes from the theme (16, or 12 with `compact`); pass `padding` only for a real exception.
struct TCard<Content: View>: View {
    @Environment(\.theme) private var theme
    var padding: CGFloat? = nil
    var compact = false
    var sticker = false
    var stickerShadow: Color?
    /// R9: a hero gets more air than a panel; a row keeps the compact density.
    var role: CardRole = .panel
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.rowGap, content: content)
            .padding(padding ?? resolvedPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themedSurface(.card, stickerShadow: stickerShadow)
            .rotationEffect(.degrees(sticker && theme.decorated ? -1.5 : 0))
    }

    private var resolvedPadding: CGFloat {
        if let padding { return padding }
        if compact || role == .row { return theme.space.cardPaddingCompact }
        if role == .hero { return theme.space.cardPadding + Space.s }
        return theme.space.cardPadding
    }
}

/// Screen title. Tagged uses the display face plus a marker underline (decoration in headers only).
struct TScreenHeader: View {
    @Environment(\.theme) private var theme
    @Environment(\.screenMode) private var mode
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.captionGap) {
            Text(title)
                .font(mode == .ritual ? (theme.ritualTitleFont ?? theme.type.display) : theme.type.display)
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
                    .padding(.top, theme.decorated ? Space.s : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Section label above a group of cards. One left edge: header, label and card all start at the
/// screen margin. The extra top padding turns the block gap into a section gap; label to card
/// stays the block gap.
struct TSectionLabel: View {
    @Environment(\.theme) private var theme
    var text: String

    var body: some View {
        Text(text.uppercased())
            .font(theme.plateTitleFont ?? theme.type.caption.weight(.semibold))
            .tracking(theme.plateTitleFont == nil ? 1.2 : 1.96)
            .foregroundStyle(theme.palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, theme.space.sectionGap - theme.space.blockGap)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Themed sheet: re-injects the theme and uses the theme backdrop.
/// `scrolls: true` wraps the content in a ScrollView (header stays pinned) so it stays reachable at
/// accessibility text sizes. Leave it false when the content already scrolls (a List or ScrollView).
struct TSheet<SheetContent: View>: ViewModifier {
    @Environment(\.theme) private var theme
    @Binding var isPresented: Bool
    var title: String
    var scrolls = false
    @ViewBuilder var sheetContent: () -> SheetContent

    func body(content: Content) -> some View {
        content.overlay {
            if isPresented && theme.plate != nil { DitherScrim().allowsHitTesting(false) }
        }.sheet(isPresented: $isPresented) {
            VStack(alignment: .leading, spacing: Space.l) {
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
                if scrolls {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.l) { sheetContent() }
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .scrollIndicators(.hidden)
                } else {
                    sheetContent()
                    Spacer(minLength: 0)
                }
            }
            .padding(theme.space.margin)
            .environment(\.theme, theme)
            .environment(\.tabBarClearance, 0)   // sheets cover the tab bar
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(theme.plate == nil ? nil : 0)
            .presentationBackground {
                ThemedBackdrop(animated: false).environment(\.theme, theme)
            }
            .preferredColorScheme(theme.colorScheme)
        }
    }
}

extension View {
    func tSheet<C: View>(isPresented: Binding<Bool>, title: String, scrolls: Bool = false,
                         @ViewBuilder content: @escaping () -> C) -> some View {
        modifier(TSheet(isPresented: isPresented, title: title, scrolls: scrolls, sheetContent: content))
    }
}
