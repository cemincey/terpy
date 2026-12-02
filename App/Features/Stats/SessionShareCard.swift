import SwiftUI
import TerpyKit

/// What the share card shows. Default copy: temperature, time at temperature, steadiness, date.
/// No pull or consumption counts, no app-store or other branding.
struct SessionShareContent: Equatable {
    var temperature: String
    var timeAtTemp: String
    var steadiness: String?
    var date: String

    static func make(record: SessionHistoryRecord, analysis: CycleAnalysis?, steadinessPct: Double?, unit: TempUnit) -> SessionShareContent {
        SessionShareContent(
            temperature: M8Format.temp(record.targetTempF, unit),
            timeAtTemp: CycleRecap.clock(analysis?.timeAtTempS ?? 0),
            steadiness: steadinessPct.map { "\(Int($0.rounded()))%" },
            date: record.startedAt.formatted(date: .long, time: .omitted))
    }

    var rows: [(label: String, value: String)] {
        var out = [(label: "Temperature", value: temperature), (label: "Time at temp", value: timeAtTemp)]
        if let steadiness { out.append((label: "Steadiness", value: steadiness)) }
        return out
    }
}

/// The story-size card (1080x1920 px). Laid out at 360x640 pt and rendered at 3x, so the type and
/// spacing tokens keep their normal scale. Themed only through the palette, type and `Space` tokens.
struct SessionShareCard: View {
    static let size = CGSize(width: 360, height: 640)
    static let renderScale: CGFloat = 3

    @Environment(\.theme) private var theme
    var content: SessionShareContent
    var curve: [SessionHistoryRecord.TelemetryPoint]

    var body: some View {
        let p = theme.palette
        ZStack {
            LinearGradient(colors: [p.background, p.backgroundAlt], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: Space.xl) {
                Spacer(minLength: 0)
                CurveShape(points: curve)
                    .stroke(p.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .frame(height: 120)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.l) {
                    ForEach(content.rows, id: \.label) { row in
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(row.label).font(theme.type.callout).foregroundStyle(p.textSecondary)
                            Text(row.value).font(theme.type.numerals).foregroundStyle(p.textPrimary)
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }
                }
                Text(content.date).font(theme.type.callout).foregroundStyle(p.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(Space.xxl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.dynamicTypeSize, .large)
    }
}

private struct CurveShape: Shape {
    var points: [SessionHistoryRecord.TelemetryPoint]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count > 1, let t0 = points.first?.t, let t1 = points.last?.t, t1 > t0,
              let lo = points.map(\.tempF).min(), let hi = points.map(\.tempF).max() else { return path }
        let span = Swift.max(hi - lo, 1)
        for (i, pt) in points.enumerated() {
            let x = rect.minX + rect.width * CGFloat((pt.t - t0) / (t1 - t0))
            let y = rect.maxY - rect.height * CGFloat((pt.tempF - lo) / span)
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}

/// Renders the card to a 1080x1920 image and offers it through `ShareLink`.
struct SessionShareButton: View {
    @Environment(\.theme) private var theme
    var content: SessionShareContent
    var curve: [SessionHistoryRecord.TelemetryPoint]
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                ShareLink(item: Image(uiImage: image),
                          preview: SharePreview("Session card", image: Image(uiImage: image))) {
                    Label("Share as image", systemImage: "square.and.arrow.up")
                        .font(theme.type.label)
                        .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("session.shareImage")
            } else {
                Text("Preparing the share image…").font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
            }
        }
        .task(id: renderKey) { render() }
    }

    private var renderKey: String { "\(theme.id)-\(theme.isDark)-\(content.temperature)-\(content.timeAtTemp)-\(content.steadiness ?? "")-\(content.date)" }

    @MainActor private func render() {
        let renderer = ImageRenderer(content: SessionShareCard(content: content, curve: curve).environment(\.theme, theme))
        renderer.scale = SessionShareCard.renderScale
        image = renderer.uiImage
    }
}
