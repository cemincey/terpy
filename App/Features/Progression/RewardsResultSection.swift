import SwiftUI
import TerpyKit

// Match-result Rewards section (§5.1). Everything shown here was already decided and written by
// `RewardsCoordinator` before the result screen appeared; this view only reports it. Nothing here asks
// for more play, and a finished daily limit is stated as a plain fact.

/// One XP line on the result screen.
struct XPRowItem: Identifiable, Equatable {
    var id: String
    var label: String
    var amount: Int
}

/// Splits a match's XP into its sources from the booked summary (§5.1 table). Technique XP is whatever
/// is left after the fixed-size sources, so the rows always add up to `xpGained`.
enum XPBreakdown {
    static func rows(summary: RewardsSummary, outcome: MatchOutcome, isGhost: Bool) -> [XPRowItem] {
        var rows: [XPRowItem] = []
        let resultXP: Int = summary.limitReached ? 0 : XPRules.resultXP(outcome, ghost: isGhost)
        let bestXP: Int = summary.personalBests * XPRules.personalBestXP
        let dailyXP: Int = summary.dailyCompleted ? XPRules.dailyChallengeXP : 0
        let questXP: Int = summary.completedQuests.count * XPRules.weeklyQuestXP
        let technique: Int = Swift.max(0, summary.xpGained - resultXP - bestXP - dailyXP - questXP)
        if technique > 0 { rows.append(XPRowItem(id: "technique", label: "Technique (average score)", amount: technique)) }
        if resultXP > 0 {
            let word: String = isGhost ? "\(ProgressionCopy.outcomeWord(outcome)), ghost race, half pay"
                                       : ProgressionCopy.outcomeWord(outcome)
            rows.append(XPRowItem(id: "result", label: "Match result: \(word)", amount: resultXP))
        }
        if bestXP > 0 { rows.append(XPRowItem(id: "best", label: "Personal best", amount: bestXP)) }
        if dailyXP > 0 { rows.append(XPRowItem(id: "daily", label: "Daily Challenge", amount: dailyXP)) }
        for id in summary.completedQuests {
            let title: String = WeeklyQuests.template(id)?.title ?? "Weekly quest"
            rows.append(XPRowItem(id: "quest.\(id)", label: "Quest: \(title)", amount: XPRules.weeklyQuestXP))
        }
        return rows
    }
}

/// Reads the coordinator's `lastRewards` for this match and shows it. Captures the summary on first sight,
/// so another screen clearing `lastRewards` can't make it vanish.
struct RewardsResultSection: View {
    @Environment(AppModel.self) private var model
    var matchID: String
    var outcome: MatchOutcome
    var isGhost: Bool
    @State private var captured: RewardsSummary?

    private var live: RewardsSummary? {
        guard let s = RewardsHub.coordinator(for: model).lastRewards, s.source == .match, s.matchID == matchID else { return nil }
        return s
    }

    var body: some View {
        let shown: RewardsSummary? = live ?? captured
        Group {
            if let shown {
                RewardsContent(summary: shown, outcome: outcome, isGhost: isGhost)
            }
        }
        .onAppear { if let live { captured = live } }
        .onChange(of: live) { _, new in if let new { captured = new } }
    }
}

struct RewardsContent: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var summary: RewardsSummary
    var outcome: MatchOutcome
    var isGhost: Bool

    private var rows: [XPRowItem] { XPBreakdown.rows(summary: summary, outcome: outcome, isGhost: isGhost) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            TSectionLabel(text: "Rewards")
            xpCard
            if summary.limitReached { limitCard }
            if !summary.levelUps.isEmpty { levelCard }
            if !summary.newStickers.isEmpty { stickerCard }
            if !summary.completedQuests.isEmpty || summary.boardCleared { questCard }
            if summary.dailyCompleted || summary.dailyReplay { dailyCard }
        }
        .accessibilityIdentifier("progression.rewards")
        .environment(\.screenMode, .ritual)
    }

    // MARK: XP

    private var xpCard: some View {
        let p = theme.palette
        return TCard {
            AdaptiveRow(spacing: Space.s, alignment: .firstTextBaseline) {
                Text("XP")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("+\(summary.xpGained)")
                    .font(theme.type.numerals)
                    .foregroundStyle(p.accentText)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("XP gained this match: \(summary.xpGained)")
            if rows.isEmpty {
                Text("No XP from this match.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
            }
            ForEach(rows) { row in
                AdaptiveRow(spacing: Space.s, alignment: .firstTextBaseline) {
                    Text(row.label)
                        .font(theme.type.callout)
                        .foregroundStyle(p.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("+\(row.amount)")
                        .font(theme.type.numeralsSmall)
                        .foregroundStyle(p.textPrimary)
                        .monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.label), \(row.amount) XP")
            }
        }
    }

    // MARK: Daily limit

    private var limitCard: some View {
        let p = theme.palette
        return TCard {
            Label(ProgressionCopy.limitLine, systemImage: "info.circle.fill")
                .font(theme.type.callout)
                .foregroundStyle(p.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("progression.limitNote")
    }

    // MARK: Level up

    private var levelCard: some View {
        let p = theme.palette
        let store = ProgressionHub.store(for: model)
        let cosmetics: [String] = summary.newCosmeticIDs.compactMap { store.catalog.item($0)?.name }
        return TCard(sticker: true, stickerShadow: p.accent2) {
            ForEach(summary.levelUps, id: \.self) { level in
                Label(levelText(level), systemImage: "arrow.up.circle.fill")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !cosmetics.isEmpty {
                Text("New in your collection: " + cosmetics.joined(separator: ", "))
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("progression.levelUp")
    }

    private func levelText(_ level: Int) -> String {
        let name: String? = LevelCurve.titles.first(where: { $0.level == level })?.name
        return name.map { "Level \(level) reached. New title: \($0)" } ?? "Level \(level) reached"
    }

    // MARK: Stickers

    private var stickerCard: some View {
        let p = theme.palette
        return TCard {
            Text(summary.newStickers.count == 1 ? "New sticker" : "New stickers")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach(summary.newStickers, id: \.self) { id in
                if let info = StickerBook.def(id)?.info {
                    StickerEarnedRow(info: info)
                }
            }
        }
        .accessibilityIdentifier("progression.newStickers")
    }

    // MARK: Quests

    private var questCard: some View {
        let p = theme.palette
        return TCard {
            ForEach(summary.completedQuests, id: \.self) { id in
                Label("Quest done: \(WeeklyQuests.template(id)?.title ?? "Weekly quest")",
                      systemImage: "checkmark.circle.fill")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if summary.boardCleared {
                Label("Quest board cleared for the week", systemImage: "checkmark.seal.fill")
                    .font(theme.type.callout.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("progression.questDone")
    }

    // MARK: Daily

    private var dailyCard: some View {
        let p = theme.palette
        let line: String = summary.dailyCompleted
            ? "Daily Challenge done. Your result is kept for today."
            : "Daily Challenge replay. " + ProgressionCopy.dailyReplayLine
        return TCard {
            Label(line, systemImage: "checkmark.seal.fill")
                .font(theme.type.callout)
                .foregroundStyle(p.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("progression.dailyDone")
    }
}

struct StickerEarnedRow: View {
    @Environment(\.theme) private var theme
    var info: StickerInfo

    var body: some View {
        let p = theme.palette
        HStack(spacing: Space.m) {
            StickerEmblem(id: info.id, group: info.group, state: .earned, size: 48)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(info.name)
                    .font(theme.type.body.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                Text(info.howTo)
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 48)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("New sticker: \(info.name). \(info.howTo)")
    }
}
