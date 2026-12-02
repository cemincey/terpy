import Foundation
import TerpyKit

/// Reads the saved cycles (no device traffic) and analyses them against the owner's earlier ones.
@MainActor
enum CycleAnalysisLookup {
    static func analysis(for cycle: RecordedCycle, model: AppModel) -> CycleAnalysis {
        let all = Array(M8Hub.stats(model).cyclesByID.values)
        return CycleAnalyzer.analyze(cycle: cycle, prior: all)
    }

    /// Summary lines of the newest saved cycle for the exported log.
    static func latestSummary(_ model: AppModel) -> [String] {
        let stats = M8Hub.stats(model)
        stats.reloadIfStale()
        guard let latest = stats.cyclesByID.values.max(by: { $0.startedAt < $1.startedAt }) else {
            return ["No recorded cycles yet."]
        }
        let a = analysis(for: latest, model: model)
        return ["Cycle started \(latest.startedAt.formatted(.iso8601)) (\(latest.isDemo ? "Demo" : "device"))"] + a.summaryLines
    }
}
