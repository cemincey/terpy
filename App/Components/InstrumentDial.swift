import SwiftUI
import TerpyKit

/// A thermal instrument, not a reskinned knob. Fixed engraved ticks, a cell-segmented heat arc whose
/// Bayer density rises toward the target, a separate cycle ledger, and monospaced data. No part
/// rotates, glows or blurs. TDial owns all gestures and the single adjustable accessibility element.
struct InstrumentDial: View {
    @Environment(\.theme) private var theme
    var heater: Int?
    var target: Int
    var phase: String
    var running: Bool
    var temperatureFraction: Double
    var cycleFraction: Double
    var time: String
    var boosts: Int
    var celsius: Bool
    var diameter: CGFloat

    var body: some View {
        ZStack {
            Rectangle().fill(theme.palette.background)
                .overlay(Rectangle().stroke(theme.palette.stroke, lineWidth: theme.shape.hairline))
                .overlay(RegistrationMarks(length: 8, offset: 3).stroke(theme.palette.textPrimary, lineWidth: 1))
            engraving
            VStack(spacing: Space.s) {
                Text(phase.uppercased())
                    .font(theme.phaseFont ?? theme.type.caption)
                    .tracking(1.8)
                    .foregroundStyle(theme.palette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(heater.map(String.init) ?? "--")
                        .font(theme.type.numeralsHero)
                    Text(celsius ? "°C" : "°F").font(theme.type.caption)
                }
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                Text("TARGET \(target)°")
                    .font(theme.type.numeralsSmall)
                    .foregroundStyle(theme.palette.textSecondary)
                Rectangle().fill(theme.palette.stroke).frame(height: 1)
                HStack(spacing: Space.m) {
                    Label(time, systemImage: "timer")
                    Label(String(boosts), systemImage: "bolt")
                }
                .font(theme.type.numeralsSmall)
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .frame(width: diameter * 0.58)
            VStack {
                Spacer()
                Text("THERMAL / \(running ? "LIVE" : "IDLE")")
                    .font(theme.type.caption)
                    .tracking(1)
                    .foregroundStyle(theme.palette.textSecondary)
                    .padding(.bottom, Space.s)
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true) // the parent TDial exposes a single complete, adjustable element
    }

    private var engraving: some View {
        Canvas { context, size in drawInstrument(&context, size: size) }
            .allowsHitTesting(false)
    }

    private func drawInstrument(_ context: inout GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let radius: CGFloat = min(size.width, size.height) * 0.43
        drawTicks(&context, center: center, radius: radius)
        drawHeat(&context, center: center, radius: radius, size: size)
        drawCycle(&context, center: center, radius: radius - 14)
    }

    private func arc(center: CGPoint, radius: CGFloat, from: Double, to: Double) -> Path {
        var path = Path()
        path.addArc(center: center, radius: radius, startAngle: .degrees(135 + 270 * from),
                    endAngle: .degrees(135 + 270 * to), clockwise: false)
        return path
    }

    private func drawTicks(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        let cells = 60
        for i in 0..<cells {
            let from: Double = Double(i) / Double(cells)
            let to: Double = (Double(i) + 0.76) / Double(cells)
            context.stroke(arc(center: center, radius: radius, from: from, to: to),
                           with: .color(theme.palette.track), style: StrokeStyle(lineWidth: 12, lineCap: .butt))
            let angle: Double = (135 + 270 * from) * Double.pi / 180
            let cosine: CGFloat = CGFloat(cos(angle))
            let sine: CGFloat = CGFloat(sin(angle))
            let inner: CGFloat = radius + 8.4
            let outer: CGFloat = inner + (i % 5 == 0 ? 8 : 3)
            var tick = Path()
            tick.move(to: CGPoint(x: center.x + inner * cosine, y: center.y + inner * sine))
            tick.addLine(to: CGPoint(x: center.x + outer * cosine, y: center.y + outer * sine))
            let ink: Color = i % 5 == 0 ? theme.palette.textPrimary : theme.palette.stroke
            context.stroke(tick, with: .color(ink), lineWidth: 1)
        }
    }

    private func drawHeat(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat, size: CGSize) {
        let fraction: Double = min(max(temperatureFraction, 0), 1)
        let cell: CGFloat = 2
        var dots = Path()
        let rows: Int = Int(size.height / cell)
        let columns: Int = Int(size.width / cell)
        for y in 0..<rows {
            for x in 0..<columns {
                let dx: CGFloat = (CGFloat(x) + 0.5) * cell - center.x
                let dy: CGFloat = (CGFloat(y) + 0.5) * cell - center.y
                let distance: CGFloat = (dx * dx + dy * dy).squareRoot()
                guard abs(distance - radius) <= 6 else { continue }
                var degrees: Double = Double(atan2(dy, dx)) * 180 / Double.pi - 135
                if degrees < 0 { degrees += 360 }
                let position: Double = degrees / 270
                let cellPosition: Double = (position * 60).truncatingRemainder(dividingBy: 1)
                guard position <= fraction, position <= 1, cellPosition <= 0.76 else { continue }
                if Bayer.isInk(x: x, y: y, density: 0.24 + 0.76 * position) {
                    dots.addRect(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell))
                }
            }
        }
        context.fill(dots, with: .color(theme.palette.textPrimary))
    }

    private func drawCycle(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        let count = 36
        let filled = SegmentedFill.filledCells(fraction: cycleFraction, cells: count)
        for i in 0..<count {
            let from: Double = Double(i) / Double(count)
            let to: Double = (Double(i) + 0.7) / Double(count)
            let ink: Color = i < filled ? theme.palette.textPrimary : theme.palette.track
            context.stroke(arc(center: center, radius: radius, from: from, to: to), with: .color(ink), lineWidth: 2)
        }
    }
}
