import CoreText
import SwiftUI
import UIKit

/// Offline Tagged and Alchemy fonts. Every shipped font is unmodified and licensed under
/// SIL OFL 1.1; all license texts are available in Settings → About → Font licenses.
@MainActor
enum TerpyFonts {
    static let displayPostScript = "SedgwickAveDisplay-Regular"
    /// Space Grotesk ships as one variable font (wght 300–700); its default instance is Light.
    static let groteskPostScript = "SpaceGrotesk-Light"

    static let files = [
        "SedgwickAveDisplay-Regular", "SpaceGrotesk[wght]",
        "CormorantGaramondLight", "CormorantGaramondRegular", "CormorantGaramondMedium",
        "CinzelRegular", "CinzelMedium", "IBMPlexMonoRegular", "IBMPlexMonoMedium",
    ]
    static let licenses: [(family: String, file: String)] = [
        ("Sedgwick Ave Display", "SedgwickAveDisplay-OFL"),
        ("Space Grotesk", "SpaceGrotesk-OFL"),
        ("Cormorant Garamond", "OFL-cormorantgaramond"),
        ("Cinzel", "OFL-cinzel"),
        ("IBM Plex Mono", "OFL-ibmplexmono"),
    ]

    private static var registered = false

    /// Registers all bundled faces once. Legacy Tagged PostScript names stay unchanged.
    static func register() {
        guard !registered else { return }
        registered = true
        for name in files {
            guard let url = resourceURL(name, extension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// XcodeGen may flatten ordinary resources or preserve a folder reference.
    static func resourceURL(_ name: String, extension ext: String) -> URL? {
        for directory: String? in [nil, "Fonts", "Resources/Fonts", "Alchemy", "Resources/Alchemy"] {
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: directory) {
                return url
            }
        }
        return nil
    }

    /// A registered static face, scaled once with UIFontMetrics and explicit Dynamic Type traits.
    /// Plex Mono remains the fallback for functional text; display fallbacks are serif only.
    static func alchemy(_ postScript: String, size: CGFloat, relativeTo style: UIFont.TextStyle,
                        _ dt: DynamicTypeSize, monospace: Bool = false) -> Font {
        register()
        let fallback: UIFont = monospace
            ? .monospacedSystemFont(ofSize: size, weight: .regular)
            : UIFont(descriptor: UIFont.systemFont(ofSize: size).fontDescriptor.withDesign(.serif)
                     ?? UIFont.systemFont(ofSize: size).fontDescriptor, size: size)
        let base = UIFont(name: postScript, size: size) ?? fallback
        return Font(scaled(base, style, dt) as CTFont)
    }

    static func licenseText(_ file: String) -> String {
        guard let url = resourceURL(file, extension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "License file missing from the bundle."
        }
        return text
    }

    /// Sedgwick Ave Display, scaled with Dynamic Type relative to `style`.
    static func display(_ size: CGFloat, relativeTo style: UIFont.TextStyle, _ dt: DynamicTypeSize) -> Font {
        let base = UIFont(name: displayPostScript, size: size) ?? .systemFont(ofSize: size, weight: .black)
        return Font(scaled(base, style, dt) as CTFont)
    }

    /// Space Grotesk at a variable weight (300–700), scaled with Dynamic Type.
    static func grotesk(_ size: CGFloat, weight: CGFloat, relativeTo style: UIFont.TextStyle,
                        _ dt: DynamicTypeSize, monospacedDigits: Bool = false) -> Font {
        let wghtTag = 0x7767_6874 // 'wght'
        var attrs: [UIFontDescriptor.AttributeName: Any] = [
            .name: groteskPostScript,
            UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wghtTag: weight],
        ]
        if monospacedDigits {
            attrs[.featureSettings] = [[
                UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
                UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector,
            ]]
        }
        let base: UIFont
        if UIFont(name: groteskPostScript, size: size) != nil {
            base = UIFont(descriptor: UIFontDescriptor(fontAttributes: attrs), size: size)
        } else {
            base = .systemFont(ofSize: size, weight: weight >= 600 ? .semibold : .regular)
        }
        return Font(scaled(base, style, dt) as CTFont)
    }

    private static func scaled(_ font: UIFont, _ style: UIFont.TextStyle, _ dt: DynamicTypeSize) -> UIFont {
        let traits = UITraitCollection(preferredContentSizeCategory: dt.contentSizeCategory)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font, compatibleWith: traits)
    }
}
