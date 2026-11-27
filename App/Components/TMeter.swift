import SwiftUI
import TerpyKit

/// The one horizontal meter: battery and timer gauges, the draw meter, progress bars, the score bars.
/// A capsule track with a capsule fill for every theme except those with a `segmented` token, which get
/// `[■■■■□□□□]` cells (never a smooth bar, DESIGN.md §7.4). The capsule branch reproduces what each
/// call site drew before v2 R3, so the original five themes look the same.
struct TMeter: View {
    @Environment(\.theme) private var theme
    /// 0…1.
    var fraction: Double
    var height: CGFloat
    /// Fill colour; nil = the theme accent.
    var fill: Color?
    /// Track colour; nil = the theme track.
    var track: Color?
    /// The fill is at least this wide in the capsule branch (a visible nub at low values).
    var minFill: CGFloat = 0
    /// With `minFill`: whether a zero fraction still shows the nub.
    var emptyShowsMin = true
    /// A tick at this fraction (the Faceoff "too hard" line); nil = none.
    var marker: Double?

    var body: some View {
        let p = theme.palette
        let f: Double = fraction.isFinite ? Swift.min(Swift.max(fraction, 0), 1) : 0
        let fillColor: Color = theme.locksDuotone ? p.accent : (fill ?? p.accent)
        let trackColor: Color = track ?? p.track
        GeometryReader { geo in
            if let seg = theme.segmented {
                cells(width: geo.size.width, fraction: f, seg: seg, fill: fillColor, track: trackColor)
            } else {
                capsule(width: geo.size.width, fraction: f, fill: fillColor, track: trackColor)
            }
        }
        .frame(height: height)
    }

    private func capsule(width: CGFloat, fraction f: Double, fill: Color, track: Color) -> some View {
        let raw: CGFloat = width * CGFloat(f)
        let w: CGFloat = (f > 0 || emptyShowsMin) ? Swift.max(minFill, raw) : 0
        return ZStack(alignment: .leading) {
            Capsule().fill(track)
            Capsule().fill(fill).frame(width: w)
            if let marker {
                Rectangle()
                    .fill(theme.palette.textPrimary)
                    .frame(width: 2)
                    .offset(x: width * CGFloat(marker) - 1)
            }
        }
    }

    private func cells(width: CGFloat, fraction f: Double, seg: SegmentedStyle, fill: Color, track: Color) -> some View {
        let n: Int = SegmentedFill.cellCount(width: Double(width), cellWidth: Double(seg.cellWidth), gap: Double(seg.gap))
        let on: Int = SegmentedFill.filledCells(fraction: f, cells: n)
        let markCell: Int? = marker.map { Swift.min(Swift.max(Int(($0 * Double(n)).rounded(.down)), 0), n - 1) }
        return HStack(spacing: seg.gap) {
            ForEach(0..<n, id: \.self) { i in
                Rectangle()
                    .fill(i < on ? fill : track)
                    .overlay {
                        if markCell == i {
                            Rectangle().stroke(theme.palette.textPrimary, lineWidth: 2)
                        }
                    }
            }
        }
    }
}

/// Determinate progress: the system linear `ProgressView` for most themes, segmented cells for themes
/// with a `segmented` token (never a smooth bar there).
struct TProgress: View {
    @Environment(\.theme) private var theme
    var fraction: Double

    var body: some View {
        if theme.segmented != nil {
            TMeter(fraction: fraction, height: 12)
        } else {
            ProgressView(value: Swift.min(Swift.max(fraction, 0), 1)).tint(theme.palette.accent)
        }
    }
}
