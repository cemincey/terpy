import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// The shell: four visible tabs (Dab · Profiles · Stats · Play; Settings is a gear in each tab's
/// header), one NavigationStack per tab and a themed tab bar. Live, Ramp and Lights stay routes (deep
/// links and the screenshot harness); Ramp and Lights open the Profiles tab on their segment.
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
            case .home: NavigationStack { HomeView().settingsDestination() }.id(token(.home))
            case .heat: NavigationStack { HeatView().settingsDestination() }.id(token(.heat))
            case .ramp, .lights, .studio:
                // Profiles: Heat | Ramp | Lights in place. The legacy `ramp` / `lights` routes and a
                // pending terpy://ramp import open their segment; one stack, so re-tap pops it.
                NavigationStack {
                    ProfilesTabView(route: model.selectedTab,
                                    importPending: model.pendingRampImport != nil,
                                    remembers: !model.screenshotMode)
                        .settingsDestination()
                }.id(token(.studio))
            case .stats: NavigationStack { StatsView().settingsDestination() }.id(token(.stats))
            case .faceoff: NavigationStack { FaceoffView().settingsDestination() }.id(token(.faceoff))
            }
        }
        .onChange(of: model.selectedTab) { _, _ in model.showSettings = false }
        // R8: keep the screen awake while a cycle runs, so the live surface stays readable without
        // touching the phone. Restored the moment the cycle ends.
        .onChange(of: model.device.phase.isRunning, initial: true) { _, running in
            #if canImport(UIKit)
            UIApplication.shared.isIdleTimerDisabled = running
            #endif
        }
        .onDisappear {
            #if canImport(UIKit)
            UIApplication.shared.isIdleTimerDisabled = false
            #endif
        }
        .onChange(of: theme.surface == .plate, initial: true) { _, plate in
            SoundService.dryMechanical = plate
            MomentFeedback.instrumentFeedback = plate
        }
        .heatToasts(model)   // one host for every tab: emergency stop / refusal toasts show anywhere
        // The safe-area inset alone doesn't reach scroll content inside the per-tab NavigationStacks,
        // so the last controls on a screen ended up under the bar and couldn't be tapped. Every
        // scrolling screen also reads this clearance (`.clearsTabBar()`) and adds it as a bottom
        // content margin, so it can always scroll fully above the bar.
        .environment(\.tabBarClearance, tabBarHeight + Space.l)
        .environment(\.tabBarHeight, tabBarHeight)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // Pinned above the content on every tab: error banner, live-cycle strip (Stop), tab bar.
            VStack(spacing: Space.s) {
                ActionErrorBanner()
                CycleStrip()
                TTabBar(selection: $model.selectedTab) {
                    resetTokens[$0, default: 0] += 1
                    model.showSettings = false   // re-tapping the tab also leaves Settings
                }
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
    /// Height of everything pinned at the bottom (tab bar and any banner above it). Content that
    /// pins its own bottom bar inside a tab (the Dab Live dock) lifts itself by this much, because
    /// the shell's safe-area inset does not reach inside the per-tab NavigationStacks.
    @Entry var tabBarHeight: CGFloat = 0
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

/// Pushes Settings onto the current tab's stack when `AppModel.showSettings` is set (the header gear,
/// or any "Open Settings" button). The cycle strip stays visible because the push stays inside the shell.
private struct SettingsDestination: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content.navigationDestination(isPresented: $model.showSettings) { SettingsView() }
    }
}

extension View {
    func settingsDestination() -> some View { modifier(SettingsDestination()) }
}
