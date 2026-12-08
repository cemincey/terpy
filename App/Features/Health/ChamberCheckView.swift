import SwiftUI
import TerpyKit

/// R15 M2 "Chamber check": grade a cycle that already happened, keep the result, show drift.
/// It never starts, changes or writes heat — it reads the recording and nothing else.
struct ChamberCheckView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var note: String?

    var body: some View {
        let store = ChamberHub.shared()
        let stats = M8Hub.stats(model)
        let p = theme.palette
        TScreen(id: "chamberCheck", title: "Chamber check",
                subtitle: "Grade the cycle you just ran", showsNavBar: true, mode: .laboratory) {
            TCard {
                Text("Terpy can't start a cycle for you, and never will. Run one as usual, then grade it here — the check reads the recording only.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                TButton("Grade my last cycle", systemImage: "checklist", kind: .primary, fullWidth: true) {
                    grade(stats)
                }
                .accessibilityIdentifier("chamber.grade")
                if let note {
                    TNote(note, tone: .info) { self.note = nil }
                }
            }
            if let latest = store.latest {
                latestCard(latest, drift: store.drift)
            } else {
                TCard {
                    Text("No check yet. A check is one cycle: how fast it reached temperature, how hot it peaked, and how far the draw reading moved.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if store.records.count > 1 {
                earlier(store.records)
            }
        }
        .onAppear { stats.reloadIfStale() }
    }

    private func grade(_ stats: StatsStore) {
        stats.reload()
        guard let record = stats.newestFirst.first(where: { $0.counted && !$0.isCare }) else {
            note = "No counted cycle yet. Run one, then grade it."
            return
        }
        let check = ChamberHub.shared().grade(record)
        note = check.hasData
            ? "Graded \(record.profileName)."
            : "Graded \(record.profileName), but it has too few samples to read."
        FeedbackCenter.send(.confirmed, theme: theme)
    }

    private func latestCard(_ c: ChamberCheckRecord, drift: ChamberCheckRecord.Drift?) -> some View {
        let unit = model.units
        let p = theme.palette
        return TCard {
            HStack {
                Text("Latest check")
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(p.textSecondary)
                Spacer(minLength: Space.s)
                Text(M8Format.date(c.at))
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            HStack(alignment: .center, spacing: Space.m) {
                Text(c.grade?.rawValue ?? "–")
                    .font(theme.type.display)
                    .foregroundStyle(p.accentText)
                    .accessibilityLabel(c.grade.map { "Grade \($0.rawValue)" } ?? "No grade")
                VStack(alignment: .leading, spacing: Space.xs) {
                    SettingsValueRow("Heat-up", c.heatUpS.map { M8Format.duration($0) } ?? "not reached")
                    SettingsValueRow("Peak", "\(M8Format.temp(c.peakF, unit)) · target \(M8Format.temp(c.targetF, unit))")
                    SettingsValueRow("Pulls", "\(c.pullCount)")
                }
            }
            if let span = c.drawSpan {
                SettingsValueRow("Pull span", String(format: "%.0f %%", span * 100))
            }
            if let drift, drift.hasAnythingToSay {
                ForEach(drift.notes, id: \.self) { line in
                    Label(line, systemImage: drift.isWorse ? "arrow.down.right" : "arrow.up.right")
                        .font(theme.type.caption)
                        .foregroundStyle(drift.isWorse ? p.warning : p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            SettingsNote("An estimate from one cycle, not a diagnosis. Grade a few and the drift line tells you what moved.")
        }
    }

    private func earlier(_ records: [ChamberCheckRecord]) -> some View {
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            TSectionLabel(text: "Earlier checks")
            TCard {
                ForEach(records.prefix(6)) { c in
                    HStack(spacing: Space.s) {
                        Text(c.grade?.rawValue ?? "–")
                            .font(theme.type.body.weight(.semibold))
                            .foregroundStyle(theme.palette.textPrimary)
                            .frame(minWidth: 18, alignment: .leading)
                        Text(M8Format.date(c.at))
                            .font(theme.type.caption)
                            .foregroundStyle(theme.palette.textSecondary)
                        Spacer(minLength: 0)
                        Text(c.heatUpS.map { M8Format.duration($0) } ?? "—")
                            .font(theme.type.caption)
                            .foregroundStyle(theme.palette.textSecondary)
                    }
                }
            }
        }
    }
}
