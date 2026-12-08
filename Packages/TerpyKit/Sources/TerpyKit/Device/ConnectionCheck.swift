import Foundation

/// What the app already knows about the link. nil = not known. No new traffic is needed to fill
/// this in: it comes from existing store/session state.
public struct ConnectionFacts: Sendable, Equatable {
    public var bluetoothOn: Bool?
    public var deviceFound: Bool?
    public var connected: Bool?
    public var unlocked: Bool?
    public var stateReadable: Bool?
    public var temperatureReadable: Bool?
    public var drawReadingPresent: Bool?
    public var isDemo: Bool

    public init(bluetoothOn: Bool? = nil, deviceFound: Bool? = nil, connected: Bool? = nil, unlocked: Bool? = nil,
                stateReadable: Bool? = nil, temperatureReadable: Bool? = nil, drawReadingPresent: Bool? = nil,
                isDemo: Bool = false) {
        self.bluetoothOn = bluetoothOn
        self.deviceFound = deviceFound
        self.connected = connected
        self.unlocked = unlocked
        self.stateReadable = stateReadable
        self.temperatureReadable = temperatureReadable
        self.drawReadingPresent = drawReadingPresent
        self.isDemo = isDemo
    }
}

public enum ConnectionStageID: String, Sendable, CaseIterable {
    case bluetooth, deviceFound, connected, unlocked, stateReadable, temperatureReadable, drawReading

    public var title: String {
        switch self {
        case .bluetooth: "Bluetooth is on"
        case .deviceFound: "Device found"
        case .connected: "Connected"
        case .unlocked: "Unlocked and authenticated"
        case .stateReadable: "Device state readable"
        case .temperatureReadable: "Temperature readable"
        case .drawReading: "Draw reading present"
        }
    }

    /// Plain next step when this stage fails.
    public var remediation: String {
        switch self {
        case .bluetooth: "Turn Bluetooth on in Control Center, and allow Terpy under Settings → Privacy & Security → Bluetooth."
        case .deviceFound: "Wake the device (press its button once), keep it within a few feet, and make sure no other app or phone is connected to it."
        case .connected: "Keep Terpy open and the device awake. If it keeps failing, turn the device off and on, then reconnect."
        case .unlocked: "The unlock key is missing or was refused. Rebuild the app with the unlock key set; Demo mode still works."
        case .stateReadable: "The device connected but isn't answering. Wake it, move closer, and reconnect."
        case .temperatureReadable: "The temperature isn't coming through. Reconnect; if it stays blank, export this log."
        case .drawReading: "No draw reading yet. Open Sensor check and take a gentle pull; if it stays empty, export this log."
        }
    }
}

public struct ConnectionStage: Sendable, Equatable, Identifiable {
    public enum Result: String, Sendable { case pass, fail, unknown }
    public var stage: ConnectionStageID
    public var result: Result
    /// Remediation for a failed stage, or why a stage is unknown; nil when passed.
    public var advice: String?
    public var id: String { stage.rawValue }
}

/// Maps known facts to a staged list. A stage after a failed one is `unknown` (it can't be told),
/// never a guess. Demo counts Bluetooth and discovery as passed.
public enum ConnectionCheck {
    public static func evaluate(_ f: ConnectionFacts) -> [ConnectionStage] {
        let raw: [(ConnectionStageID, Bool?)] = [
            (.bluetooth, f.isDemo ? true : f.bluetoothOn),
            (.deviceFound, f.isDemo ? true : f.deviceFound),
            (.connected, f.connected),
            (.unlocked, f.unlocked),
            (.stateReadable, f.stateReadable),
            (.temperatureReadable, f.temperatureReadable),
            (.drawReading, f.drawReadingPresent),
        ]
        var blocker: ConnectionStageID?
        var out: [ConnectionStage] = []
        for (id, value) in raw {
            if let b = blocker {
                out.append(ConnectionStage(stage: id, result: .unknown, advice: "Can't tell until “\(b.title)” passes."))
                continue
            }
            switch value {
            case .some(true):
                out.append(ConnectionStage(stage: id, result: .pass, advice: nil))
            case .some(false):
                out.append(ConnectionStage(stage: id, result: .fail, advice: id.remediation))
                // The draw reading is the last stage, so it blocks nothing.
                if id != .drawReading { blocker = id }
            case .none:
                let why = id == .drawReading ? "Only seen while heating or in Sensor check." : "Not known yet."
                out.append(ConnectionStage(stage: id, result: .unknown, advice: why))
            }
        }
        return out
    }

    /// Plain lines for the exported log.
    public static func exportLines(_ stages: [ConnectionStage]) -> [String] {
        stages.map { s in
            let tag = s.result == .pass ? "PASS" : s.result == .fail ? "FAIL" : "UNKNOWN"
            return "\(tag)  \(s.stage.title)" + (s.advice.map { " - \($0)" } ?? "")
        }
    }

    /// R15 M7: the staged list finished into one plain next step. A failed stage wins; otherwise an
    /// unknown draw reading is the only thing worth chasing; otherwise everything that can pass did.
    public struct NextStep: Sendable, Equatable {
        public enum Tone: String, Sendable { case act, watch, done }
        public var headline: String
        public var detail: String
        public var tone: Tone
    }

    public static func nextStep(_ stages: [ConnectionStage]) -> NextStep {
        // A broken link outranks everything; a quiet draw sensor is not a fault, just unproven.
        if let failed = stages.first(where: { $0.result == .fail && $0.stage != .drawReading }) {
            return NextStep(headline: failed.stage.title,
                            detail: failed.advice ?? failed.stage.remediation,
                            tone: .act)
        }
        if let draw = stages.first(where: { $0.stage == .drawReading }),
           draw.result != .pass {
            return NextStep(headline: "Draw reading not seen yet",
                            detail: "It only shows while heating or in Sensor check. Nothing is wrong — just unproven.",
                            tone: .watch)
        }
        if let unknown = stages.first(where: { $0.result == .unknown }) {
            return NextStep(headline: unknown.stage.title,
                            detail: unknown.advice ?? "Not known yet.",
                            tone: .watch)
        }
        return NextStep(headline: "Everything that can pass did",
                        detail: "Bluetooth, the device, the link and the readings all check out.",
                        tone: .done)
    }
}
