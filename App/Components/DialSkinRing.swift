import SwiftUI

/// The dial's thick temperature ring drawn in an equipped `DialSkin` (§5.4). Same 270-degree sweep, same
/// radius and same line width as the solid ring, so geometry and readability are unchanged: the unfilled
/// part is always visible as a track, and the filled part always ends exactly at `fraction`.
/// Greedy in size (like the shapes it draws); `radius` is only used to size dashes along the arc.
struct DialSkinRing: View {
    var skin: DialSkin
    /// 0...1: how far the heat fill reaches along the sweep.
    var fraction: Double
    var radius: CGFloat
    var width: CGFloat
    var colors: [Color]
    var track: Color
    var glow: Color?
    var glowRadius: CGFloat = 0

    private var sweepLength: CGFloat { radius * CGFloat(DialArc.sweepDegrees) * CGFloat.pi / 180 }

    /// Distance between repeated marks when the sweep holds `count` of them.
    private func period(_ count: Int) -> CGFloat { sweepLength / CGFloat(Swift.max(count, 1)) }

    private var fillStyle: AngularGradient {
        let safe: [Color] = colors.isEmpty ? [track] : colors
        return AngularGradient(colors: safe, center: .center,
                               startAngle: .degrees(DialArc.startDegrees),
                               endAngle: .degrees(DialArc.startDegrees + DialArc.sweepDegrees))
    }

    private var capDegrees: Double { Double(width / 2 / Swift.max(radius, 1)) * 180 / Double.pi }

    var body: some View {
        ZStack {
            trackArc
            fillArcs
                .shadow(color: glow ?? Color.clear, radius: glow == nil ? 0 : glowRadius)
        }
    }

    // MARK: Track

    /// Dashed skins show their marks in the track too, so the whole sweep reads as one gauge.
    @ViewBuilder private var trackArc: some View {
        if let style = dashStyle {
            DialArc(from: 0, to: 1, capDegrees: 0).stroke(track, style: style)
        } else {
            DialArc(from: 0, to: 1, capDegrees: capDegrees)
                .stroke(track, style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }

    // MARK: Fill

    @ViewBuilder private var fillArcs: some View {
        if let style = dashStyle {
            DialArc(from: 0, to: fraction, capDegrees: 0).stroke(fillStyle, style: style)
        } else if skin == .cometTail {
            cometFill
        } else if skin == .tapered {
            taperedFill
        } else if skin == .braided {
            braidedFill
        } else {
            DialArc(from: 0, to: fraction, capDegrees: capDegrees)
                .stroke(fillStyle, style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }

    /// The simple repeated-mark skins. nil for the skins drawn from several arcs.
    private var dashStyle: StrokeStyle? {
        switch skin {
        case .segmented:
            let p = period(27)
            return StrokeStyle(lineWidth: width, lineCap: .butt, dash: [p * 0.78, p * 0.22])
        case .dotted:
            let p = period(34)
            return StrokeStyle(lineWidth: width * 0.55, lineCap: .round, dash: [0.01, p])
        case .ticked:
            let p = period(52)
            return StrokeStyle(lineWidth: width, lineCap: .butt, dash: [2.5, p - 2.5])
        case .dashed:
            let p = period(13)
            return StrokeStyle(lineWidth: width, lineCap: .butt, dash: [p * 0.64, p * 0.36])
        case .solid, .cometTail, .tapered, .braided, .instrument:
            return nil
        }
    }

    /// A faint full fill plus six nested arcs that all end at the head, so the colour deepens toward it.
    private var cometFill: some View {
        ZStack {
            DialArc(from: 0, to: fraction, capDegrees: capDegrees)
                .stroke(fillStyle, style: StrokeStyle(lineWidth: width, lineCap: .round))
                .opacity(0.3)
            ForEach(0..<6, id: \.self) { i in
                let reach: Double = 0.36 * Double(i + 1) / 6
                DialArc(from: Swift.max(fraction - reach, 0), to: fraction, capDegrees: capDegrees)
                    .stroke(fillStyle, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .opacity(0.22)
            }
        }
    }

    /// The fill grows from a thin line to the full width at the head, in sixteen slices.
    private var taperedFill: some View {
        ZStack {
            ForEach(0..<16, id: \.self) { i in
                let a: Double = fraction * Double(i) / 16
                let b: Double = Swift.min(fraction * Double(i + 1) / 16 + 0.004, fraction)
                let w: CGFloat = width * CGFloat(0.3 + 0.7 * Double(i + 1) / 16)
                DialArc(from: a, to: b, capDegrees: 0)
                    .stroke(fillStyle, style: StrokeStyle(lineWidth: w, lineCap: .butt))
            }
        }
    }

    /// Two interleaved dash strands, offset by half a period.
    private var braidedFill: some View {
        let p = period(18)
        let first = StrokeStyle(lineWidth: width * 0.62, lineCap: .butt, dash: [p * 0.55, p * 0.45])
        let second = StrokeStyle(lineWidth: width * 0.62, lineCap: .butt, dash: [p * 0.55, p * 0.45],
                                 dashPhase: p * 0.5)
        return ZStack {
            DialArc(from: 0, to: fraction, capDegrees: 0).stroke(fillStyle, style: first)
            DialArc(from: 0, to: fraction, capDegrees: 0).stroke(fillStyle, style: second).opacity(0.55)
        }
    }
}

/// A small static preview of a skin for the Collection screen (decorative; the row carries the label).
struct DialSkinPreview: View {
    @Environment(\.theme) private var theme
    var skin: DialSkin
    var size: CGFloat = 56

    var body: some View {
        let width: CGFloat = size * 0.14
        let radius: CGFloat = size / 2 - width
        DialSkinRing(skin: skin, fraction: 0.66, radius: radius, width: width,
                     colors: theme.palette.heatStops, track: theme.palette.track, glow: nil)
            .padding(width)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
