import AppIntents

/// Siri / Shortcuts phrases (§7.11, M9 stretch). The intents live in Extensions/Shared so the
/// widget extension can use them too. "Start Flavor" / "Start a faceoff" are not offered yet:
/// starting heat needs the in-app confirmation, which "Preheat in Terpy" already provides.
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
    }
}
