import SwiftUI

/// Shipped 1-bit alpha masks. Native dimensions are recorded in AlchemyAssetManifest.json.
enum AlchemyArt: String, CaseIterable, Sendable {
    case squaringCircle = "AlchemyPlate-SquaringCircle"
    case sigil = "AlchemySigil"

    var nativeSize: CGSize {
        switch self {
        case .squaringCircle: CGSize(width: 160, height: 153)
        case .sigil: CGSize(width: 96, height: 96)
        }
    }
}

/// Decorative only: never an accessibility element or hit target, and never rotates.
/// Source pixels occupy an integer number of points (therefore integer device pixels
/// on iOS 2×/3× displays). No scaledToFit or fractional geometry-driven resizing.
struct AlchemyArtView: View {
    @Environment(\.theme) private var theme
    var art: AlchemyArt
    var scale: Int

    init(_ art: AlchemyArt = .squaringCircle, scale: Int = 1) {
        self.art = art
        self.scale = max(1, scale)
    }

    var body: some View {
        Image(decorative: art.rawValue)
            .renderingMode(.template)
            .resizable()
            .interpolation(.none)
            .antialiased(false)
            .frame(width: art.nativeSize.width * CGFloat(scale),
                   height: art.nativeSize.height * CGFloat(scale))
            .foregroundStyle(theme.palette.textPrimary)
            .fixedSize()
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}

/// Plain provenance is available under About in every theme; the artwork carries no information.
struct AlchemyArtProvenanceView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        TScreen(id: "settings.artProvenance", title: "Art provenance", showsNavBar: true, mode: .laboratory) {
            TCard {
                AlchemyArtView(.squaringCircle)
                Text("ALCHEMY")
                    .font(AlchemyTypography.caps(theme.context, size: 20))
                    .tracking(2.8)
                    .foregroundStyle(theme.palette.textPrimary)
                Text("Emblem XXI: Squaring the Circle")
                    .font(AlchemyTypography.display(theme.context, size: 18))
                    .foregroundStyle(theme.palette.textPrimary)
                Text(provenance)
                    .font(theme.type.callout)
                    .foregroundStyle(theme.palette.textPrimary)
                    .textSelection(.enabled)
            }
            TCard {
                AlchemyArtView(.sigil)
                Text("Source files, sizes and SHA-256 hashes are bundled in AlchemyAssetManifest.json. No generated mystical imagery is used.")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
    }

    private var provenance: String {
        guard let url = TerpyFonts.resourceURL("AlchemyProvenance", extension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "Art provenance file missing from the bundle."
        }
        return text
    }
}
