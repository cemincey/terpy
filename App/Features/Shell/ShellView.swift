import SwiftUI

/// The 5-tab shell (§5.4): one NavigationStack per tab, themed tab bar.
struct ShellView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// Measured height of everything pinned above the content: tab bar, plus the cycle strip and
    /// action-error banner when shown.
    @State private var tabBarHeight: CGFloat = 76
    /// Bumped to pop a tab back to its root (re-tapping the active tab). Changing a NavigationStack's
    /// identity rebuilds it, which is all "pop to root" needs here; no AppModel change required.
    @State private var resetTokens: [AppTab: Int] = [:]

    private func token(_ tab: AppTab) -> Int { resetTokens[tab, default: 0] }

    var body: some View {
        @Bindable var model = model
        ZStack {
            switch model.selectedTab {
            case .home: NavigationStack { HomeView() }.id(token(.home))
            case .heat: NavigationStack { HeatView() }.id(token(.heat))
            case .lights: NavigationStack { LightsView() }.id(token(.lights))
            case .faceoff: NavigationStack { FaceoffView() }.id(token(.faceoff))
            case .settings: NavigationStack { SettingsView() }.id(token(.settings))
            }
        }
        .heatToasts(model)   // one host for every tab: emergency stop / refusal toasts show anywhere
        // The safe-area inset alone doesn't reach scroll content inside the per-tab NavigationStacks,
        // so the last controls on a screen ended up under the bar and couldn't be tapped. Every
        // scrolling screen also reads this clearance (`.clearsTabBar()`) and adds it as a bottom
        // content margin, so it can always scroll fully above the bar.
        .environment(\.tabBarClearance, tabBarHeight + Space.l)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Pinned above the content on every tab: error banner, live-cycle strip (Stop), tab bar.
            VStack(spacing: Space.s) {
                ActionErrorBanner()
                CycleStrip()
                TTabBar(selection: $model.selectedTab) { resetTokens[$0, default: 0] += 1 }
            }
            .environment(\.theme, theme.cappingDynamicType(at: .xxLarge))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // pinned chrome stays compact
            .animation(theme.spring, value: model.device.phase.isRunning)
            .animation(theme.spring, value: model.device.actionError)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tabBarHeight = $0 }
        }
    }
}

extension EnvironmentValues {
    /// Bottom space a scrolling screen needs so its last element clears the floating tab bar.
    /// 0 outside the tab shell (sheets, full-screen covers, onboarding).
    @Entry var tabBarClearance: CGFloat = 0
}

/// Adds the tab-bar clearance as a bottom scroll-content margin.
private struct ClearsTabBar: ViewModifier {
    @Environment(\.tabBarClearance) private var clearance
    func body(content: Content) -> some View {
        content.contentMargins(.bottom, clearance, for: .scrollContent)
    }
}

extension View {
    /// Apply to any vertical ScrollView shown inside a tab so its bottom content stays tappable.
    func clearsTabBar() -> some View { modifier(ClearsTabBar()) }
}
