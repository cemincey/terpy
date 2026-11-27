import SwiftUI
import TerpyKit

/// Pick an opponent: the roster by tier, with locks and head-to-head records (Appendix A).
struct FaceoffRosterView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    var store: FaceoffStore
    var mode: FaceoffMode
    @State private var detail: BotPersona?

    var body: some View {
        let p = theme.palette
        TScreen(id: "faceoff.roster", title: mode.title, subtitle: mode.blurb, showsNavBar: true) {
            ForEach(store.tiers, id: \.self) { tier in
                let bots = store.roster.personas(inTier: tier)
                let isBoss = bots.contains { $0.isFinalBoss }
                TSectionLabel(text: isBoss ? "Final Boss" : "Tier \(tier) · \(Int(BotTier(rawValue: tier)?.rating ?? 0))")
                VStack(spacing: Space.m) {
                    ForEach(bots) { bot in
                        row(bot)
                    }
                }
            }
            Text("Locked bots open as you beat every bot in the tier below.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
        }
        .tSheet(isPresented: Binding(get: { detail != nil }, set: { if !$0 { detail = nil } }),
                title: detail.map { store.name($0) } ?? "") {
            if let bot = detail { BotDetail(store: store, bot: bot, mode: mode) { detail = nil } }
        }
    }

    private func row(_ bot: BotPersona) -> some View {
        let p = theme.palette
        let unlocked = store.isUnlocked(bot)
        let h2h = store.record(bot)
        return Button { detail = bot } label: {
            HStack(spacing: Space.m) {
                PersonaEmblem(persona: bot, size: 46, locked: !unlocked)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(store.name(bot))
                        .font(theme.type.body.weight(.semibold))
                        .foregroundStyle(p.textPrimary)
                    Text(unlocked ? bot.title : store.lockReason(bot))
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: Space.xs) {
                    if store.isBeaten(bot) {
                        TBadge("Beaten", systemImage: "checkmark.seal.fill", tone: .success)
                    } else if !unlocked {
                        TBadge("Locked", systemImage: "lock.fill")
                    }
                    if h2h.wins + h2h.losses + h2h.draws > 0 {
                        Text("\(h2h.wins)–\(h2h.losses)\(h2h.draws > 0 ? "–\(h2h.draws)" : "")")
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textPrimary)
                    }
                }
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.m)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
            .themedSurface(.control)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(unlocked ? "Shows details and Start" : "Locked. \(store.lockReason(bot))")
        .accessibilityIdentifier("faceoff.bot.\(bot.id)")
    }
}

/// Bot card: stats, signature, record, and Start.
private struct BotDetail: View {
    @Environment(\.theme) private var theme
    var store: FaceoffStore
    var bot: BotPersona
    var mode: FaceoffMode
    var close: () -> Void

    var body: some View {
        let p = theme.palette
        let unlocked = store.isUnlocked(bot)
        let h2h = store.record(bot)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.m) {
                    PersonaEmblem(persona: bot, size: 64, locked: !unlocked)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(bot.title)
                            .font(theme.type.headline)
                            .foregroundStyle(p.textPrimary)
                        Text("Tier \(bot.tier) · rating \(Int(bot.rating))")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                }
                Text(bot.playStyle)
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
                stats
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(bot.signature.name)
                        .font(theme.type.callout.weight(.bold))
                        .foregroundStyle(p.accentText)
                    Text(bot.signature.description)
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
                Text("Prefers \(bot.preferredPresets.map { FaceoffPresetMap.preset(for: $0).name }.joined(separator: " / "))")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                Text("Head to head: \(h2h.wins) W · \(h2h.losses) L · \(h2h.draws) D · best round \(Int(h2h.bestRoundScore.rounded()))")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                if unlocked {
                    TButton("Start \(mode.title)", systemImage: "flag.checkered", kind: .primary, fullWidth: true) {
                        close()
                        // Let the sheet finish dismissing before the match cover presents.
                        Task {
                            try? await Task.sleep(for: .milliseconds(450))
                            store.begin(mode: mode, botID: bot.id)
                        }
                    }
                    .accessibilityIdentifier("faceoff.start")
                } else {
                    Label(store.lockReason(bot), systemImage: "lock.fill")
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(p.textSecondary)
                }
            }
        }
    }

    private var stats: some View {
        let s = bot.stats
        let items: [(String, Int)] = [("Lungs", s.lungs), ("Stamina", s.stamina), ("Heat", s.heat),
                                      ("Consistency", s.consistency), ("Clutch", s.clutch), ("Pace", s.pace)]
        return VStack(spacing: Space.xs) {
            ForEach(items, id: \.0) { item in
                HStack {
                    Text(item.0)
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .frame(width: 92, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(theme.palette.track)
                            Capsule().fill(theme.palette.accent)
                                .frame(width: geo.size.width * Double(item.1) / 100)
                        }
                    }
                    .frame(height: 8)
                    Text("\(item.1)")
                        .font(theme.type.numeralsSmall)
                        .foregroundStyle(theme.palette.textPrimary)
                        .frame(width: 32, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.0) \(item.1)")
            }
        }
    }
}
