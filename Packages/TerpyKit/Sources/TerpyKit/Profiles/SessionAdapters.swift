import Foundation

// M5 integration: the device adapters for slot sync (`SlotIO`) and ramps (`RampSink`) over M1's
// `DeviceSession`. Everything M5 hands in is °F / seconds; these convert to the device's detected
// formats (°C f32 or i10, the learned time unit) and still go through the session's safety policy.

extension SlotField {
    /// M1's protocol field for this slot field (`/u/app/hc/N/<key>`).
    public var protocolField: ProfileField {
        switch self {
        case .name: return .name
        case .temp: return .temp
        case .time: return .time
        case .color: return .colr
        case .boostTemp: return .btmp
        case .boostTime: return .btim
        }
    }

    /// Bytes to ask for when reading this field back.
    var readLength: UInt16 {
        switch self {
        case .name: return 32
        case .color: return DeviceSession.backupReadWindow
        default: return 4
        }
    }

    /// Variable-length values are written with the truncate flag (§6.4).
    var writeFlags: WriteFlags? {
        switch self {
        case .name, .color: return .truncate
        default: return nil
        }
    }
}

extension ProfileLimits {
    /// The limits M5 clamps against, from M1's session policy plus the user's warn limit (M4/M8).
    /// - Parameter neverExceedF: the owner's never-exceed cap (Settings, ≤ 590 °F, M8); lowers the
    ///   maximum every profile, preset and ramp is clamped to. Never raises it above the device limit.
    public static func device(policy: SafetyPolicy = SafetyPolicy(), warnTempF: Double,
                              neverExceedF: Double? = nil) -> ProfileLimits {
        let deviceMax = policy.limits.maxF
        let cap = neverExceedF.flatMap { $0.isFinite ? $0 : nil } ?? deviceMax
        let maxF = Swift.max(policy.limits.minF, Swift.min(deviceMax, cap))
        let warnF = warnTempF.isFinite ? Swift.min(warnTempF, maxF) : maxF
        return ProfileLimits(minTempF: policy.limits.minF, maxTempF: maxF, warnTempF: warnF,
                      minTimeS: policy.minTimeS, maxTimeS: policy.maxTimeS,
                      maxBoostTempF: policy.maxBoostDeltaF, maxBoostTimeS: policy.maxBoostTimeS)
    }
}

/// Decoding of raw slot bytes into M5's logical values (shared by read-back, snapshots and backups).
public enum SlotDecoding {
    public static func tempF(_ b: [UInt8]) -> Double? {
        ValueCodec.profileTemp(b).map { M5Units.cToF($0.value) }
    }

    /// Boost temperature delta (°F). An all-zero value is 0 in any format.
    public static func boostTempF(_ b: [UInt8]) -> Double? {
        if LE.u32(b) == 0 { return 0 }
        return ValueCodec.dual(b, scale: 10, plausible: 0...60).map { $0.value * 9 / 5 }
    }

    public static func seconds(_ b: [UInt8], unit: TimeUnit?) -> Double? {
        if LE.u32(b) == 0 { return 0 }
        return unit?.decode(b)
    }

    /// Decodes a slot from raw field bytes. Nil if the temperature can't be decoded (the diff
    /// would be meaningless). A time in an unknown unit decodes as 0, which the planner then
    /// treats as "changed" — and the write of that field fails safely (the unit isn't proven).
    public static func values(_ raw: [SlotField: [UInt8]], unit: TimeUnit?, slot: Int) -> SlotValues? {
        guard let t = raw[.temp].flatMap(tempF) else { return nil }
        let rawName = raw[.name].map { ProfileName.decodeRead($0) } ?? ""
        return SlotValues(name: rawName.isEmpty ? "Profile \(slot + 1)" : rawName,
                          tempF: t,
                          timeS: raw[.time].flatMap { seconds($0, unit: unit) } ?? 0,
                          colorBytes: raw[.color] ?? [],
                          boostTempF: raw[.boostTemp].flatMap(boostTempF) ?? 0,
                          boostTimeS: raw[.boostTime].flatMap { seconds($0, unit: unit) } ?? 0)
    }

    /// Slot snapshots from M3's first-connect byte-exact backup (for "restore originals").
    public static func snapshots(from backup: DeviceBackup, unit: TimeUnit?) -> [SlotSnapshot] {
        (0..<Paths.slotCount).compactMap { slot in
            var raw: [SlotField: [UInt8]] = [:]
            for f in SlotField.allCases {
                if let b = backup.values[Paths.profile(slot, f.protocolField)] { raw[f] = b }
            }
            guard let v = values(raw, unit: unit, slot: slot) else { return nil }
            return SlotSnapshot(slot: slot, values: v, raw: raw, capturedAt: backup.capturedAt)
        }
    }
}

/// `SlotIO` over a live `DeviceSession` (M5-core integration item 1).
///
/// - Temps: °F → °C, encoded in the format the slot already uses (f32 or i10).
/// - Times: the session's proven time unit only; an unproven unit throws, so the executor stops
///   with `writeFailed` before anything after it is written (§6.6).
/// - Name: sanitized to ≤ 16 UTF-8 bytes, written with the truncate flag. Color: bytes + truncate.
/// - `.raw` steps go byte-for-byte (byte-exact restore).
/// - Refuses every write while the device reports a heating state (§6.9 interlock, re-checked here).
public struct SessionSlotIO: SlotIO {
    public let session: DeviceSession

    public init(session: DeviceSession) { self.session = session }

    public func write(_ step: SlotWriteStep) async throws {
        guard (0..<Paths.slotCount).contains(step.slot) else { throw TerpyError.outOfRange("slot \(step.slot)") }
        let machine = await session.machine
        if let s = machine.lastDeviceState ?? machine.lastState, s.isHeating {
            throw TerpyError.interlock("stop the cycle before writing a profile slot")
        }
        let path = Paths.profile(step.slot, step.field.protocolField)
        let bytes = try await encode(step, path: path)
        try await session.writeShort(path, bytes, flags: step.field.writeFlags)
    }

    public func readBack(slot: Int, field: SlotField, raw: Bool) async throws -> SlotFieldValue {
        let path = Paths.profile(slot, field.protocolField)
        let b = try await session.readShort(path, maxLength: field.readLength)
        if raw { return .bytes(b) }
        switch field {
        case .name: return .text(ProfileName.decodeRead(b))
        case .color: return .bytes(b)
        case .temp:
            guard let f = SlotDecoding.tempF(b) else { throw TerpyError.protocolError(code: 22, context: "decode \(path)") }
            return .tempF(f)
        case .boostTemp:
            guard let f = SlotDecoding.boostTempF(b) else { throw TerpyError.protocolError(code: 22, context: "decode \(path)") }
            return .tempDeltaF(f)
        case .time, .boostTime:
            guard let unit = await session.formats.timeUnit else { throw TerpyError.unsafeWrite("time unit for this device isn't proven yet") }
            guard let s = SlotDecoding.seconds(b, unit: unit) else { throw TerpyError.protocolError(code: 22, context: "decode \(path)") }
            return .seconds(s)
        }
    }

    /// R16: the device heats what it latched at its last select, so a finished slot write (or a
    /// rollback) re-selects the slot when it is the active one. Never switches slots.
    public func finish(slot: Int) async {
        await session.reselectIfActive(slot: slot)
    }

    /// Reads one slot as a snapshot (decoded values + raw bytes per field).
    public func snapshot(slot: Int, at date: Date = Date()) async throws -> SlotSnapshot {
        var raw: [SlotField: [UInt8]] = [:]
        for f in SlotField.allCases {
            if let b = try? await session.readShort(Paths.profile(slot, f.protocolField), maxLength: f.readLength) { raw[f] = b }
        }
        let unit = await session.formats.timeUnit
        guard let v = SlotDecoding.values(raw, unit: unit, slot: slot) else {
            throw TerpyError.protocolError(code: 22, context: "slot \(slot + 1) temperature unreadable")
        }
        return SlotSnapshot(slot: slot, values: v, raw: raw, capturedAt: date)
    }

    /// All slots, in order. Throws if any slot can't be read (no partial diffs).
    public func snapshots(at date: Date = Date()) async throws -> [SlotSnapshot] {
        var out: [SlotSnapshot] = []
        for slot in 0..<Paths.slotCount { out.append(try await snapshot(slot: slot, at: date)) }
        return out
    }

    func encode(_ step: SlotWriteStep, path: String) async throws -> [UInt8] {
        switch step.value {
        case .raw(let b):
            return b
        case .logical(let v):
            switch (step.field, v) {
            case (.temp, .tempF(let f)):
                guard f.isFinite else { throw TerpyError.outOfRange("temperature") }
                let format = try await detectedTempFormat(path: path)
                guard let b = ValueCodec.encodeTemp(celsius: M5Units.fToC(f), format: format) else { throw TerpyError.outOfRange("temperature") }
                return b
            case (.boostTemp, .tempDeltaF(let d)):
                guard d.isFinite, d >= 0 else { throw TerpyError.outOfRange("boost temperature") }
                let format = try await detectedBoostFormat(path: path, slot: step.slot)
                guard let b = ValueCodec.encodeTemp(celsius: M5Units.deltaFToC(d), format: format) else { throw TerpyError.outOfRange("boost temperature") }
                return b
            case (.time, .seconds(let s)), (.boostTime, .seconds(let s)):
                guard let unit = await session.formats.timeUnit else {
                    throw TerpyError.unsafeWrite("time unit for this device isn't proven yet")
                }
                guard let b = unit.encode(seconds: s) else { throw TerpyError.outOfRange("time") }
                return b
            case (.name, .text(let name)):
                let clean = ProfileName.sanitizedForWrite(name)
                guard !clean.isEmpty else { throw TerpyError.outOfRange("empty name") }
                return Array(clean.utf8)
            case (.color, .bytes(let b)):
                guard !b.isEmpty else { throw TerpyError.outOfRange("empty color") }
                return b
            default:
                throw TerpyError.outOfRange("\(step.field.rawValue) value of the wrong kind")
            }
        }
    }

    private func detectedTempFormat(path: String) async throws -> NumberFormat {
        if let cur = try? await session.readShort(path, maxLength: 4), let d = ValueCodec.profileTemp(cur) { return d.format }
        let cache = await session.formats.numberFormats
        return cache[path] ?? cache[Paths.temp] ?? .f32
    }

    /// Boost temp format: the current value's format; an all-zero value is ambiguous, so fall back
    /// to the slot's temperature format (same firmware family), then float32.
    private func detectedBoostFormat(path: String, slot: Int) async throws -> NumberFormat {
        if let cur = try? await session.readShort(path, maxLength: 4), LE.u32(cur) != 0,
           let d = ValueCodec.dual(cur, scale: 10, plausible: 0...60) { return d.format }
        return try await detectedTempFormat(path: Paths.profile(slot, .temp))
    }
}

/// A `RampSink` that can also read what the device did (heater command, boost-offset read-back).
public protocol RampReadbackSink: RampSink {
    /// `/p/app/htr/tcmd` in °F (nil if unreadable).
    func readHeaterCommandF() async -> Double?
    /// `/p/app/tmpo` in °F delta (nil if unreadable).
    func readBoostOffsetF() async -> Double?
}

/// `RampSink` over a live `DeviceSession` (M5-core integration item 4). No flash writes:
/// live target `/p/app/thc/temp`, boost offset `/p/app/tmpo`, boost `/p/app/mc` ← 9 (warn-capped).
/// Every value is clamped again here, on top of the engine's own clamp and the session policy.
public struct SessionRampSink: RampReadbackSink {
    public let session: DeviceSession
    public let limits: ProfileLimits
    /// Optional hook run instead of `session.boost(warnLimitF:)` (the app routes boosts through its
    /// store so the recorder counts them). Must throw if the boost wasn't sent.
    public let boostHook: (@Sendable () async throws -> Void)?

    public init(session: DeviceSession, limits: ProfileLimits, boostHook: (@Sendable () async throws -> Void)? = nil) {
        self.session = session
        self.limits = limits
        self.boostHook = boostHook
    }

    public func writeLiveTarget(_ tempF: Double) async throws {
        guard tempF.isFinite else { throw TerpyError.outOfRange("ramp target") }
        try await session.setLiveTarget(fahrenheit: RampSafety.clamp(tempF, limits: limits))
    }

    public func writeBoostOffset(_ deltaF: Double) async throws {
        guard deltaF.isFinite else { throw TerpyError.outOfRange("boost offset") }
        let cap = min(session.policy.maxOverrideDeltaF, RampGovernorMemory.defaultBoostCapDownF)
        let d = min(max(deltaF, -cap), cap)
        // R16: in the device's own number format (a Proxy stores int32 tenths, not float32).
        try await session.writeTempOffset(deltaF: d)
    }

    public func requestBoost() async throws {
        if let boostHook { try await boostHook(); return }
        try await session.boost(warnLimitF: limits.warnTempF)
    }

    public func readHeaterCommandF() async -> Double? {
        guard let b = try? await session.readShort(Paths.heaterCommand, maxLength: 4),
              let d = ValueCodec.profileTemp(b) ?? ValueCodec.chamberTemp(b) else { return nil }
        return M5Units.cToF(d.value)
    }

    public func readBoostOffsetF() async -> Double? {
        guard let b = try? await session.readShort(Paths.boostOverride, maxLength: 4),
              let f = LE.f32(b), f.isFinite else { return nil }
        return Double(f) * 9 / 5
    }
}
