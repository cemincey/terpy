import SwiftUI
import TerpyKit

/// Trophy shelf (§7.8.5): beaten bots, unlocks, rank, best rounds and recent matches.
struct FaceoffTrophyShelfView: View {
    @Environment(\.theme) private var theme
    var store: FaceoffStore

    var body: some View {
        let p = theme.palette
        TScreen(id: "faceoff.trophies", title: "Trophy shelf", subtitle: "\(store.rating.rank.displayName) · \(Int(store.rating.rating.rounded()))", showsNavBar: true, mode: .laboratory) {
            if store.progress.trophies.isEmpty {
                TCard(sticker: true, stickerShadow: p.accent2) {
                    Image(systemName: "trophy")
                        .font(.largeTitle.weight(theme.symbolWeight))
                        .foregroundStyle(p.accentText)
                    Text("Empty shelf, for now")
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                    Text("Beat a bot in a rated match (every round a full cycle) to put their trophy here.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                }
                .environment(\.screenMode, .ritual)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.m)], spacing: Space.m) {
                    ForEach(store.progress.trophies, id: \.self) { id in
                        if let bot = store.roster.persona(id: id) {
                            VStack(spacing: Space.xs) {
                                PersonaEmblem(persona: bot, size: 58)
                                Text(store.name(bot))
                                    .font(theme.type.caption.weight(.semibold))
                                    .foregroundStyle(p.textPrimary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                Text("Best \(Int(store.record(bot).bestRoundScore.rounded()))")
                                    .font(theme.type.caption)
                                    .foregroundStyle(p.textSecondary)
                            }
                            .padding(Space.m)
                            .frame(maxWidth: .infinity)
                            .themedSurface(.control)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }

            if !store.progress.unlocks.isEmpty {
                TSectionLabel(text: "Unlocks")
                TCard {
                    ForEach(Array(store.progress.unlocks.enumerated()), id: \.offset) { _, item in
                        if case .opponent = item { EmptyView() } else {
                            Label(item.label, systemImage: item.symbol)
                                .font(theme.type.callout)
                                .foregroundStyle(p.textPrimary)
                        }
                    }
                    Text("Looks, accent colors and app icons are saved now and become usable in an update.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }

            TSectionLabel(text: "Recent matches")
            if store.history.isEmpty {
                Text("No matches yet.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .environment(\.screenMode, .ritual)
            } else {
                TCard {
                    ForEach(store.history.prefix(15)) { m in
                        HStack {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("\(m.mode.title) · \(m.opponentName)")
                                    .font(theme.type.callout)
                                    .foregroundStyle(p.textPrimary)
                                Text(m.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(theme.type.caption)
                                    .foregroundStyle(p.textSecondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: Space.xs) {
                                Text("\(m.outcome == .win ? "W" : m.outcome == .loss ? "L" : "D") \(m.playerWins)–\(m.opponentWins)")
                                    .font(theme.type.numeralsSmall)
                                    .foregroundStyle(m.outcome == .win ? p.success : p.textPrimary)
                                Text(m.rated ? String(format: "%+.0f", m.ratingDelta) : "unrated")
                                    .font(theme.type.caption)
                                    .foregroundStyle(p.textSecondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}
