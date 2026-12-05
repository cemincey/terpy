import AppIntents
import CoreText
import SwiftUI
import WidgetKit

/// Extension-local plate primitives. No Theme / TerpyKit dependency. IBM Plex Mono ships in this
/// extension too; CoreText registration is process-local and custom fonts scale with Dynamic Type.
struct WidgetInstrumentStyle {
    var palette: WidgetPalette
    var base: Color { Color(terpyHex: palette.background) }
    var ink: Color { Color(terpyHex: palette.text) }
    // Full ink metadata stays readable in every sub-palette without variant-name special cases.
    var secondary: Color { ink }
    var alarm: Color { Color(terpyHex: palette.alarm ?? palette.text) }
    var face: WidgetFace { palette.face ?? .mono }
    var showsMarks: Bool { palette.marks ?? true }
    var showsRules: Bool { palette.rules ?? false }
    var alarmLabel: Color {
        let fill = palette.alarm ?? palette.text
        return WidgetStyle.contrast(fill, palette.background) >= 4.5
            ? base : WidgetStyle.label(onHex: fill)
    }

    @MainActor private static var fontsRegistered = false

    /// The plate face for this palette. Signal stays monospaced, Foundry is condensed, Vellum is
    /// serif; Alchemy and the legacy plate themes keep the IBM Plex Mono face they shipped with.
    @MainActor
    func font(_ size: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        switch face {
        case .mono:
            return WidgetInstrumentStyle.mono(size, weight: weight)
        case .condensed:
            return Font.system(size, design: .default).weight(weight).width(.condensed)
        case .serif:
            return Font.system(size, design: .serif).weight(weight)
        case .system:
            return Font.system(size, design: .default).weight(weight)
        }
    }

    @MainActor static func mono(_ size: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        if !fontsRegistered {
            fontsRegistered = true
            for file in ["IBMPlexMonoRegular", "IBMPlexMonoMedium"] {
                if let url = Bundle.main.url(forResource: file, withExtension: "ttf") {
                    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                }
            }
        }
        let points: CGFloat
        switch size {
        case .largeTitle: points = 34
        case .title: points = 28
        case .title2: points = 22
        case .title3: points = 20
        case .headline, .body: points = 17
        case .callout: points = 16
        case .subheadline: points = 15
        case .footnote: points = 13
        case .caption: points = 12
        case .caption2: points = 11
        @unknown default: points = 17
        }
        let medium = weight == .bold || weight == .semibold || weight == .medium || weight == .heavy
        return .custom(medium ? "IBMPlexMono-Medium" : "IBMPlexMono-Regular", size: points, relativeTo: size)
    }

    /// Dynamic Island's ground is system black, even when the Lock Screen uses a light palette.
    /// Invert the same base/ink pair when necessary; retain the exact variant metadata.
    var island: WidgetInstrumentStyle {
        guard WidgetStyle.luminance(palette.background) > WidgetStyle.luminance(palette.text) else { return self }
        var p = palette
        p.background = palette.text
        p.text = palette.background
        p.accent = palette.background
        p.accent2 = palette.background
        return WidgetInstrumentStyle(palette: p)
    }
}

/// Registration marks stay inside the system's widget clipping bounds. All geometry is square.
struct WidgetPlateFrame: Shape {
    /// R10 capabilities: Foundry has no registration marks; Vellum draws a bottom rule and margin.
    var showsMarks = true
    var showsRules = false

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRect(rect.insetBy(dx: 3, dy: 3))
        let length: CGFloat = 7
        if showsMarks {
            for x in [rect.minX, rect.maxX] {
                for y in [rect.minY, rect.maxY] {
                    let dx: CGFloat = x == rect.minX ? length : -length
                    let dy: CGFloat = y == rect.minY ? length : -length
                    p.move(to: CGPoint(x: x, y: y + dy))
                    p.addLine(to: CGPoint(x: x, y: y))
                    p.addLine(to: CGPoint(x: x + dx, y: y))
                }
            }
        }
        if showsRules {
            p.move(to: CGPoint(x: rect.minX + 3, y: rect.maxY - 9))
            p.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.maxY - 9))
            p.move(to: CGPoint(x: rect.minX + 9, y: rect.minY + 3))
            p.addLine(to: CGPoint(x: rect.minX + 9, y: rect.maxY - 9))
        }
        return p
    }
}

struct WidgetPlateMeter: View {
    var progress: Double
    var style: WidgetInstrumentStyle
    var cells: Int = 10

    var body: some View {
        let filled = WidgetPalette.filledCells(progress: progress, count: cells)
        HStack(spacing: 2) { // space-ok: segmented cell geometry
            ForEach(0..<max(1, cells), id: \.self) { cell in
                Rectangle()
                    .fill(cell < filled ? style.ink : style.base)
                    .overlay { Rectangle().strokeBorder(style.ink.opacity(0.48), lineWidth: 1) }
            }
        }
        .frame(height: 8) // space-ok: instrument cell geometry
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Level")
        .accessibilityValue("\(WidgetPalette.filledCells(progress: progress, count: 100)) percent")
    }
}

/// True-colour data lives only in this framed swatch; surrounding labels/meters stay duotone.
struct WidgetPlateSwatch: View {
    var hex: UInt32
    var style: WidgetInstrumentStyle

    var body: some View {
        Rectangle().fill(Color(terpyHex: hex))
            .frame(width: 10, height: 10) // space-ok: data swatch geometry
            .padding(2) // space-ok: frame separates true colour from the plate
            .overlay { Rectangle().strokeBorder(style.ink, lineWidth: 1) }
            .accessibilityHidden(true)
    }
}

struct WidgetPlateButtonStyle: ButtonStyle {
    var style: WidgetInstrumentStyle
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        let fill = destructive ? style.alarm : style.ink
        let label = destructive ? style.alarmLabel : style.base
        configuration.label
            .foregroundStyle(configuration.isPressed ? fill : label)
            .background(configuration.isPressed ? label : fill)
            .overlay { Rectangle().strokeBorder(fill, lineWidth: 1) }
            .contentShape(Rectangle())
    }
}

struct WidgetPlateStopButton: View {
    var style: WidgetInstrumentStyle

    var body: some View {
        Button(intent: StopHeatIntent()) {
            Text("△ Stop")
                .font(style.font(.headline, weight: .bold))
                .frame(maxWidth: .infinity, minHeight: 44) // space-ok: minimum tap target
        }
        .buttonStyle(WidgetPlateButtonStyle(style: style, destructive: true))
        .layoutPriority(2)
        .accessibilityLabel("Stop heat")
    }
}

struct WidgetPlateHeatButtons: View {
    var state: TerpyActivityAttributes.ContentState
    var style: WidgetInstrumentStyle

    var body: some View {
        if ["preheat", "ready", "active", "cooldown"].contains(state.phase) {
            HStack(spacing: Space.s) {
                WidgetPlateStopButton(style: style)
                if state.phase == "ready" || state.phase == "active" {
                    Button(intent: BoostHeatIntent()) {
                        Text(state.boosts > 0 ? "Boost ×\(state.boosts)" : "Boost")
                            .font(style.font(.caption, weight: .semibold))
                            .padding(.horizontal, Space.s)
                            .frame(minHeight: 44) // space-ok: minimum tap target
                    }
                    .buttonStyle(WidgetPlateButtonStyle(style: style))
                    .accessibilityHint("Adds the profile's boost temperature and time")
                }
            }
        } else if state.phase == "cooldown" {
            Text("Heater off · cooling down").font(style.font(.caption))
        }
    }
}
