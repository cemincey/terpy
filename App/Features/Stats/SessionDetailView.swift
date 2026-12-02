import Charts
import SwiftUI
import TerpyKit

/// One session (§7.9): temperature curve with draws and boosts marked, profile, score breakdown,
/// battery used, why it did or didn't count.
struct SessionDetailView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var record: SessionHistoryRecord
    var cycle: RecordedCycle?
    @State private var analysis: CycleAnalysis?

    var body: some View {
        let unit = model.units
        TScreen(id: "stats.session", title: record.profileName, subtitle: M8Format.date(record.startedAt), showsNavBar: true, mode: .laboratory) {
            TCard {
                SessionCurveChart(points: record.telemetry, targetF: record.targetTempF,
                                  boostOffsets: cycle?.boostOffsetsS.filter { $0 > 0 } ?? [], unit: unit)
                SettingsNote("Shaded marks are draws; dashed line is the target; orange rules are boosts.")
            }

            TSectionLabel(text: "Session")
            TCard {
                SettingsValueRow("Length", M8Format.duration(record.durationS))
                SettingsValueRow("Target", M8Format.temp(record.targetTempF, unit))
                SettingsValueRow("Peak", M8Format.temp(record.peakTempF, unit))
                if let avg = record.averageTempF { SettingsValueRow("Average from Ready", M8Format.temp(avg, unit)) }
                SettingsValueRow("Boosts", "\(record.boostCount)")
                SettingsValueRow("Draws", "\(record.drawCount)")
                if let used = record.batteryUsedPercent { SettingsValueRow("Battery used", "\(Int(used.rounded())) %") }
                SettingsValueRow("Started from", sourceText)
                if let c = cycle { SettingsValueRow("Ended", CycleHistoryMapping.endText(c.endReason)) }
            }

            if let a = analysis {
                TSectionLabel(text: "Heat analysis")
                TCard {
                    SettingsValueRow("Heat-up to Ready", a.heatUpS.map { CycleRecap.clock($0) } ?? "Never reached")
                    SettingsValueRow("Time at temperature", CycleRecap.clock(a.timeAtTempS))
                    SettingsValueRow("Pulls from temperature dips", "\(a.pullCount)")
                    SettingsNote("Counted from dips in chamber temperature, so it can differ from the draw sensor's \(record.drawCount).")
                    SettingsValueRow("Chamber health (estimate)", a.health.shortText)
                    SettingsNote(a.health.reason + " " + ChamberHealth.estimateNote)
                }
                .accessibilityIdentifier("session.analysis")
            }

            TSectionLabel(text: "Share")
            TCard {
                SessionShareButton(content: SessionShareContent.make(record: record, analysis: analysis,
                                                                    steadinessPct: cycle.flatMap { CycleRecap.make(from: $0).steadinessPct },
                                                                    unit: unit),
                                   curve: record.telemetry)
                SettingsNote("Shares temperature, time at temperature, steadiness and the date as a picture. Nothing else.")
            }

            TSectionLabel(text: "Score")
            TCard {
                SettingsValueRow("Counted", record.isCare ? "No (care cycle)" : record.counted ? "Yes" : "No")
                if let text = cycle?.notCountedText, !record.counted { SettingsNote(text) }
                SettingsValueRow("Rip Score", record.ripScore.map { "\(Int($0.rounded()))" } ?? "—")
                SettingsNote("Rip Scores are recorded for 1v1 rounds; the per-component breakdown shows on the 1v1 results screen.")
                SettingsValueRow("Quality gate", "≥ 20 s and ≥ \(M8Format.temp(450, unit))")
            }
        }
        .task {
            if let cycle {
                analysis = CycleAnalysisLookup.analysis(for: cycle, model: model)
            } else {
                let pts = record.telemetry.map { CyclePoint(t: $0.t, tempC: Temperature.fToC($0.tempF), draw: $0.draw) }
                analysis = CycleAnalyzer.analyze(points: pts, targetF: record.targetTempF, durationS: record.durationS)
            }
        }
    }

    private var sourceText: String {
        switch record.source {
        case .terpy: "Terpy"
        case .deviceButton: "Device button"
        case .faceoff: "1v1"
        case .unknown: "Already running"
        }
    }
}

struct SessionCurveChart: View {
    @Environment(\.theme) private var theme
    var points: [SessionHistoryRecord.TelemetryPoint]
    var targetF: Double
    var boostOffsets: [Double]
    var unit: TempUnit

    private struct Pt: Identifiable {
        var id: Int
        var t: Double
        var v: Double
        var draw: Bool
    }

    private var series: [Pt] {
        points.enumerated().map { i, p in
            Pt(id: i, t: p.t, v: conv(p.tempF), draw: (p.draw ?? 0) >= PullThresholds.markLevel)
        }
    }

    private func conv(_ f: Double) -> Double { unit == .celsius ? Temperature.fToC(f) : f }

    var body: some View {
        let p = theme.palette
        let s = series
        if s.isEmpty {
            SettingsNote("No temperature samples were saved for this session.").environment(\.screenMode, .ritual)
        } else {
            Chart {
                ForEach(s) { pt in
                    LineMark(x: .value("Seconds", pt.t), y: .value("Temp", pt.v))
                        .foregroundStyle(p.accent)
                }
                ForEach(s.filter(\.draw)) { pt in
                    PointMark(x: .value("Seconds", pt.t), y: .value("Temp", pt.v))
                        .foregroundStyle(p.accent2.opacity(0.8))
                        .symbolSize(30)
                }
                RuleMark(y: .value("Target", conv(targetF)))
                    .foregroundStyle(p.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                ForEach(Array(boostOffsets.enumerated()), id: \.offset) { _, t in
                    RuleMark(x: .value("Boost", t))
                        .foregroundStyle(p.warning)
                }
            }
            .chartXAxisLabel("seconds")
            .chartYAxisLabel(unit == .celsius ? "°C" : "°F")
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 220)
            .accessibilityLabel("Temperature curve")
        }
    }
}
