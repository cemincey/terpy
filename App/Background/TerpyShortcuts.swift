import AppIntents

/// Siri / Shortcuts phrases (§7.11, M9 stretch). The intents live in Extensions/Shared so the
/// widget extension can use them too. "Start flavor" / "Start a faceoff" only open the app (on the
/// slot / the 1v1 tab); heat still starts from the in-app confirmation tap (§12.1).
struct TerpyShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StopHeatIntent(),
                    phrases: ["Stop heat in \(.applicationName)", "\(.applicationName) stop heat"],
                    shortTitle: "Stop heat", systemImageName: "stop.circle")
        AppShortcut(intent: PuffcoBatteryIntent(),
                    phrases: ["Puffco battery in \(.applicationName)", "\(.applicationName) battery"],
                    shortTitle: "Puffco battery", systemImageName: "battery.75percent")
        AppShortcut(intent: PreheatInTerpyIntent(),
                    phrases: ["Preheat in \(.applicationName)"],
                    shortTitle: "Preheat", systemImageName: "flame")
        AppShortcut(intent: DabIntent(),
                    phrases: ["Dab in \(.applicationName)", "\(.applicationName) dab",
                              "Same again in \(.applicationName)"],
                    shortTitle: "Dab", systemImageName: "flame.fill")
        AppShortcut(intent: StartFlavorIntent(),
                    phrases: ["Start \(\.$slot) in \(.applicationName)", "\(.applicationName) start \(\.$slot)"],
                    shortTitle: "Start a flavor", systemImageName: "flame.circle")
        AppShortcut(intent: StartFaceoffIntent(),
                    phrases: ["Start a faceoff in \(.applicationName)", "\(.applicationName) faceoff"],
                    shortTitle: "Start a faceoff", systemImageName: "figure.boxing")
    }
}
