import Foundation

/// A local notification Terpy should post (framework-free; the app maps it to
/// `UNNotificationRequest`). Same `id` replaces the previous one (§7.3, §7.11).
public struct HeatNotice: Sendable, Equatable {
    public enum Kind: String, Sendable { case ready, cycleDone, emergencyStop }
    public let kind: Kind
    public let id: String
    public let title: String
    public let body: String

    public static let readyID = "terpy.heat.ready"
    public static let doneID = "terpy.heat.done"
    public static let emergencyID = "terpy.heat.emergency"
}

/// Decides Ready / Cycle-done notifications. Only while Terpy is not in the foreground, and at
/// most one of each per cycle. Emergency stops are always worth a notice when backgrounded.
public struct HeatNoticePlanner: Sendable, Equatable {
    private var readySent = false
    private var doneSent = false

    public init() {}

    public mutating func notices(for events: [HeatEvent], appActive: Bool, profileName: String,
                                 useCelsius: Bool = false, finished: RecordedCycle? = nil) -> [HeatNotice] {
        var out: [HeatNotice] = []
        for e in events {
            switch e {
            case .cycleStarted:
                readySent = false
                doneSent = false
            case .reachedTemperature(_, let c):
                guard !appActive, !readySent else { continue }
                readySent = true
                let temp = c.isFinite ? " at \(Self.format(c, celsius: useCelsius))" : ""
                out.append(HeatNotice(kind: .ready, id: HeatNotice.readyID, title: "Ready",
                                      body: "\(profileName) is up to temperature\(temp). Take your dab."))
            case .cycleEnded(let summary):
                guard !appActive, !doneSent else { continue }
                doneSent = true
                let secs = Int((finished?.durationS ?? summary.durationS).rounded())
                let peak = Self.format(summary.peakTempC, celsius: useCelsius)
                var body = "\(profileName) finished: \(secs) s, peak \(peak)."
                if let f = finished, let why = f.notCountedText { body += " \(why)." }
                out.append(HeatNotice(kind: .cycleDone, id: HeatNotice.doneID, title: "Cycle done", body: body))
            case .emergencyStop(let reason):
                guard !appActive else { continue }
                out.append(HeatNotice(kind: .emergencyStop, id: HeatNotice.emergencyID, title: "Heater stopped",
                                      body: "Terpy stopped the heater: \(Self.describe(reason)). Check the device."))
            case .phaseChanged:
                break
            }
        }
        return out
    }

    public static func describe(_ r: EmergencyReason) -> String {
        switch r {
        case .overTemperature: "the chamber reached 600 °F"
        case .staleTemperature: "no temperature reading for over 4 s"
        case .targetAboveLimit: "the device target went over your limit"
        }
    }

    static func format(_ c: Double, celsius: Bool) -> String {
        celsius ? "\(Int(c.rounded())) °C" : "\(Int(Temperature.cToF(c).rounded())) °F"
    }
}
