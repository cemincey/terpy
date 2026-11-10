import SwiftUI

/// 1v1 Faceoffs shell (§7.8). Scoring, bots and the parody roster arrive in M7; this screen is
/// where Tagged's decoration is allowed to be loud (celebration score, sticker, drip divider).
struct FaceoffView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let demo = model.demo
        TScreen(id: "faceoff", title: "1v1", subtitle: "Technique faceoffs against local bots") {
            TCard(sticker: true, stickerShadow: p.accent2) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Best Rip Score")
                            .font(theme.type.caption.weight(.semibold))
                            .foregroundStyle(p.textSecondary)
                        Text("\(demo.bestRipScore)")
                            .font(theme.type.celebration)
                            .foregroundStyle(p.accentText)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 8) {
                        TBadge("Rookie", systemImage: "rosette", tone: .accent)
                        Text("\(demo.faceoffWins)–\(demo.faceoffLosses) record")
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(p.textPrimary)
                    }
                }
            }
            .accessibilityElement(children: .combine)

            TCard {
                Text("How you're scored")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                ForEach(Self.criteria, id: \.self) { item in
                    HStack(spacing: 10) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(p.accentText)
                        Text(item)
                            .font(theme.type.callout)
                            .foregroundStyle(p.textPrimary)
                    }
                }
                Text("Technique only, never how much you use.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }

            if theme.decorated { DripDivider() }

            TSectionLabel(text: "Modes")
            VStack(spacing: 12) {
                ForEach(Self.modes, id: \.self) { mode in
                    HStack {
                        Text(mode)
                            .font(theme.type.body.weight(.semibold))
                            .foregroundStyle(p.textPrimary)
                        Spacer()
                        TBadge("M7", systemImage: "lock.fill", tone: .neutral)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 54)
                    .themedSurface(.control, stickerShadow: p.accent2)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("Arrives in a later update")
                }
            }
        }
    }

    static let criteria = ["Draw steadiness", "Timing", "Consistency", "Hitting the profile's temperature"]
    static let modes = ["Quick match", "Best of 3", "Ladder"]
}
