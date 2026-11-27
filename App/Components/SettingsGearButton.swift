import SwiftUI

/// The Settings entry (v2 D1): a gear in every tab's header. Settings is pushed onto the current tab's
/// stack, so the live-cycle strip and tab bar stay in view.
struct SettingsGearButton: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        Button { model.openSettings() } label: {
            Image(systemName: "gearshape.fill")
                .font(.body.weight(theme.symbolWeight))
                .foregroundStyle(theme.palette.textPrimary)
                .frame(width: 44, height: 44)
                .themedSurface(.circle)
        }
        .buttonStyle(TTapStyle())
        .accessibilityLabel("Settings")
        .accessibilityIdentifier("header.settings")
    }
}
