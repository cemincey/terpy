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
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) * 0.43
            let width: CGFloat = 12
            let f = min(max(temperatureFraction, 0), 1)
            let cycle = min(max(cycleFraction, 0), 1)
            let cells = 60
            for i in 0..<cells {
                let from = Double(i) / Double(cells)
                let to = (Double(i) + 0.76) / Double(cells)
                var arc = Path()
                arc.addArc(center: center, radius: radius,
                           startAngle: .degrees(135 + 270 * from), endAngle: .degrees(135 + 270 * to), clockwise: false)
                ctx.stroke(arc, with: .color(theme.palette.track), style: StrokeStyle(lineWidth: width, lineCap: .butt))
                // Every fifth division is an engraved major tick. All positions are fixed.
                let a = (135 + 270 * from) * Double.pi / 180
                let inner = radius + width * 0.7
                let outer = inner + (i % 5 == 0 ? 8.0 : 3.0)
                var tick = Path()
                tick.move(to: CGPoint(x: center.x + inner * cos(a), y: center.y + inner * sin(a)))
                tick.addLine(to: CGPoint(x: center.x + outer * cos(a), y: center.y + outer * sin(a)))
                ctx.stroke(tick, with: .color(i % 5 == 0 ? theme.palette.textPrimary : theme.palette.stroke), lineWidth: 1)
            }
            // Stable ordered dither: integer 2pt cells, clipped mathematically to each segment.
            let cell: CGFloat = 2
            var dots = Path()
            for y in 0..<Int(size.height / cell) {
                for x in 0..<Int(size.width / cell) {
                    let dx = (CGFloat(x) + 0.5) * cell - center.x
                    let dy = (CGFloat(y) + 0.5) * cell - center.y
                    let distance = hypot(dx, dy)
                    guard abs(distance - radius) <= width / 2 else { continue }
                    var degrees = atan2(dy, dx) * 180 / .pi - 135
                    if degrees < 0 { degrees += 360 }
                    let position = degrees / 270
                    guard position <= f, position <= 1, (position * Double(cells)).truncatingRemainder(dividingBy: 1) <= 0.76 else { continue }
                    if Bayer.isInk(x: x, y: y, density: 0.24 + 0.76 * position) {
                        dots.addRect(CGRect(x: CGFloat(x) * cell, y: CGFloat(y) * cell, width: cell, height: cell))
                    }
                }
            }
            ctx.fill(dots, with: .color(theme.palette.textPrimary))
            // Inner cycle ledger; a complete cell means a complete interval, never a rotating ornament.
            let count = 36
            let filled = SegmentedFill.filledCells(fraction: cycle, cells: count)
            for i in 0..<count {
                var arc = Path()
                arc.addArc(center: center, radius: radius - 14,
                           startAngle: .degrees(135 + 270 * Double(i) / Double(count)),
                           endAngle: .degrees(135 + 270 * (Double(i) + 0.7) / Double(count)), clockwise: false)
                ctx.stroke(arc, with: .color(i < filled ? theme.palette.textPrimary : theme.palette.track), lineWidth: 2)
            }
        }
        .allowsHitTesting(false)
    }
}
