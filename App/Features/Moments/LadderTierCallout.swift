import SwiftUI
import TerpyKit

/// Ladder tier opened (N3 §4.1): when a win opens new opponents, a callout with their emblems
/// and a "See roster" action. Fades in (a short rise without Reduce Motion).
struct LadderTierCallout: View {
    @Environment(\.theme) private var theme
    /// The personas that just opened, in roster order.
    var opened: [BotPersona]
    /// Display names (renames / parody aliases applied), same order as `opened`.
    var names: [String]
    var onSeeRoster: () -> Void

    @State private var shown = false

    var body: some View {
        let p = theme.palette
        TCard(sticker: true, stickerShadow: p.accent2) {
            Label(title, systemImage: "lock.open.fill")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            HStack(spacing: -10) {
                ForEach(opened.prefix(6)) { persona in
                    PersonaEmblem(persona: persona, size: 48)
                }
            }
            .accessibilityHidden(true)
            Text(names.joined(separator: ", "))
                .font(theme.type.callout)
                .foregroundStyle(p.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            TButton("See roster", systemImage: "person.3.fill", fullWidth: true, action: onSeeRoster)
                .accessibilityIdentifier("faceoff.tierOpened.roster")
        }
        .opacity(theme.motion.stepped != nil || shown ? 1 : 0)
        .modifier(DitherDissolveEffect(progress: theme.featureRevealProgress(shown), cell: 4))
        .offset(y: shown || !theme.featureMoves ? 0 : 12)
        .onAppear {
            withAnimation((theme.motion.stepped == nil && !theme.reduceMotion ? theme.spring.delay(0.3) : theme.spring)) { shown = true }
        }
        .accessibilityElement(children: .contain)
        .environment(\.screenMode, .ritual)
        .accessibilityLabel("\(title): \(names.joined(separator: ", "))")
    }

    private var title: String {
        if opened.contains(where: { $0.isFinalBoss }) { return "Final Boss opened" }
        let tiers = Set(opened.map(\.tier))
        if tiers.count == 1, let t = tiers.first { return "Tier \(t) opened" }
        return "New opponents opened"
    }
}
