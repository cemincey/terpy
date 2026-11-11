import Foundation

/// The 18 device fault codes (0–17) in `/p/logv/flt/*` (§7.10; names from research 03 §B, which
/// lists MinceWare's table). The research gives names only, so every `fix` below is Terpy's own
/// cautious advice and marked unconfirmed (`fixConfirmed == false`) until checked against
/// Puffco's support pages.
public enum FaultLogCode: UInt8, Codable, Sendable, CaseIterable {
    case lowBatteryCapacity = 0
    case chargeTemperatureStop = 1
    case batteryFaultAtStart = 2
    case heaterCurrentSenseFault = 3
    case heaterShort = 4
    case heaterOpen = 5
    case temperatureErratic = 6
    case temperatureLost = 7
    case safetyThermalLimit = 8
    case lowBatteryVoltage = 9
    case highBatteryTemperature = 10
    case bluetoothBondingFailed = 11
    case systemReset = 12
    case clockAdjustment = 13
    case crashDump = 14
    case heaterDump = 15
    case heaterDriverShort = 16
    case bluetoothUARTFault = 17

    public enum Severity: String, Codable, Sendable {
        /// Informational: nothing to do.
        case info
        /// Worth attention if it keeps happening.
        case warning
        /// Stop using the device until it is checked.
        case serious
    }

    public var title: String {
        switch self {
        case .lowBatteryCapacity: return "Low battery capacity"
        case .chargeTemperatureStop: return "Charging stopped (temperature)"
        case .batteryFaultAtStart: return "Battery fault at start"
        case .heaterCurrentSenseFault: return "Heater current-sense fault"
        case .heaterShort: return "Heater short"
        case .heaterOpen: return "Heater open circuit"
        case .temperatureErratic: return "Temperature reading erratic"
        case .temperatureLost: return "Temperature reading lost"
        case .safetyThermalLimit: return "Safety thermal limit"
        case .lowBatteryVoltage: return "Low battery voltage"
        case .highBatteryTemperature: return "High battery temperature"
        case .bluetoothBondingFailed: return "Bluetooth bonding failed"
        case .systemReset: return "System reset"
        case .clockAdjustment: return "Clock adjusted"
        case .crashDump: return "Firmware crash recorded"
        case .heaterDump: return "Heater diagnostic recorded"
        case .heaterDriverShort: return "Heater driver short"
        case .bluetoothUARTFault: return "Bluetooth module fault"
        }
    }

    public var severity: Severity {
        switch self {
        case .clockAdjustment, .systemReset: return .info
        case .lowBatteryCapacity, .chargeTemperatureStop, .lowBatteryVoltage, .bluetoothBondingFailed,
             .temperatureErratic, .temperatureLost, .crashDump, .heaterDump, .bluetoothUARTFault, .highBatteryTemperature:
            return .warning
        case .batteryFaultAtStart, .heaterCurrentSenseFault, .heaterShort, .heaterOpen, .safetyThermalLimit, .heaterDriverShort:
            return .serious
        }
    }

    /// Plain-English next step. [UNCONFIRMED] — not from Puffco documentation (see type doc).
    public var fix: String {
        switch self {
        case .lowBatteryCapacity:
            return "Charge the device fully. If this keeps appearing, the battery may be wearing out — contact Puffco support."
        case .chargeTemperatureStop:
            return "Charging paused because the battery was too hot or cold. Move to room temperature and charge again."
        case .batteryFaultAtStart:
            return "Charge the device and try again. If it repeats, stop using it and contact Puffco support."
        case .heaterCurrentSenseFault:
            return "Let it cool, then reseat the chamber/atomizer and try again. If it repeats, contact Puffco support."
        case .heaterShort, .heaterDriverShort:
            return "Stop using the device. Let it cool, check the chamber/atomizer for damage or debris, and contact Puffco support."
        case .heaterOpen:
            return "The heater isn't connecting. Let it cool, reseat or clean the chamber/atomizer contacts, then try again."
        case .temperatureErratic, .temperatureLost:
            return "Let it cool, reseat the chamber/atomizer and clean the contacts. If it repeats, contact Puffco support."
        case .safetyThermalLimit:
            return "The device got too hot and stopped itself. Let it cool fully before the next cycle."
        case .lowBatteryVoltage:
            return "Charge the device."
        case .highBatteryTemperature:
            return "Let the device cool down before heating or charging again."
        case .bluetoothBondingFailed:
            return "Forget the device in iOS Bluetooth settings and in Terpy, then pair again."
        case .systemReset:
            return "The device restarted. Nothing to do unless it happens often."
        case .clockAdjustment:
            return "The device clock was changed (Terpy syncs it on connect). Nothing to do."
        case .crashDump:
            return "The firmware recorded a crash. Update firmware with the official Puffco app if one is available."
        case .heaterDump:
            return "The heater saved diagnostic data. Nothing to do unless heater faults also appear."
        case .bluetoothUARTFault:
            return "Restart the device. If Bluetooth keeps failing, contact Puffco support."
        }
    }

    /// No fix text is confirmed by the research (names only).
    public var fixConfirmed: Bool { false }
}

/// One fault-log entry: `[epoch u32 LE][code u8]`.
public struct FaultLogEntry: Codable, Sendable, Equatable {
    public var epochSeconds: UInt32
    public var rawCode: UInt8

    public init(epochSeconds: UInt32, rawCode: UInt8) {
        self.epochSeconds = epochSeconds
        self.rawCode = rawCode
    }

    public var code: FaultLogCode? { FaultLogCode(rawValue: rawCode) }
    public var date: Date { Date(timeIntervalSince1970: Double(epochSeconds)) }
    /// The device clock was probably unset when this was logged (before 2020).
    public var clockLikelyUnset: Bool { epochSeconds < 1_577_836_800 }

    public var title: String { code?.title ?? "Unknown fault (\(rawCode))" }
    public var fix: String { code?.fix ?? "Terpy doesn't know this code. Contact Puffco support if it repeats." }
}

public enum FaultLogDecoder {
    public static let entrySize = 5
    /// MinceWare shows the last 20.
    public static let defaultLimit = 20

    /// Decode one entry. Byte order is little-endian like every other Lorax value [UNCONFIRMED on the Proxy].
    public static func decodeEntry(_ bytes: [UInt8]) -> FaultLogEntry? {
        guard bytes.count >= entrySize, let t = LE.u32(bytes) else { return nil }
        return FaultLogEntry(epochSeconds: t, rawCode: bytes[4])
    }

    /// Decode a buffer of back-to-back entries (trailing partial bytes ignored), and drop
    /// all-zero / all-0xFF padding entries.
    public static func decodeEntries(_ bytes: [UInt8]) -> [FaultLogEntry] {
        var out: [FaultLogEntry] = []
        var i = 0
        while i + entrySize <= bytes.count {
            let chunk = Array(bytes[i..<(i + entrySize)])
            if !(chunk.allSatisfy { $0 == 0 } || chunk.allSatisfy { $0 == 0xFF }), let e = decodeEntry(chunk) {
                out.append(e)
            }
            i += entrySize
        }
        return out
    }

    /// Newest first, at most `limit`.
    public static func recent(_ entries: [FaultLogEntry], limit: Int = defaultLimit) -> [FaultLogEntry] {
        Array(entries.sorted { $0.epochSeconds > $1.epochSeconds }.prefix(Swift.max(0, limit)))
    }

    /// Counts per code (unknown codes keyed by raw value), for a "seen 3×" badge.
    public static func counts(_ entries: [FaultLogEntry]) -> [UInt8: Int] {
        var out: [UInt8: Int] = [:]
        for e in entries { out[e.rawCode, default: 0] += 1 }
        return out
    }
}
