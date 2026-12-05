import AppIntents
import Foundation

// Compiled into BOTH the app and the TerpyWidgets extension (project.yml). The extension needs the
// types for `Button(intent:)` and the Control; the work happens only in the app process, where the
// `TERPY_APP` compilation condition is set and `TerpyRuntime.handler` reaches the live connection.
//
// Safety (§12.1): no intent here starts heat. "Preheat in Terpy" and "Start <flavor>" only open the
// app and ask for a confirmation tap there; the tap calls `DeviceStore.startHeat()` like any other
// Start button. "Start a faceoff" only opens the 1v1 tab.

/// Implemented by the app's `BackgroundServices` (App/Background). Nil in the widget extension.
@MainActor
protocol TerpyIntentHandler: AnyObject {
    func intentStopHeat() async -> String
    func intentBoost() async -> String
    func intentBatteryText() -> String?
    /// Shows the "Start heat?" confirmation, first selecting `slot` (0-based) when given and possible.
    func intentRequestPreheat(slot: Int?)
    /// Switches to the 1v1 tab. Never starts a round: rounds begin from the lobby's own buttons.
    func intentOpenFaceoff()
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
            handler.intentRequestPreheat(slot: nil)
            return .result()
        }
        #endif
        // Ran outside the app process: leave a flag the app picks up when it becomes active.
        SnapshotStore.markPendingLaunch(.preheat)
        return .result()
    }
}

/// "Dab in Terpy" — the fastest outside-the-app path (R8). One Siri/Shortcuts/Action Button tap
/// opens Terpy on the confirmation with the last-used profile already selected. It still does not
/// start heat; the owner's Start tap does that (§12.1).
struct DabIntent: AppIntent {
    static let title: LocalizedStringResource = "Dab in Terpy"
    static var description: IntentDescription {
        IntentDescription("Opens Terpy ready to dab, with the last-used profile selected.")
    }
    static var openAppWhenRun: Bool { true }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if TERPY_APP
        if let handler = TerpyRuntime.handler {
            handler.intentRequestPreheat(slot: nil)
            return .result()
        }
        #endif
        SnapshotStore.markPendingLaunch(.preheat)
        return .result()
    }
}

/// Which of the four device slots a "Start flavor" Shortcut means (slot 1 is the first, "Flavor").
enum FlavorSlot: Int, AppEnum {
    case one = 1, two, three, four

    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Flavor slot" }
    static var caseDisplayRepresentations: [FlavorSlot: DisplayRepresentation] {
        [.one: "Slot 1", .two: "Slot 2", .three: "Slot 3", .four: "Slot 4"]
    }

    /// 0-based device slot, the id `DeviceStore` uses for its profile chips.
    var deviceSlot: Int { rawValue - 1 }
}

/// "Start <slot> in Terpy": selects the slot, then shows the same confirmation as Preheat.
/// Heat starts only when the owner taps Start in the app (§12.1); the slot is just pre-selected.
struct StartFlavorIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a flavor in Terpy"
    static var description: IntentDescription {
        IntentDescription("Opens Terpy on the slot you pick and asks you to confirm before it starts heat.")
    }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Slot", default: .one)
    var slot: FlavorSlot

    init() {}
    init(slot: FlavorSlot) { self.slot = slot }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if TERPY_APP
        if let handler = TerpyRuntime.handler {
            handler.intentRequestPreheat(slot: slot.deviceSlot)
            return .result()
        }
        #endif
        SnapshotStore.markPendingLaunch(.preheat, slot: slot.deviceSlot)
        return .result()
    }
}

/// "Start a faceoff in Terpy": opens the 1v1 tab. A round needs the lobby's own choices and then
/// the device's heat, so nothing starts from here.
struct StartFaceoffIntent: AppIntent {
    static let title: LocalizedStringResource = "Start a faceoff in Terpy"
    static var description: IntentDescription {
        IntentDescription("Opens Terpy on the 1v1 tab so you can pick a mode and a bot.")
    }
    static var openAppWhenRun: Bool { true }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        #if TERPY_APP
        if let handler = TerpyRuntime.handler {
            handler.intentOpenFaceoff()
            return .result()
        }
        #endif
        SnapshotStore.markPendingLaunch(.faceoff)
        return .result()
    }
}
