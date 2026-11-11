import SwiftUI

/// The 5-tab shell (§5.4): one NavigationStack per tab, themed tab bar.
struct ShellView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var model = model
        ZStack {
            switch model.selectedTab {
            case .home: NavigationStack { HomeView() }
            case .heat: NavigationStack { HeatView() }
            case .lights: NavigationStack { LightsView() }
            case .faceoff: NavigationStack { FaceoffView() }
            case .settings: NavigationStack { SettingsView() }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            TTabBar(selection: $model.selectedTab)
                .environment(\.theme, theme.cappingDynamicType(at: .xxLarge))
        }
    }
}
