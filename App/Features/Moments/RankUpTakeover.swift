import SwiftUI
import TerpyKit
import UIKit

/// Rank up (N3 §4.1): a full-screen takeover on the match result: old rank → new rank, the
/// theme's celebration, one line of copy and one Continue button. Shown only while no heat
/// cycle is running (the match flow holds it back until the device is idle, so it can never sit
/// over Stop). Reduce Motion: it fades in; the ranks don't slide.
struct RankUpTakeover: View {
    @Environment(\.theme) private var theme
    var from: TerpRank
    var to: TerpRank
    var onContinue: () -> Void

    @State private var arrived = false
    /// The sound, haptic and announcement play once, even if the view appears again (the match flow
    /// can rebuild it when the device goes idle or the stage changes).
    @State private var feedbackPlayed = false

    var body: some View {
        let p = theme.palette
        ZStack {
            ThemedBackdrop(animated: false).ignoresSafeArea()
            CelebrationBurst(importance: .match)
                .frame(maxWidth: .infinity)
                .frame(height: 340)
                .offset(y: -60)
            // Scrolls at accessibility text sizes so Continue is always reachable; on a normal size the
            // content fills the screen exactly as before.
            GeometryReader { geo in
                ScrollView {
                    content(p)
                        .frame(minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
            .opacity(theme.motion.stepped != nil || arrived ? 1 : 0)
        .modifier(DitherDissolveEffect(progress: theme.featureRevealProgress(arrived), cell: 4))
            .offset(y: arrived || !theme.featureMoves ? 0 : 24)
        }
        .accessibilityElement(children: .contain)
        .environment(\.screenMode, .ritual)
        .accessibilityAddTraits(.isModal)
        .onAppear {
            withAnimation(theme.spring) { arrived = true }
            guard !feedbackPlayed else { return }
            feedbackPlayed = true
            MomentFeedback.rankUp()
            UIAccessibility.post(notification: .announcement,
                                 argument: "Rank up: \(from.displayName) to \(to.displayName)")
        }
    }

    private func content(_ p: ThemePalette) -> some View {
        VStack(spacing: Space.xl) {
            Spacer(minLength: Space.xl)
            Text(theme.plate != nil ? "Rank up · transmutation" : "Rank up")
                .font(theme.type.display)
                .foregroundStyle(p.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) { ranks }
                VStack(spacing: Space.m) { ranksVertical }
            }
            Text(Self.line(for: to))
                .font(theme.type.body)
                .foregroundStyle(p.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.xl)
            TButton("Continue", systemImage: "arrow.right", kind: .primary, fullWidth: true, action: onContinue)
                .accessibilityIdentifier("faceoff.rankUp.continue")
                .padding(.bottom, Space.xl)
        }
        .padding(.horizontal, Space.xl)
    }

    @ViewBuilder private var ranks: some View {
        chip(from, current: false)
        Image(systemName: "arrow.right")
            .font(theme.type.title.weight(.bold))
            .foregroundStyle(theme.palette.textSecondary)
            .accessibilityHidden(true)
        chip(to, current: true)
    }

    @ViewBuilder private var ranksVertical: some View {
        chip(from, current: false)
        Image(systemName: "arrow.down")
            .font(theme.type.title.weight(.bold))
            .foregroundStyle(theme.palette.textSecondary)
            .accessibilityHidden(true)
        chip(to, current: true)
    }

    private func chip(_ rank: TerpRank, current: Bool) -> some View {
        let p = theme.palette
        return VStack(spacing: Space.xs) {
            Image(systemName: current ? "rosette" : "circle.dashed")
                .font(theme.type.title.weight(theme.symbolWeight))
                .foregroundStyle(current ? p.accentText : p.textSecondary)
                .accessibilityHidden(true)
            Text(rank.displayName)
                .font(current ? theme.type.title : theme.type.headline)
                .foregroundStyle(current ? p.textPrimary : p.textSecondary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(current ? "New rank" : "Was")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .themedSurface(.card, state: current ? .selected : .raised)
        .themeGlow(theme, active: current)
        .accessibilityElement(children: .combine)
    }

    /// One original line per rank. About technique, never about using more.
    static func line(for rank: TerpRank) -> String {
        switch rank {
        case .kief: "Every collection starts with the fine stuff."
        case .hash: "Pressed together. Your timing is starting to hold."
        case .shatter: "Clean and glassy. The steadiness shows."
        case .budder: "Smooth and whipped. Nice control on the pull."
        case .sauce: "Saucy technique. The bots noticed."
        case .diamonds: "Pure and crystal clear. Precision pays off."
        case .liveRosin: "Top shelf technique, pressed with care."
        case .lungsOfSteel: "The top of the ladder. Calm, steady, exact."
        }
    }
}

extension TerpRank {
    /// Position on the rank ladder (Kief = 0). Higher is a better rank.
    var ladderIndex: Int { TerpRank.allCases.firstIndex(of: self) ?? 0 }
}
