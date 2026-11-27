import Charts
import SwiftUI
import TerpyKit

// Swift Charts pieces for Stats (§7.9). Each chart is its own small view with explicit types,
// which keeps the Swift 6.0 type-checker fast.

struct DabsChart: View {
    @Environment(\.theme) private var theme
    var buckets: [StatsBucket]
    var granularity: StatsGranularity

    private var unit: Calendar.Component {
        switch granularity {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
    }

    var body: some View {
        let accent = theme.palette.accent
        Chart(buckets, id: \.key) { b in
            BarMark(x: .value("Date", b.start, unit: unit), y: .value("Dabs", b.dabs))
                .foregroundStyle(accent)
        }
        .chartYAxisLabel("dabs per \(granularity.rawValue)")
        .frame(height: 160)
        .accessibilityLabel("Dabs per \(granularity.rawValue)")
    }
}

struct AvgTempChart: View {
    @Environment(\.theme) private var theme
    var buckets: [StatsBucket]
    var unit: TempUnit

    private struct Point: Identifiable {
        var id: String
        var date: Date
        var value: Double
    }

    private var points: [Point] {
        buckets.compactMap { b in
            guard let f = b.averagePeakTempF else { return nil }
            return Point(id: b.key, date: b.start, value: unit == .celsius ? Temperature.fToC(f) : f)
        }
    }

    var body: some View {
        let color = theme.palette.accent2
        if points.isEmpty {
            SettingsNote("No counted dabs in this range.")
                    .environment(\.screenMode, .ritual)
        } else {
            Chart(points) { pt in
                LineMark(x: .value("Date", pt.date), y: .value("Temp", pt.value))
                    .foregroundStyle(color)
                PointMark(x: .value("Date", pt.date), y: .value("Temp", pt.value))
                    .foregroundStyle(color)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel(unit == .celsius ? "°C" : "°F")
            .frame(height: 150)
            .accessibilityLabel("Average peak temperature")
        }
    }
}

struct HeatTimeChart: View {
    @Environment(\.theme) private var theme
    var buckets: [StatsBucket]

    var body: some View {
        let color = theme.palette.warning
        Chart(buckets, id: \.key) { b in
            BarMark(x: .value("Date", b.start), y: .value("Minutes", b.heatSeconds / 60))
                .foregroundStyle(color)
        }
        .chartYAxisLabel("minutes")
        .frame(height: 140)
        .accessibilityLabel("Heat time in minutes")
    }
}

struct ProfileUsageChart: View {
    @Environment(\.theme) private var theme
    var usage: [ProfileUsage]

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: Space.s) {
            if theme.surface != .plate {
                Chart(usage, id: \.key) { u in
                    SectorMark(angle: .value("Dabs", u.dabs), innerRadius: .ratio(0.55), angularInset: 1.5)
                        .foregroundStyle(by: .value("Profile", u.name))
                }
                .frame(height: 170)
                .accessibilityLabel("Profile usage")
            }
            ForEach(usage, id: \.key) { u in
                SettingsValueRow(u.name, "\(u.dabs) · \(Int((u.share * 100).rounded())) %")
                if theme.surface == .plate {
                    TMeter(fraction: u.share, height: 8, emptyShowsMin: false)
                        .accessibilityHidden(true)
                }
            }
        }
        .foregroundStyle(p.textPrimary)
    }
}

/// GitHub-style calendar heat map: one column per week (Monday first), five intensity levels.
struct HeatMapGrid: View {
    @Environment(\.theme) private var theme
    var cells: [HeatMapCell]
    var calendar: Calendar

    private var weeks: [[HeatMapCell?]] {
        guard let first = cells.first else { return [] }
        // Pad the first week so rows line up with weekdays (Monday = row 0).
        let weekday = (calendar.component(.weekday, from: first.date) + 5) % 7
        var padded: [HeatMapCell?] = Array(repeating: nil, count: weekday)
        padded += cells.map { Optional($0) }
        var out: [[HeatMapCell?]] = []
        var i = 0
        while i < padded.count {
            var col = Array(padded[i..<min(i + 7, padded.count)])
            while col.count < 7 { col.append(nil) }
            out.append(col)
            i += 7
        }
        return out
    }

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: Space.s) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: Space.xs) {
                    ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                        VStack(spacing: Space.xs) {
                            ForEach(0..<7, id: \.self) { d in
                                cell(week[d])
                            }
                        }
                    }
                }
            }
            HStack(spacing: Space.xs) {
                Text("Less").font(theme.type.caption).foregroundStyle(p.textSecondary)
                ForEach(0..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: theme.featureRadius(2)).fill(color(level)).frame(width: 12, height: 12)
                }
                Text("More").font(theme.type.caption).foregroundStyle(p.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Calendar heat map, \(cells.filter { $0.dabs > 0 }.count) active days of \(cells.count)")
    }

    @ViewBuilder
    private func cell(_ c: HeatMapCell?) -> some View {
        if let c {
            RoundedRectangle(cornerRadius: theme.featureRadius(2))
                .fill(color(c.level))
                .frame(width: 13, height: 13)
        } else {
            Color.clear.frame(width: 13, height: 13)
        }
    }

    private func color(_ level: Int) -> Color {
        let p = theme.palette
        return level <= 0 ? p.track : p.accent.opacity(0.25 + 0.1875 * Double(min(level, 4)))
    }
}
