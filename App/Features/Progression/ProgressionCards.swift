import SwiftUI
import TerpyKit

// MARK: - Level card (1v1 lobby)

/// Level, title and XP bar, plus how many matches still pay XP today, stated plainly (§5.1). Reads
/// `ProgressionStore`; the content view below takes plain values so it stays small.
struct ProgressionLevelCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = ProgressionHub.store(for: model)
        LevelCardContent(level: store.level, title: store.title, xp: store.xp, progress: store.levelProgress,
                         xpToNext: store.xpToNextLevel, paidLeft: store.paidMatchesLeftToday)
    }
}

struct LevelCardContent: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    var level: Int
    var title: String?
    var xp: Int
    var progress: Double
    var xpToNext: Int?
    var paidLeft: Int

    private var nextLine: String {
        if let xpToNext { return "\(xpToNext) XP to level \(level + 1)" }
        return "Level cap reached"
    }

    private var paidLine: String {
        "Matches that still pay XP today: \(paidLeft) of \(XPRules.paidMatchesPerDay)"
    }

    private var spoken: String {
        let titlePart: String = title.map { ", \($0)" } ?? ""
        return "Level \(level)\(titlePart). \(xp) XP total. \(nextLine). \(paidLine)."
    }

    var body: some View {
        let p = theme.palette
        TCard {
            header
            ProgressionBar(progress: progress)
            Text(nextLine)
                .font(theme.type.callout)
                .foregroundStyle(p.textPrimary)
            Text(paidLine)
                .font(theme.type.callout)
                .foregroundStyle(p.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("progression.levelCard")
    }

    private var header: some View {
        let p = theme.palette
        let layout = dynamicType.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                                                     : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
        return layout {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Level \(level)")
                    .font(theme.type.numerals)
                    .foregroundStyle(p.textPrimary)
                    .monospacedDigit()
                if let title {
                    // The titles line under the owner's name: the equipped title, else the level's own.
                    Text(title)
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(p.accentText)
                }
            }
            if !dynamicType.isAccessibilitySize { Spacer(minLength: Space.s) }
            Text("\(xp) XP")
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textSecondary)
                .monospacedDigit()
        }
    }
}

// MARK: - Streak and freezes

/// The Daily streak, its freezes and the paused-during-a-break note (§5.2). The app never warns about
/// losing a streak; this card only reports where things stand.
struct ProgressionStreakCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = ProgressionHub.store(for: model)
        StreakCardContent(status: store.streakStatus, best: store.streak.best,
                          dailyDone: store.isDailyCompletedToday)
    }
}

struct StreakCardContent: View {
    @Environment(\.theme) private var theme
    var status: StreakStatus
    var best: Int
    var dailyDone: Bool

    private var streakText: String {
        status.current == 1 ? "1 day" : "\(status.current) days"
    }

    private var freezeText: String {
        "\(status.freezes) of \(DailyStreak.freezesPerWeek) freezes ready"
    }

    private var spoken: String {
        var parts: [String] = ["Daily streak, \(streakText)", freezeText]
        if status.isPaused { parts.append("Paused during your break, not lost") }
        parts.append(dailyDone ? "Today's Daily is done" : "Today's Daily is open")
        return parts.joined(separator: ". ")
    }

    var body: some View {
        let p = theme.palette
        TCard {
            AdaptiveRow(spacing: Space.s, alignment: .firstTextBaseline) {
                Label("Daily streak", systemImage: "calendar.badge.checkmark")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(streakText)
                    .font(theme.type.numeralsSmall)
                    .foregroundStyle(p.textPrimary)
                    .monospacedDigit()
            }
            freezeRow
            if status.isPaused {
                Label("Paused during your break. Your streak is safe.", systemImage: "pause.circle.fill")
                    .font(theme.type.callout.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Label(dailyDone ? "Today's Daily is done" : "Today's Daily is open",
                  systemImage: dailyDone ? "checkmark.seal.fill" : "calendar")
                .font(theme.type.callout)
                .foregroundStyle(p.textPrimary)
            Text("A freeze covers a missed day by itself. Two refill every Monday." + (best > 0 ? " Best streak: \(best)." : ""))
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("progression.streakCard")
    }

    private var freezeRow: some View {
        let p = theme.palette
        return HStack(spacing: Space.s) {
            ForEach(0..<DailyStreak.freezesPerWeek, id: \.self) { i in
                Image(systemName: i < status.freezes ? "snowflake" : "circle.dashed")
                    .foregroundStyle(i < status.freezes ? p.accentText : p.textSecondary)
                    .accessibilityHidden(true)
            }
            Text(freezeText)
                .font(theme.type.callout)
                .foregroundStyle(p.textPrimary)
        }
    }
}

// MARK: - Daily done state

/// Plain-text pieces for the finished Daily, used by the lobby row, the pre-round note and the result.
enum DailyDoneText {
    /// "Done today · Win, average 82 · replay pays nothing".
    static func subtitle(_ done: DailyCompletion) -> String {
        let score = Int(done.score.rounded())
        return "Done today · \(ProgressionCopy.outcomeWord(done.result)), average \(score) · replay pays nothing"
    }
}

/// Shown on the pre-round screen when today's Daily is already done: a replay is allowed and pays nothing.
struct DailyReplayNote: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = ProgressionHub.store(for: model)
        if let done = store.dailyCompletionToday {
            Label("Today's Daily is done (\(ProgressionCopy.outcomeWord(done.result))). \(ProgressionCopy.dailyReplayLine)",
                  systemImage: "checkmark.seal.fill")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("progression.dailyReplayNote")
        }
    }
}

// MARK: - Lobby entries

/// The 1v1 lobby's way into the Sticker book and the weekly quests.
struct ProgressionLobbyEntries: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = ProgressionHub.store(for: model)
        let earned: Int = store.earnedStickerIDs.count
        let total: Int = StickerBook.all.count
        Group {
            NavigationLink { StickerBookView() } label: {
                FaceoffRow(title: "Sticker book", subtitle: "\(earned) of \(total) earned", systemImage: "rosette") { chevron }
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("progression.stickersEntry")
            NavigationLink { QuestsView() } label: {
                FaceoffRow(title: "Weekly quests",
                           subtitle: "\(store.questsDone) of \(WeeklyQuests.perWeek) done this week",
                           systemImage: "checklist") { chevron }
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("progression.questsEntry")
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(theme.type.caption.weight(.bold))
            .foregroundStyle(theme.palette.textSecondary)
            .accessibilityHidden(true)
    }
}
