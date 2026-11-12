import Foundation
import TerpyKit

/// M10 wiring for faceoffs: the Faceoff Live Activity (M9's `LiveActivityController`) and the
/// round's Rip Score on the heat cycle it scored (M4's `SessionStore` → Stats, widgets).
/// Nothing here touches the device.
extension FaceoffStore {

    /// Live Activity content for the current match (round wins as the scores).
    func activityState(status: String) -> FaceoffActivityAttributes.ContentState? {
        guard let match else { return nil }
        let round = match.isFinished ? match.rounds.count : min(match.currentRound, match.maxRounds)
        let lastRip = lastRecord.map { Int($0.playerScore.rounded()) }
        return FaceoffActivityAttributes.ContentState(
            round: max(1, round), bestOf: match.maxRounds,
            playerScore: match.playerWins, botScore: match.opponentWins,
            status: status, botLine: lastBanter ?? introLine ?? "", lastRipScore: lastRip)
    }

    /// Match created (foreground, from the lobby): start the activity.
    func activityMatchStarted() {
        guard !isScreenshotMode, let match, let state = activityState(status: "Round 1 · get ready") else { return }
        let hex = match.persona?.palette.first ?? "#FF8A3D"
        let color = UInt32(hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0xFF8A3D
        BackgroundServices.shared?.activities.startFaceoff(
            botName: opponentName, mode: match.config.mode.rawValue, botColorHex: color, state: state)
    }

    func activityUpdate(_ status: String) {
        guard !isScreenshotMode, let state = activityState(status: status) else { return }
        BackgroundServices.shared?.activities.updateFaceoff(state)
    }

    func activityMatchEnded(_ outcome: MatchOutcome?) {
        guard !isScreenshotMode else { return }
        let status: String
        switch outcome {
        case .some(.win): status = "You win the match"
        case .some(.loss): status = "\(opponentName) wins the match"
        case .some(.draw): status = "Match drawn"
        case .none: status = "Match left"
        }
        BackgroundServices.shared?.activities.endFaceoff(final: activityState(status: status))
    }

    /// A round resolved: put its Rip Score on the cycle (if heat actually ran) and update the activity.
    func roundScored(_ record: FaceoffRoundRecord, roundStartedAt: Date, heatRan: Bool) {
        if heatRan, !isScreenshotMode {
            deviceStore.sessions.attachRipScore(record.playerScore, roundStartedAt: roundStartedAt)
        }
        let status: String
        switch record.winner {
        case .player: status = "You take round \(record.round)"
        case .opponent: status = "\(opponentName) takes round \(record.round)"
        case .draw: status = "Round \(record.round) tied"
        }
        activityUpdate(status)
    }
}
