import AppIntents
import SwiftUI
import WidgetKit

/// Control Center / Lock Screen / Action button control "Preheat in Terpy" (§5.5, M9 stretch).
/// Opens Terpy; Terpy asks for a confirmation tap before any heat starts (§12.1).
struct PreheatControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.terpy.control.preheat") {
            ControlWidgetButton(action: PreheatInTerpyIntent()) {
                Label("Preheat in Terpy", systemImage: "flame")
            }
        }
        .displayName("Preheat in Terpy")
        .description("Opens Terpy and asks you to confirm before heating.")
    }
}
