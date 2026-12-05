import SwiftUI

enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case home, heat, ramp, lights, faceoff

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: "Dab"
        case .heat: "Live"
        case .ramp: "Tune"
        case .lights: "Lights"
        case .faceoff: "Play"
        }
    }

    /// R10 shell: three tabs. Live and Lights live inside Dab and Tune now; their cases stay so
    /// old links and the screenshot harness still resolve, they just are not drawn in the bar.
    static var visibleCases: [AppTab] { [.home, .ramp, .faceoff] }

    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .heat: "flame.fill"
        case .ramp: "chart.line.uptrend.xyaxis"
        case .lights: "lightbulb.max.fill"
        case .faceoff: "trophy.fill"
        }
    }
}

/// Themed bottom tab bar. Selected state = accent icon/text + a shape cue (glass pill, inset
/// clay well, or Tagged spray stroke) so it never relies on color alone.
struct TTabBar: View {
    @Environment(\.theme) private var theme
    @Binding var selection: AppTab
    /// Called when the owner taps the tab they are already on (the shell pops that tab to its root).
    var onReselect: ((AppTab) -> Void)?
    @Namespace private var ns

    init(selection: Binding<AppTab>, onReselect: ((AppTab) -> Void)? = nil) {
        self._selection = selection
        self.onReselect = onReselect
    }

    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach(AppTab.visibleCases) { tab in
                item(tab)
            }
        }
        .padding(Space.xs)
        .themedSurface(theme.surface == .sticker ? .control : .capsule, stickerShadow: theme.palette.accent2)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)   // VoiceOver announces "tab, n of 3"
        .padding(.horizontal, Space.m)
        .padding(.bottom, Space.xs)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // tab bar stays compact, like the system one
    }

    private func item(_ tab: AppTab) -> some View {
        let p = theme.palette
        let selected = tab == selection
        return Button {
            // The press style already ticks on touch-down. Re-tapping the active tab pops it to root.
            guard tab != selection else { onReselect?(tab); return }
            withAnimation(theme.spring) { selection = tab }
        } label: {
            VStack(spacing: Space.xs) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 19, weight: selected ? .bold : theme.symbolWeight))
                Text(tab.title)
                    .font(theme.type.caption.weight(selected ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(selected ? (theme.surface == .plate ? p.onAccent : p.accentText) : p.textSecondary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background {
                if selected {
                    // Glow (Grandaddy Purp) is extra; the pill / weight / accent text stay the cue.
                    selectionCue
                        .themeGlow(theme, active: true)
                        .matchedGeometryEffect(id: "tab", in: ns)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(TTapStyle())
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("tab.\(tab.rawValue)")
    }

    @ViewBuilder private var selectionCue: some View {
        let p = theme.palette
        switch theme.surface {
        case .glass:
            Capsule().fill(p.accent.opacity(theme.isDark ? 0.18 : 0.16))
                .overlay(Capsule().stroke(p.accentText.opacity(0.5), lineWidth: 1))
        case .clay:
            Capsule().fill(p.surface).themedSurface(.capsule, state: .pressed)
        case .plate:
            // An inverted block (ink ground); the label switches to the base colour below.
            Rectangle().fill(p.accent)
        case .ruled:
            // Paper: a drawn rule under the word, no pill and no fill.
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Rectangle().fill(p.accent).frame(height: 2).padding(.horizontal, Space.s)
            }
        case .sticker:
            // Sits under the label, never over it.
            SprayStroke(color: p.accent2, seed: 7)
                .frame(width: 44, height: 8)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .offset(y: 5)
        }
    }
}
