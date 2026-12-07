import SwiftUI
import TerpyKit

/// V2 Journal stub: the destination for the Dab's last-session line and every removed cycle card.
/// V6 replaces this with the full Vault Journal (session pages, curves, share cards).
struct JournalStubView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        let recent = Array(dev.sessions.recent.prefix(20))
        TScreen(id: "journal", title: "Journal",
                subtitle: "Every cycle, including device-button starts",
                showsNavBar: true, mode: .laboratory) {
            if recent.isEmpty {
                TCard {
                    Text("No cycles yet")
                        .font(theme.type.headline)
                        .foregroundStyle(theme.palette.textPrimary)
                    Text("Start a dab from Terpy or the device button. Every cycle lands here; cycles under 20 s or 450 °F are logged but not counted.")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                TSectionLabel(text: "Recent cycles")
                TCard {
                    ForEach(recent) { cycle in
                        CycleRow(cycle: cycle, useCelsius: model.units == .celsius)
                    }
                    if let err = dev.sessions.lastError { TNote(err, tone: .warning) }
                }
            }
            Text("The full Journal — session pages, temperature curves and share cards — arrives with the Vault.")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
