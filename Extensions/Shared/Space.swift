import SwiftUI

/// The one spacing scale (v2 R1, DECISIONS 2026-11-27): 4 · 8 · 12 · 16 · 24 · 32.
/// Feature views use these names (or `theme.space` roles) for every padding and stack spacing, the
/// same way they use palette tokens for colour. `scripts/check-spacing.ps1` fails on a bare number.
/// Lives in Extensions/Shared so widgets and Live Activities use the same scale.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}
