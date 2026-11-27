import SwiftUI
import TerpyKit

/// Weekly quests (§5.2): three per ISO week, technique and care only, each doable in one or two matches.
/// No countdown and no "hurry" wording; the board simply turns over on Monday.
struct QuestsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = ProgressionHub.store(for: model)
        let board: QuestBoard = store.quests
        TScreen(id: "progression.quests", title: "Quests",
                subtitle: (board.weekKey.isEmpty ? "This week" : ProgressionCopy.weekLabel(board.weekKey)) + (store.isDemo ? " · Demo" : ""),
                showsNavBar: true, mode: .laboratory) {
            if store.isDemo {
                TBadge("Demo quests: separate from your real ones", systemImage: "play.circle.fill", tone: .accent)
            }
            if board.quests.isEmpty {
                emptyCard
            } else {
                if board.cleared {
                    TBadge("Board cleared", systemImage: "checkmark.seal.fill", tone: .success)
                }
                ForEach(board.quests) { quest in
                    QuestRow(quest: quest)
                }
                Text("A fresh board arrives each Monday. Quests are about technique and care.")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            TSectionLabel(text: "Daily Challenge")
            ProgressionStreakCard()
        }
        .onAppear {
            // Rolls the week over if the app has been open across a Monday. Idempotent.
            if store.quests.quests.isEmpty { RewardsHub.coordinator(for: model).appOpened() }
        }
    }

    private var emptyCard: some View {
        let p = theme.palette
        return TCard {
            Label("No board yet", systemImage: "checklist")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            Text("Your three quests for the week show up here. The board is made when Terpy opens; you can also try again now.")
                .font(theme.type.callout)
                .foregroundStyle(p.textSecondary)
            TButton("Check for this week's board", systemImage: "arrow.clockwise", fullWidth: true) {
                RewardsHub.coordinator(for: model).appOpened()
            }
        }
        .environment(\.screenMode, .ritual)
    }
}

struct QuestRow: View {
    @Environment(\.theme) private var theme
    var quest: QuestState

    private var progressText: String { "\(quest.progress) of \(quest.target)" }
    private var stateText: String { quest.completed ? "Done" : "In progress" }
    private var categoryText: String { quest.category == .care ? "Care" : "Technique" }
    private var spoken: String {
        "\(quest.title). \(categoryText) quest. \(progressText). \(stateText). \(QuestBoard.xpPerQuest) XP."
    }

    var body: some View {
        let p = theme.palette
        TCard {
            HStack(alignment: .top, spacing: Space.m) {
                Image(systemName: quest.completed ? "checkmark.circle.fill" : "circle")
                    .font(theme.type.headline.weight(theme.symbolWeight))
                    .foregroundStyle(quest.completed ? p.success : p.textSecondary)
                    .frame(width: 28, height: 28)
                    .accessibilityHidden(true)
                Text(quest.title)
                    .font(theme.type.body.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ProgressionBar(progress: quest.target > 0 ? Double(quest.progress) / Double(quest.target) : 0)
            if quest.category == .care && !quest.completed {
                // Care quests are done in Care: one tap there.
                NavigationLink { CareView() } label: {
                    Label("Open Care", systemImage: "drop.fill")
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(p.accentText)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TTapStyle())
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.s) { progressLabel; Spacer(minLength: Space.s); badges }
                VStack(alignment: .leading, spacing: Space.s) { progressLabel; HStack(spacing: Space.s) { badges } }
                VStack(alignment: .leading, spacing: Space.s) { progressLabel; badges }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("progression.quest.\(quest.id)")
    }

    private var categoryIcon: String { quest.category == .care ? "drop.fill" : "scope" }

    private var progressLabel: some View {
        Text(progressText)
            .font(theme.type.numeralsSmall)
            .foregroundStyle(theme.palette.textPrimary)
            .monospacedDigit()
    }

    @ViewBuilder
    private var badges: some View {
        TBadge(stateText, systemImage: quest.completed ? "checkmark" : "hourglass",
               tone: quest.completed ? .success : .neutral)
        TBadge("\(QuestBoard.xpPerQuest) XP", systemImage: categoryIcon)
    }
}
