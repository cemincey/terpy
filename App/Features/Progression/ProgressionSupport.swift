import SwiftUI
import TerpyKit

// Shared helpers for the N4 Progression screens (§5.1 to §5.3). Read-only: nothing here pays XP,
// starts heat or touches the device. Copy is playful, never urges more use, and never lectures (§7).

extension ProgressionStore {
    /// The streak as the screens show it: freezes that a missed day would spend are applied to a copy, and a
    /// running tolerance break reads as paused.
    var streakStatus: StreakStatus {
        let ctx = context
        return DailyStreak.status(archive.streak, today: dayKey, breaks: ctx.breaks, calendar: ctx.calendar)
    }

    /// Today's finished Daily (the kept result), nil while it is still open.
    var dailyCompletionToday: DailyCompletion? { archive.daily.completions[dayKey] }

    /// The first weekly quest still open, for the Home "Next up" line.
    var nextQuestTitle: String? { archive.quests.quests.first(where: { !$0.completed })?.title }

    /// The local day a sticker was earned on (`yyyy-MM-dd`), nil if it isn't earned.
    func stickerEarnedDay(_ id: String) -> String? {
        archive.stickers.first(where: { $0.id == id })?.earnedOn
    }

    var questsDone: Int { archive.quests.quests.filter(\.completed).count }
}

enum ProgressionCopy {
    static func outcomeWord(_ outcome: MatchOutcome) -> String {
        switch outcome {
        case .win: return "Win"
        case .draw: return "Draw"
        case .loss: return "Loss"
        }
    }

    static func groupTitle(_ group: StickerGroup) -> String {
        switch group {
        case .technique: return "Technique"
        case .faceoff: return "Faceoff"
        case .care: return "Care"
        case .cadence: return "Cadence"
        case .collection: return "Collection"
        }
    }

    static func groupBlurb(_ group: StickerGroup) -> String {
        switch group {
        case .technique: return "Clean, steady pulls."
        case .faceoff: return "Bots met and beaten."
        case .care: return "Looking after your device."
        case .cadence: return "Dailies, quests and levels."
        case .collection: return "Cosmetics and themes."
        }
    }

    /// "2026-W47" becomes "Week 47 of 2026" (ISO week, weeks start Monday).
    static func weekLabel(_ weekKey: String) -> String {
        let parts = weekKey.components(separatedBy: "-W")
        guard parts.count == 2, let week = Int(parts[1]) else { return "This week" }
        return "Week \(week) of \(parts[0])"
    }

    /// `yyyy-MM-dd` to a short readable date; the raw key if it can't be read.
    static func dayLabel(_ dayKey: String) -> String {
        guard let date = DayKey.date(dayKey, calendar: CareCalendar.gregorian(timeZone: .current)) else { return dayKey }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    /// The plain daily-limit line for the result screen: no urging, just the fact.
    static let limitLine = "Today's three paid matches are done, so matches from here pay nothing until tomorrow."

    static let dailyReplayLine = "Replays are just for fun and pay nothing more."
}

/// Horizontal progress bar. Decorative: the surrounding view carries the numbers and the spoken value.
struct ProgressionBar: View {
    @Environment(\.theme) private var theme
    var progress: Double

    var body: some View {
        let p = theme.palette
        let clamped: Double = Swift.min(Swift.max(progress, 0), 1)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(p.track)
                Capsule()
                    .fill(p.accent)
                    .frame(width: clamped > 0 ? Swift.max(geo.size.width * CGFloat(clamped), 12) : 0)
            }
        }
        .frame(height: 12)
        .overlay(Capsule().stroke(p.stroke, lineWidth: 1))
        .accessibilityHidden(true)
    }
}
