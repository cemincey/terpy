import AppIntents
import Foundation

// Compiled into BOTH the app and the TerpyWidgets extension (project.yml). The extension needs the
// types for `Button(intent:)` and the Control; the work happens only in the app process, where the
// `TERPY_APP` compilation condition is set and `TerpyRuntime.handler` reaches the live connection.
//
// Safety (§12.1): no intent here starts heat. "Preheat in Terpy" only opens the app and asks for a
// confirmation tap there; the tap calls `DeviceStore.startHeat()` like any other Start button.

/// Implemented by the app's `BackgroundServices` (App/Background). Nil in the widget extension.
@MainActor
protocol TerpyIntentHandler: AnyObject {
    func intentStopHeat() async -> String
    func intentBoost() async -> String
    func intentBatteryText() -> String?
    func intentRequestPreheat()
}

@MainActor
enum TerpyRuntime {
    static var handler: (any TerpyIntentHandler)?
}

/// Stop heat — Live Activity / Dynamic Island button and a Shortcut. Runs in the app's process
/// (`LiveActivityIntent`), so it can reach the BLE session even while Terpy is backgrounded.
struct StopHeatIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop heat"
    static var description: IntentDescription { IntentDescription("Stops your Puffco's heat cycle now.") }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if TERPY_APP
        if let handler = TerpyRuntime.handler {
            let text = await handler.intentStopHeat()
            return .result(dialog: "\(text)")
        }
        #endif
        return .result(dialog: "Open Terpy to stop heat, or press the device button.")
    }
}

/// Boost — Live Activity button only (not offered as a Shortcut). Only acts while a cycle runs.
struct BoostHeatIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Boost"
    static var description: IntentDescription { IntentDescription("Adds a boost to the running heat cycle.") }
    static var isDiscoverable: Bool { false }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if TERPY_APP
        if let handler = TerpyRuntime.handler {
            let text = await handler.intentBoost()
            return .result(dialog: "\(text)")
        }
        #endif
        return .result(dialog: "Open Terpy to boost.")
    }
}

/// "Puffco battery" Shortcut: answers from the live device in the app, else from the snapshot.
struct PuffcoBatteryIntent: AppIntent {
    static let title: LocalizedStringResource = "Puffco battery"
    static var description: IntentDescription { IntentDescription("Tells you your Puffco's battery level.") }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        #if TERPY_APP
        if let text = TerpyRuntime.handler?.intentBatteryText() {
            return .result(dialog: "\(text)")
        }
        #endif
        guard let snap = SnapshotStore.read(), let pct = snap.batteryPct else {
            return .result(dialog: "Terpy doesn't have a battery reading yet. Open Terpy near your Puffco.")
        }
        let age = RelativeDateTimeFormatter().localizedString(for: snap.updatedAt, relativeTo: Date())
        let charging = snap.charging ? ", charging" : ""
        return .result(dialog: "\(snap.deviceName) battery: \(pct)%\(charging) (as of \(age)).")
    }
}

/// "Preheat in Terpy" — the Control Center control and a Shortcut. Opens Terpy, which shows a
/// confirmation with the profile; heat starts only when the owner taps Start there (§12.1).
struct PreheatInTerpyIntent: AppIntent {
    static let title: LocalizedStringResource = "Preheat in Terpy"
    static var description: IntentDescription {
        IntentDescription("Opens Terpy and asks you to confirm before it starts heat.")
    }
    static var openAppWhenRun: Bool { true }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if TERPY_APP
        if let handler = TerpyRuntime.handler {
            handler.intentRequestPreheat()
            return .result()
        }
        #endif
        // Ran outside the app process: leave a flag the app picks up when it becomes active.
        SnapshotStore.markPendingPreheat()
        return .result()
    }
}
