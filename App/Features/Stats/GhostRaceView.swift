import Charts
import SwiftUI
import TerpyKit

/// R15 M5 "Race the ghost": the owner's best recorded cycle replays as the opponent. It reads the
/// live cycle and a stored recording; it never starts heat and never writes to the device.
struct GhostRaceView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var ghost: GhostRace?

    var body: some View {
        let heat = model.device.heat
        let elapsed = heat.cycle?.elapsedS ?? 0
        let running = heat.cycle != nil
        let standing = ghost?.standing(liveTempF: heat.cycle?.tempF, elapsedS: elapsed) ?? .level
        let p = theme.palette
        TScreen(id: "ghostRace", title: "Race the ghost",
                subtitle: ghost.map { "Against \($0.profileName)" } ?? "Your best cycle, replayed",
                showsNavBar: true, mode: .laboratory) {
            if let ghost {
                TCard {
                    Text("The ghost is your own best counted cycle: its real temperature, second by second.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Text(CycleRecap.clock(ghost.timeAtTempS))
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textPrimary)
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("at temperature")
                                .font(theme.type.caption)
                                .foregroundStyle(p.textSecondary)
                            Text("Target \(M8Format.temp(ghost.targetF, model.units)) · \(CycleRecap.clock(ghost.durationS)) cycle")
                                .font(theme.type.caption)
                                .foregroundStyle(p.textSecondary)
                        }
                    }
                }

                TCard {
                    chart(ghost, elapsedS: running ? elapsed : nil)
                }

                TCard {
                    if running {
                        Label(standingLine(standing), systemImage: symbol(standing))
                            .font(theme.type.callout.weight(.semibold))
                            .foregroundStyle(standingTint(standing))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("At \(CycleRecap.clock(elapsed)) into the cycle. The ghost is shown at the same second.")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("No cycle running. Start one as usual and this screen races alongside it.")
                            .font(theme.type.callout)
                            .foregroundStyle(p.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    SettingsNote("Read-only: the ghost is a recording. Nothing here starts, changes or writes heat.")
                }
            } else {
                TCard {
                    Text("No counted cycle to replay yet. Run one, let it reach temperature, then come back.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear { load() }
        .onChange(of: model.device.sessions.lastCycle?.id) { _, _ in load() }
    }

    private func load() {
        let stats = M8Hub.stats(model)
        stats.reloadIfStale()
        ghost = GhostRace.best(in: stats.records)
    }

    @ViewBuilder
    private func chart(_ ghost: GhostRace, elapsedS: Double?) -> some View {
        let p = theme.palette
        let you = liveSeries()
        Chart {
            ForEach(ghost.sampled(every: 6)) { point in
                LineMark(x: .value("Seconds", point.t), y: .value("°F", point.tempF))
                    .foregroundStyle(p.textSecondary)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
            }
            ForEach(Array(you.enumerated()), id: \.offset) { _, point in
                LineMark(x: .value("Seconds", point.t), y: .value("°F", point.tempF))
                    .foregroundStyle(p.accent)
                    .lineStyle(StrokeStyle(lineWidth: 3))
            }
            if let elapsedS, elapsedS > 0 {
                RuleMark(x: .value("Now", elapsedS))
                    .foregroundStyle(p.textSecondary.opacity(0.35))
            }
        }
        .chartXAxisLabel("seconds")
        .frame(height: 200)
        .accessibilityLabel("Ghost temperature against your cycle, by second")
    }

    /// The live cycle's own points, converted to °F. Empty when nothing is running.
    private func liveSeries() -> [(t: Double, tempF: Double)] {
        model.device.heat.livePoints.compactMap { point in
            guard let c = point.tempC, c.isFinite else { return nil }
            return (point.t, Temperature.cToF(c))
        }
    }

    private func standingLine(_ standing: GhostRace.Standing) -> String {
        switch standing {
        case .ahead(let d): "You're \(Int(d.rounded())) °F ahead of the ghost."
        case .behind(let d): "You're \(Int(d.rounded())) °F behind the ghost."
        case .level: "Level with the ghost."
        }
    }

    private func symbol(_ standing: GhostRace.Standing) -> String {
        switch standing {
        case .ahead: "arrow.up.right.circle.fill"
        case .behind: "arrow.down.right.circle"
        case .level: "equal.circle"
        }
    }

    private func standingTint(_ standing: GhostRace.Standing) -> Color {
        switch standing {
        case .ahead: theme.palette.success
        case .behind: theme.palette.textSecondary
        case .level: theme.palette.textPrimary
        }
    }
}
