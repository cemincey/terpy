import SwiftUI
import TerpyKit

/// Trophy earned (N3 §4.1): the first win over a bot gets a reveal card on the match result,
/// with the bot's emblem, "Trophy earned" and what it unlocked. Reduce Motion: fades in only.
struct TrophyReveal: View {
    @Environment(\.theme) private var theme
    var persona: BotPersona
    var botName: String
    /// Unlock rows already worded for the owner (e.g. "A lighting look · arrives in an update").
    var unlocked: [(label: String, symbol: String)]
    /// Opens the trophy shelf. The match flow supplies it (there is no route from this card alone);
    /// when it is nil no button is shown rather than a dead one.
    var onSeeShelf: (() -> Void)? = nil

    @State private var shown = false

    var body: some View {
        let p = theme.palette
        TCard(sticker: true, stickerShadow: p.accent2) {
            HStack(spacing: Space.m) {
                PersonaEmblem(persona: persona, size: 72)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label("Trophy earned", systemImage: "trophy.fill")
                        .font(theme.type.title)
                        .foregroundStyle(p.textPrimary)
                    Text("First win over \(botName). It's on your shelf.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !unlocked.isEmpty {
                Text("Unlocked")
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(p.textSecondary)
                ForEach(Array(unlocked.enumerated()), id: \.offset) { _, item in
                    Label(item.label, systemImage: item.symbol)
                        .font(theme.type.callout)
                        .foregroundStyle(p.textPrimary)
                }
            }
            if let onSeeShelf {
                TButton("See trophy shelf", systemImage: "trophy", fullWidth: true, action: onSeeShelf)
                    .accessibilityIdentifier("faceoff.trophyReveal.shelf")
            }
        }
        .scaleEffect(shown || !theme.featureMoves ? 1 : 0.88)
        .opacity(theme.motion.stepped != nil || shown ? 1 : 0)
        .modifier(DitherDissolveEffect(progress: theme.featureRevealProgress(shown), cell: 4))
        .onAppear {
            withAnimation((theme.motion.stepped == nil && !theme.reduceMotion ? theme.spring.delay(0.2) : theme.spring)) { shown = true }
        }
        .accessibilityElement(children: onSeeShelf == nil ? .combine : .contain)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier("faceoff.trophyReveal")
        .environment(\.screenMode, .ritual)
    }

    private var spoken: String {
        var s = "Trophy earned. First win over \(botName)."
        if !unlocked.isEmpty { s += " Unlocked: " + unlocked.map { $0.label }.joined(separator: ", ") + "." }
        return s
    }
}

/// Personal best callout (N3 §4.1) for the round and match results. Baselines (a first ever
/// value) are skipped: only beaten records are called out. Information only.
struct PersonalBestCallout: View {
    @Environment(\.theme) private var theme
    var events: [PersonalBestEvent]
    var opponentName: String

    static func worthShowing(_ events: [PersonalBestEvent]) -> [PersonalBestEvent] {
        events.filter { !$0.isFirst }
    }

    var body: some View {
        let p = theme.palette
        let shown = Self.worthShowing(events)
        if !shown.isEmpty {
            TCard(compact: true) {
                Label(shown.count == 1 ? "Personal best" : "Personal bests", systemImage: "star.circle.fill")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                ForEach(Array(shown.enumerated()), id: \.offset) { _, e in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Image(systemName: "star.fill")
                            .font(theme.type.caption)
                            .foregroundStyle(p.accentText)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(line(e))
                                .font(theme.type.callout)
                                .foregroundStyle(p.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            if let prev = e.previous {
                                Text("Was \(Self.number(prev, e.kind))")
                                    .font(theme.type.caption)
                                    .foregroundStyle(p.textSecondary)
                            }
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("faceoff.personalBest")
            .environment(\.screenMode, .ritual)
        }
    }

    private func line(_ e: PersonalBestEvent) -> String {
        if case .botScore = e.kind, !opponentName.isEmpty {
            return "New best against \(opponentName): \(Int(e.value.rounded()))"
        }
        return e.line
    }

    static func number(_ v: Double, _ kind: PersonalBestEvent.Kind) -> String {
        switch kind {
        case .steadiness: return "\(Int(v.rounded()))%"
        case .cleanStreak: return "\(Int(v)) rounds"
        default: return "\(Int(v.rounded()))"
        }
    }
}
