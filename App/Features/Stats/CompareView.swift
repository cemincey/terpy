import SwiftUI
import TerpyKit

/// R15 M4 "Compare": two profiles scored from the owner's own counted sessions. No new reads, no
/// ranking against anyone else — just your data, side by side.
struct CompareView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var left: String?
    @State private var right: String?

    var body: some View {
        let stats = M8Hub.stats(model)
        let names = SessionCompare.names(in: stats.records)
        let p = theme.palette
        TScreen(id: "compare", title: "Compare",
                subtitle: "Two profiles, your own sessions", showsNavBar: true, mode: .laboratory) {
            if names.count < 2 {
                TCard {
                    Text("Compare needs two profiles with counted sessions. Run a cycle on each, then come back.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                TCard {
                    picker("First", selection: $left, names: names)
                    picker("Second", selection: $right, names: names)
                }
                if let a = left.flatMap({ SessionCompare.stats(name: $0, records: stats.records) }),
                   let b = right.flatMap({ SessionCompare.stats(name: $0, records: stats.records) }) {
                    table(a, b)
                }
            }
        }
        .onAppear {
            let shared = M8Hub.stats(model)
            shared.reloadIfStale()
            let fresh = SessionCompare.names(in: shared.records)
            if left == nil { left = fresh.first }
            if right == nil { right = fresh.dropFirst().first }
        }
    }

    private func picker(_ title: String, selection: Binding<String?>, names: [String]) -> some View {
        Menu {
            ForEach(names, id: \.self) { name in
                Button { selection.wrappedValue = name } label: { Text(name) }
            }
        } label: {
            HStack(spacing: Space.s) {
                Text(title)
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(theme.palette.textSecondary)
                Spacer(minLength: Space.s)
                Text(selection.wrappedValue ?? "Pick")
                    .font(theme.type.body.weight(.semibold))
                    .foregroundStyle(theme.palette.accentText)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(title) profile")
        .accessibilityValue(selection.wrappedValue ?? "none")
        .accessibilityIdentifier("compare.pick")
    }

    private func table(_ a: ProfileStats, _ b: ProfileStats) -> some View {
        let unit = model.units
        return TCard {
            HStack(spacing: Space.s) {
                Text("")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(a.name).font(theme.type.caption.weight(.bold)).foregroundStyle(theme.palette.accentText)
                    .frame(width: 74, alignment: .trailing).lineLimit(1)
                Text(b.name).font(theme.type.caption.weight(.bold)).foregroundStyle(theme.palette.accentText)
                    .frame(width: 74, alignment: .trailing).lineLimit(1)
            }
            row("Sessions", "\(a.sessions)", "\(b.sessions)",
                better: a.sessions == b.sessions ? nil : a.sessions > b.sessions)
            row("Peak", M8Format.temp(a.avgPeakF, unit), M8Format.temp(b.avgPeakF, unit), better: nil)
            row("Overshoot", String(format: "%.0f °F", a.avgOvershootF), String(format: "%.0f °F", b.avgOvershootF),
                better: a.avgOvershootF == b.avgOvershootF ? nil : a.avgOvershootF < b.avgOvershootF)
            row("Pulls / cycle", String(format: "%.1f", a.avgDraws), String(format: "%.1f", b.avgDraws),
                better: a.avgDraws == b.avgDraws ? nil : a.avgDraws > b.avgDraws)
            row("Length", M8Format.duration(a.avgDurationS), M8Format.duration(b.avgDurationS), better: nil)
            if a.bestRipScore != nil || b.bestRipScore != nil {
                row("Best rip",
                    a.bestRipScore.map { String(format: "%.0f", $0) } ?? "—",
                    b.bestRipScore.map { String(format: "%.0f", $0) } ?? "—",
                    better: nil)
            }
            SettingsNote("Counted sessions only. Less overshoot and more pulls per cycle are usually better.")
        }
    }

    private func row(_ label: String, _ leftValue: String, _ rightValue: String, better: Bool?) -> some View {
        let p = theme.palette
        return HStack(spacing: Space.s) {
            Text(label)
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(leftValue)
                .font(theme.type.caption.weight(better == true ? .bold : .regular))
                .foregroundStyle(better == true ? p.accentText : p.textPrimary)
                .frame(width: 74, alignment: .trailing)
                .lineLimit(1)
            Text(rightValue)
                .font(theme.type.caption.weight(better == false ? .bold : .regular))
                .foregroundStyle(better == false ? p.accentText : p.textPrimary)
                .frame(width: 74, alignment: .trailing)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label): \(leftValue) versus \(rightValue)")
    }
}
