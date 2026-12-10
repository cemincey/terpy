import Foundation

// M3: what Terpy reads from a freshly unlocked device (§6.9 "read device info"), the first-connect
// byte-exact backup (§7.1 step 3) and the active-slot select. Everything here is read-only except
// `selectProfile`, which writes `/p/app/hcs` only while not heating.

/// Chamber type from `/p/htr/chmt` (§6.7: 0 none, 1 standard, 2 3DXL, 3 3D, 4/5 Proxy).
public struct ChamberType: Sendable, Equatable, Codable, Hashable {
    public let raw: UInt8
    public init(raw: UInt8) { self.raw = raw }

    public var isProxy: Bool { raw == 4 || raw == 5 }

    public var label: String {
        switch raw {
        case 0: "No chamber"
        case 1: "Standard"
        case 2: "3D XL"
        case 3: "3D"
        case 4, 5: "Proxy"
        default: "Unknown (\(raw))"
        }
    }
}

/// Firmware as read from `/p/sys/fw/ver` (+ `/p/sys/fw/api`). The exact wire encoding on the Proxy
/// is unconfirmed (PROTOCOL_NOTES Q8), so decoding is tolerant and the raw bytes are kept.
public struct FirmwareInfo: Sendable, Equatable, Codable {
    /// Revision number (bijective base-21; "AB" = 23), nil if undecodable.
    public let number: Int?
    /// Letters as the official app shows them (e.g. "AV").
    public let letters: String?
    public let apiSeries: UInt16?
    public let apiVersion: UInt16?
    public let raw: [UInt8]

    public init(number: Int?, letters: String?, apiSeries: UInt16?, apiVersion: UInt16?, raw: [UInt8]) {
        self.number = number
        self.letters = letters
        self.apiSeries = apiSeries
        self.apiVersion = apiVersion
        self.raw = raw
    }

    /// Accepts ASCII revision letters ("AV"), or a little-endian integer of 1–4 bytes.
    public static func decode(version b: [UInt8], api: [UInt8]?) -> FirmwareInfo {
        var number: Int?
        var letters: String?
        let trimmed = b.firstIndex(of: 0).map { Array(b[..<$0]) } ?? b
        let text = String(decoding: trimmed, as: UTF8.self)
        if !trimmed.isEmpty, trimmed.allSatisfy({ (0x41...0x5A).contains($0) }), let n = ValueCodec.revisionNumber(text) {
            number = n
            letters = text
        } else if (1...4).contains(b.count) {
            var n: UInt32 = 0
            for (i, byte) in b.enumerated() { n |= UInt32(byte) << (8 * UInt32(i)) }
            if n > 0, n < 100_000 { number = Int(n); letters = ValueCodec.firmwareLetters(Int(n)) }
        }
        var series: UInt16?
        var version: UInt16?
        if let api, let w = LE.u32(api) {
            let s = ValueCodec.apiSeries(w)
            series = s.series
            version = s.version
        }
        return FirmwareInfo(number: number, letters: letters, apiSeries: series, apiVersion: version, raw: b)
    }

    /// Lorax generation (firmware ≥ "AB"); nil when the number is unknown.
    public var isLorax: Bool? { number.map(ValueCodec.isLorax(firmwareNumber:)) }

    /// "AV (api 3.1)" style text for Settings/Diagnostics.
    public var display: String {
        var s = letters ?? "unknown"
        if let apiSeries, let apiVersion { s += " (api \(apiSeries).\(apiVersion))" }
        return s
    }
}

/// Identity and capabilities read once after unlock.
public struct DeviceInfo: Sendable, Equatable, Codable {
    public var name: String?
    public var firmware: FirmwareInfo?
    public var chamber: ChamberType?
    public var serial: String?
    /// True when the chamber says Proxy, or (chamber unknown) slot 0's color is CBOR (a map byte 0xA0–0xBF).
    public var isProxy: Bool
    /// First byte of `/u/app/hc/0/colr`; 0xA0…0xBF means the device itself stores CBOR colours (R7).
    public var profileColorFirstByte: UInt8?

    public init(name: String? = nil, firmware: FirmwareInfo? = nil, chamber: ChamberType? = nil,
                serial: String? = nil, isProxy: Bool = false, profileColorFirstByte: UInt8? = nil) {
        self.profileColorFirstByte = profileColorFirstByte
        self.name = name
        self.firmware = firmware
        self.chamber = chamber
        self.serial = serial
        self.isProxy = isProxy
    }
}

extension DeviceInfo {
    /// What this device's identity says about Proxy lighting.
    public var lightingSignals: LightingSignals {
        LightingSignals(chamber: chamber?.raw, profileColorFirstByte: profileColorFirstByte, deviceName: name)
    }
}

/// One profile slot as shown in the UI (decoded; the raw bytes live in `DeviceBackup`).
public struct ProfileSlotSummary: Sendable, Equatable, Codable, Identifiable {
    public var id: Int { slot }
    public let slot: Int
    public var name: String
    public var tempC: Double?
    public var timeS: Double?
    public var colorRaw: [UInt8]

    public init(slot: Int, name: String, tempC: Double?, timeS: Double?, colorRaw: [UInt8] = []) {
        self.slot = slot
        self.name = name
        self.tempC = tempC
        self.timeS = timeS
        self.colorRaw = colorRaw
    }
}

/// Byte-exact snapshot of every profile slot field plus the user settings Terpy may later write
/// (§7.1 step 3). Taken before Terpy writes anything; restoring is M5's job (`SlotSync`).
public struct DeviceBackup: Sendable, Equatable, Codable {
    public static let formatVersion = 1

    public var version: Int = DeviceBackup.formatVersion
    /// The peripheral identifier the app knows the device by (CoreBluetooth UUID string).
    public let deviceID: String
    public let capturedAt: Date
    public let info: DeviceInfo
    /// path → exact bytes as the device returned them.
    public let values: [String: [UInt8]]
    /// Paths the device did not answer (path not found, timeout…), with the reason.
    public let missing: [String: String]
    /// Paths whose reply filled the whole read window — may be longer on the device.
    public let possiblyTruncated: [String]

    public init(deviceID: String, capturedAt: Date, info: DeviceInfo, values: [String: [UInt8]],
                missing: [String: String], possiblyTruncated: [String]) {
        self.deviceID = deviceID
        self.capturedAt = capturedAt
        self.info = info
        self.values = values
        self.missing = missing
        self.possiblyTruncated = possiblyTruncated
    }

    /// Profile fields captured per slot (all 9 `ProfileField`s; the device answers the ones it has).
    public static let slotFields: [ProfileField] = ProfileField.allCases

    /// User settings captured alongside the slots.
    public static let settingPaths: [String] = [
        Paths.activeProfile, Paths.deviceName, Paths.brightness, Paths.stealth, Paths.chargeLimit,
        Paths.lanternColor, Paths.lanternTime, Paths.lowBatteryWarning, Paths.boostOverride,
    ]

    /// Every path a backup tries to read, in order.
    public static var allPaths: [String] {
        var out: [String] = []
        for slot in 0..<Paths.slotCount { for f in slotFields { out.append(Paths.profile(slot, f)) } }
        return out + settingPaths
    }

    /// Slots with at least one captured field.
    public var capturedSlots: Int {
        (0..<Paths.slotCount).filter { s in Self.slotFields.contains { values[Paths.profile(s, $0)] != nil } }.count
    }

    public func encoded() throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(self)
    }

    public static func decode(_ data: Data) throws -> DeviceBackup {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return try d.decode(DeviceBackup.self, from: data)
    }
}

extension DeviceSession {

    /// Read window for backup values. Proxy CBOR colors can be long; a full window is flagged.
    public static let backupReadWindow: UInt16 = 128

    /// Name, firmware, chamber, serial. Each field is best-effort: a missing path leaves it nil.
    public func readDeviceInfo() async -> DeviceInfo {
        var info = DeviceInfo()
        if let b = try? await readShort(Paths.deviceName, maxLength: 32) {
            let n = ValueCodec.decodeName(b).trimmingCharacters(in: .whitespacesAndNewlines)
            info.name = n.isEmpty ? nil : n
        }
        if let v = try? await readShort(Paths.firmware, maxLength: 8) {
            let api = try? await readShort(Paths.firmwareAPI, maxLength: 4)
            info.firmware = FirmwareInfo.decode(version: v, api: api)
        }
        if let c = try? await readShort(Paths.chamber, maxLength: 1), let raw = c.first {
            info.chamber = ChamberType(raw: raw)
        }
        if let s = try? await readShort(Paths.serial, maxLength: 32) {
            let t = ValueCodec.decodeName(s)
            info.serial = t.isEmpty ? nil : t
        }
        // R7: the chamber code alone isn't trusted; the device's own colour format is read too.
        info.profileColorFirstByte = (try? await readShort(Paths.profile(0, .colr), maxLength: 4))?.first
        info.isProxy = LightingCapability.detect(info.lightingSignals).capability == .proxyCBOR
        return info
    }

    /// Decoded slots for the UI. Times use the learned unit, else float32 seconds (§6.6).
    public func readProfileSummaries() async throws -> [ProfileSlotSummary] {
        var out: [ProfileSlotSummary] = []
        for slot in 0..<Paths.slotCount {
            let name = ValueCodec.decodeName(try await readShort(Paths.profile(slot, .name), maxLength: 32))
            let temp = (try? await readShort(Paths.profile(slot, .temp), maxLength: 4)).flatMap { ValueCodec.profileTemp($0)?.value }
            let time = try? await readTimeS(Paths.profile(slot, .time))
            let colr = (try? await readShort(Paths.profile(slot, .colr), maxLength: Self.backupReadWindow)) ?? []
            out.append(ProfileSlotSummary(slot: slot, name: name.isEmpty ? "Profile \(slot + 1)" : name,
                                          tempC: temp, timeS: time ?? nil, colorRaw: colr))
        }
        return out
    }

    /// Active slot (`/p/app/hcs`, 0–3). Throws when the device reports a selection outside its
    /// four slots (its own "Temp" selection) or nothing at all: R16 stopped showing those as
    /// slot 4 / slot 1, which put a temperature on screen that the device was not going to heat.
    public func readActiveProfile() async throws -> Int {
        guard let raw = try await readShort(Paths.activeProfile, maxLength: 1).first else {
            throw TerpyError.protocolError(code: 22, context: "empty \(Paths.activeProfile)")
        }
        guard Int(raw) < Paths.slotCount else { throw TerpyError.outOfRange("device selection \(raw)") }
        return Int(raw)
    }

    /// Select the active slot. Refused while heating (the device ignores or rejects it mid-cycle).
    public func selectProfile(_ slot: Int) async throws {
        guard (0..<Paths.slotCount).contains(slot) else { throw TerpyError.outOfRange("slot \(slot)") }
        if let s = machine.lastDeviceState ?? machine.lastState, s.isHeating { throw TerpyError.interlock("stop the cycle to switch profiles") }
        beginSelect()
        defer { endSelect() }
        try await writeShort(Paths.activeProfile, [UInt8(slot)])
    }

    /// Byte-exact backup of all 4 slots and the user settings. Read-only; never throws for a missing path.
    public func readBackup(deviceID: String, info: DeviceInfo, capturedAt: Date = Date()) async throws -> DeviceBackup {
        guard isConnected else { throw TerpyError.notConnected }
        var values: [String: [UInt8]] = [:]
        var missing: [String: String] = [:]
        var truncated: [String] = []
        for path in DeviceBackup.allPaths {
            do {
                let b = try await readShort(path, maxLength: Self.backupReadWindow)
                values[path] = b
                if b.count >= Int(Self.backupReadWindow) { truncated.append(path) }
            } catch let e as TerpyError {
                if case .notConnected = e { throw e }
                if case .transport = e { throw e }
                missing[path] = "\(e)"
            }
        }
        return DeviceBackup(deviceID: deviceID, capturedAt: capturedAt, info: info, values: values,
                            missing: missing, possiblyTruncated: truncated)
    }
}
