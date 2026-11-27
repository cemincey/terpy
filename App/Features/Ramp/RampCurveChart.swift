import SwiftUI
import TerpyKit

/// Where a running ramp is on its curve, from what the dashboard already knows. The ramp starts when
/// the cycle is Ready and the preset curves are stretched to the slot's time, so "curve length minus
/// time remaining" tracks it. Approximate [UNCONFIRMED until the on-device step]; the marker is a guide,
/// the setpoint text comes straight from the device's live target.
enum RampProgress {
    static func position(of curve: RampCurve, timeRemaining: Int) -> Double {
        Swift.min(Swift.max(curve.durationS - Double(timeRemaining), 0), curve.durationS)
    }

    static func nextKeyframe(of curve: RampCurve, after t: Double) -> RampKeyframe? {
        curve.sortedKeyframes.first { $0.timeS > t + 0.5 }
    }
}

/// A ramp curve drawn large against the slot's base temperature and time, with an optional live marker.
/// Read-only; editing happens on `RampEditorScreen`.
struct RampCurveChart: View {
    @Environment(\.theme) private var theme
    var curve: RampCurve
    /// The slot's own temperature, drawn as a dashed reference line.
    var baseF: Double?
    var celsius: Bool
    /// Seconds into the ramp for the live marker; nil = none.
    var markerS: Double?
    var height: CGFloat = 168

    private var maxT: Double { Swift.max(curve.durationS, 1) }
    private var lowF: Double {
        let temps = curve.keyframes.map(\.tempF) + (baseF.map { [$0] } ?? [])
        return (temps.min() ?? 0) - 10
    }
    private var highF: Double {
        let temps = curve.keyframes.map(\.tempF) + (baseF.map { [$0] } ?? [])
        return (temps.max() ?? 1) + 10
    }

    private func point(_ t: Double, _ f: Double, _ size: CGSize) -> CGPoint {
        let span = Swift.max(highF - lowF, 1)
        return CGPoint(x: CGFloat(t / maxT) * size.width,
                       y: size.height - CGFloat((f - lowF) / span) * size.height)
    }

    private func curvePath(_ size: CGSize) -> Path {
        var path = Path()
        let steps = 48
        for i in 0...steps {
            let t = maxT * Double(i) / Double(steps)
            guard let f = curve.value(at: t) else { continue }
            let pt = point(t, f, size)
            if path.isEmpty { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        return path
    }

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: Space.xs) {
            GeometryReader { geo in
                let size = geo.size
                ZStack(alignment: .topLeading) {
                    grid(size)
                    if let baseF {
                        Path { path in
                            path.move(to: point(0, baseF, size))
                            path.addLine(to: point(maxT, baseF, size))
                        }
                        .stroke(p.textSecondary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    }
                    curvePath(size)
                        .stroke(p.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    ForEach(Array(curve.sortedKeyframes.enumerated()), id: \.offset) { _, k in
                        Circle().fill(p.accentText)
                            .frame(width: 8, height: 8)
                            .position(point(k.timeS, k.tempF, size))
                    }
                    if let markerS {
                        marker(markerS, size)
                    }
                }
            }
            .frame(height: height)
            .padding(Space.s)
            .themedSurface(.control)
            AdaptiveRow {
                Text("\(ProfileFormat.temp(lowF + 10, celsius: celsius)) – \(ProfileFormat.temp(highF - 10, celsius: celsius))")
                Spacer(minLength: Space.s)
                Text("0 – \(Int(maxT)) s")
            }
            .font(theme.type.caption)
            .foregroundStyle(p.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ramp curve")
        .accessibilityValue(summary)
    }

    private func grid(_ size: CGSize) -> some View {
        Path { path in
            for i in 0...4 {
                let y = size.height * CGFloat(i) / 4
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        .stroke(theme.palette.track, lineWidth: 1)
    }

    private func marker(_ t: Double, _ size: CGSize) -> some View {
        let f = curve.value(at: t) ?? curve.keyframes.first?.tempF ?? 0
        let pt = point(t, f, size)
        return ZStack {
            Path { path in
                path.move(to: CGPoint(x: pt.x, y: 0))
                path.addLine(to: CGPoint(x: pt.x, y: size.height))
            }
            .stroke(theme.palette.warning, lineWidth: 1.5)
            Circle().fill(theme.palette.warning)
                .frame(width: 12, height: 12)
                .position(pt)
        }
    }

    private var summary: String {
        let ks = curve.sortedKeyframes
        guard let first = ks.first, let last = ks.last else { return "Empty" }
        return "From \(ProfileFormat.temp(first.tempF, celsius: celsius)) to \(ProfileFormat.temp(last.tempF, celsius: celsius)) over \(Int(maxT)) seconds, \(ks.count) points"
    }
}
