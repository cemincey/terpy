import CoreText
import SwiftUI
import UIKit

/// Bundled fonts for the Tagged theme (§8.4). Both are SIL OFL 1.1, shipped unmodified from the
/// official google/fonts repository with their license files (`App/Resources/Fonts/*-OFL.txt`).
@MainActor
enum TerpyFonts {
    static let displayPostScript = "SedgwickAveDisplay-Regular"
    /// Space Grotesk ships as one variable font (wght 300–700); its default instance is Light.
    static let groteskPostScript = "SpaceGrotesk-Light"

    static let files = ["SedgwickAveDisplay-Regular", "SpaceGrotesk[wght]"]
    static let licenses: [(family: String, file: String)] = [
        ("Sedgwick Ave Display", "SedgwickAveDisplay-OFL"),
        ("Space Grotesk", "SpaceGrotesk-OFL"),
    ]

    /// Registers the bundled fonts for this process. Safe to call more than once.
    static func register() {
        for name in files {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    static func licenseText(_ file: String) -> String {
        guard let url = Bundle.main.url(forResource: file, withExtension: "txt"),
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
