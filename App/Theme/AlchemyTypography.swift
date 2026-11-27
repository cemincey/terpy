import SwiftUI
import UIKit

/// OPUS MAGNUM I.1's bundled type stack. Font sizes scale with UIFontMetrics;
/// controls and data always use Plex Mono, never the decorative display faces.
@MainActor
enum AlchemyTypography {
    /// Cormorant weight follows the rendered size: 300 ≥40 pt, 400 ≥20 pt, 500 below.
    static func display(_ ctx: ThemeContext, size: CGFloat) -> Font {
        let traits = UITraitCollection(preferredContentSizeCategory: ctx.dynamicType.contentSizeCategory)
        let scaledSize = UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: size, compatibleWith: traits)
        let name = scaledSize >= 40 ? "CormorantGaramond-Light"
            : scaledSize >= 20 ? "CormorantGaramond-Regular" : "CormorantGaramond-Medium"
        return TerpyFonts.alchemy(name, size: size, relativeTo: .largeTitle, ctx.dynamicType)
    }

    /// Short uppercase plate titles only. Apply `.tracking(size * 0.14)` to the Text;
    /// tracking and capitalization belong to the text, not a Font value.
    static func caps(_ ctx: ThemeContext, size: CGFloat) -> Font {
        TerpyFonts.alchemy(size < 16 ? "Cinzel-Medium" : "Cinzel-Regular",
                           size: size, relativeTo: .headline, ctx.dynamicType)
    }

    static func mono(_ ctx: ThemeContext, size: CGFloat, medium: Bool = false,
                     relativeTo style: UIFont.TextStyle = .body) -> Font {
        TerpyFonts.alchemy(medium ? "IBMPlexMono-Medium" : "IBMPlexMono-Regular",
                           size: size, relativeTo: style, ctx.dynamicType, monospace: true)
            .monospacedDigit()
    }
}

extension ThemeTypography {
    @MainActor
    static func alchemy(_ ctx: ThemeContext) -> ThemeTypography {
        ThemeTypography(
            display: AlchemyTypography.mono(ctx, size: 28, medium: true, relativeTo: .title1),
            celebration: AlchemyTypography.mono(ctx, size: 56, medium: true, relativeTo: .largeTitle),
            title: AlchemyTypography.mono(ctx, size: 22, medium: true, relativeTo: .title2),
            headline: AlchemyTypography.mono(ctx, size: 17, medium: true, relativeTo: .headline),
            body: AlchemyTypography.mono(ctx, size: 17),
            callout: AlchemyTypography.mono(ctx, size: 16, relativeTo: .callout),
            caption: AlchemyTypography.mono(ctx, size: 12, relativeTo: .caption1),
            label: AlchemyTypography.mono(ctx, size: 17, medium: true),
            numeralsHero: AlchemyTypography.mono(ctx, size: 56, medium: true, relativeTo: .largeTitle),
            numerals: AlchemyTypography.mono(ctx, size: 24, medium: true, relativeTo: .title2),
            numeralsSmall: AlchemyTypography.mono(ctx, size: 15, medium: true, relativeTo: .subheadline)
        )
    }
}
