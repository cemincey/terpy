import Foundation
import TerpyKit

/// What Settings → Device shows, read from the connected device (§7.10). A nil field means the
/// device didn't answer that path, and the row is hidden (unsupported rows are hidden, not disabled).
struct DeviceSettingsReadout: Equatable {
    var chargeLimitPercent: Double?
    var lowBatteryPercent: Double?
    var stealth: Bool?
    var deviceName: String?
    var odometer = OdometerReading()
    /// device − phone, seconds; nil when the clock path didn't answer.
    var clockDriftS: Double?
    /// nil = the fault log path didn't answer.
    var faults: [FaultLogEntry]?
    var readAt = Date()

    var hasOdometer: Bool { odometer.lifetimeDabs != nil || odometer.lifetimeHeatSeconds != nil }
    var hasTrip: Bool { odometer.tripDabs != nil || odometer.tripHeatSeconds != nil }
}

/// A write the device accepted but didn't read back as written.
struct DeviceWriteVerifyError: LocalizedError {
    var path: String
    var errorDescription: String? { "The device didn't keep the new value for \(path). Nothing else changed; try again." }
}

/// Settings, care and Advanced actions on the device (M8). Every write goes through
/// `DeviceSession.writeShort` (the §12.1 floor) and is read back before it counts.
extension DeviceStore {
    /// The session settings may use: only while fully connected.
    var settingsSession: DeviceSession? { link.isConnected ? session : nil }

    /// The claimed device's ID (nil in Demo).
    var claimedDeviceID: UUID? {
        if case .device(let id) = source { return id }
        return nil
    }

    var hasFirstConnectBackup: Bool { originalBackupURL() != nil }

    /// The first-connect backup to restore from: this device's own; else one whose serial
    /// matches; else the only first-connect backup on the phone (e.g. restored from a backup file
    /// after a reinstall, when iOS gave the device a new identifier).
    func originalBackupURL() -> URL? {
        guard let id = claimedDeviceID else { return nil }
        if let own = BackupStore.firstConnectBackup(for: id) { return own }
        let candidates = BackupStore.allBackups().filter { $0.lastPathComponent.hasPrefix("first-connect-") }
        if let serial = info?.serial {
            for url in candidates {
                if let d = try? Data(contentsOf: url), let b = try? DeviceBackup.decode(d), b.info.serial == serial { return url }
            }
        }
        let folders = Set(candidates.map { $0.deletingLastPathComponent().path })
        return folders.count == 1 ? candidates.first : nil
    }

    // MARK: Reading

    func readDeviceSettings() async -> DeviceSettingsReadout? {
        guard let s = settingsSession else { return nil }
        if isDemo { await seedDemoSettings(s) }
        var r = DeviceSettingsReadout()
        func read(_ path: String, _ max: UInt16 = 16) async -> [UInt8]? { try? await s.readShort(path, maxLength: max) }

        if let b = await read(Paths.chargeLimit), let d = ChargeLimitSetting.decode(b) { r.chargeLimitPercent = d.percent }
        if let b = await read(Paths.lowBatteryWarning), let d = LowBatteryWarningSetting.decode(b) { r.lowBatteryPercent = d.percent }
        if let b = await read(Paths.stealth), let v = b.first { r.stealth = v != 0 }
        if let b = await read(Paths.deviceName, 32) {
            let name = String(decoding: b.prefix { $0 != 0 }, as: UTF8.self)
            r.deviceName = name.isEmpty ? nil : name
        }
        r.odometer = OdometerReading(
            lifetimeDabs: await read(Paths.dabs).flatMap(OdometerReading.decodeCounter),
            lifetimeHeatSeconds: await read(Paths.totalHeatTime).flatMap(OdometerReading.decodeCounter),
            tripDabs: await read(Paths.tripDabs).flatMap(OdometerReading.decodeCounter),
            tripHeatSeconds: await read(Paths.tripTime).flatMap(OdometerReading.decodeCounter))
        if let b = await read(Paths.clock), let dev = LE.u32(b) {
            r.clockDriftS = Double(dev) - Date().timeIntervalSince1970.rounded(.down)
        }
        // Fault log: one packed read of `entr` ([epoch u32][code u8]…). The begn/end/sel cursor
        // protocol is not modelled yet [UNCONFIRMED] — see docs/PROTOCOL_NOTES.md.
        if let b = await read(Paths.faultEntry, 64) {
            r.faults = FaultLogDecoder.recent(FaultLogDecoder.decodeEntries(b))
        }
        return r
    }

    /// Demo: the virtual Proxy doesn't model every settings path, so give it plausible values once
    /// (written through the normal guarded path, into the mock only).
    private func seedDemoSettings(_ s: DeviceSession) async {
        guard (try? await s.readShort(Paths.lowBatteryWarning, maxLength: 4)) == nil else { return }
        try? await s.writeShort(Paths.lowBatteryWarning, LE.f32(15))
        try? await s.writeShort(Paths.dabs, LE.u32(1_284))
        try? await s.writeShort(Paths.totalHeatTime, LE.u32(61_920))
        try? await s.writeShort(Paths.tripDabs, LE.u32(37))
        try? await s.writeShort(Paths.tripTime, LE.u32(1_810))
        let skewed = UInt32(Date().timeIntervalSince1970 - 190)
        try? await s.writeShort(Paths.clock, LE.u32(skewed))
        let now = UInt32(Date().timeIntervalSince1970)
        let faults: [(UInt32, UInt8)] = [(now - 86_400 * 3, 1), (now - 3_600 * 5, 9)]
        var packed: [UInt8] = []
        for f in faults { packed += LE.u32(f.0) + [f.1] }
        try? await s.writeShort(Paths.faultEntry, packed)
    }

    // MARK: Verified writes

    /// Write, read back, check the rule. Throws a plain-language error.
    func applySetting(_ w: DeviceSettingWrite) async throws {
        guard let s = settingsSession else { throw TerpyError.notConnected }
        try await s.writeShort(w.path, w.bytes, flags: w.flags.isEmpty ? nil : w.flags)
        var back = try await s.readShort(w.path, maxLength: 64)
        if w.path == Paths.deviceName { back = Array(back.prefix { $0 != 0 }) }
        guard w.accepts(readBack: back) else {
            throw DeviceWriteVerifyError(path: w.path)
        }
    }

    func setChargeLimit(_ v: ChargeLimitSetting) async throws { try await applySetting(v.write) }
    func setLowBatteryWarning(_ v: LowBatteryWarningSetting) async throws { try await applySetting(v.write) }

    func setDeviceStealth(_ on: Bool) async throws {
        try await applySetting(DeviceSettingWrite(path: Paths.stealth, bytes: [on ? 1 : 0], verify: .exactBytes))
    }

    /// Rename on the device (`/u/sys/name`, ≤ 16 bytes, exact read-back). Returns the saved name.
    @discardableResult
    func renameOnDevice(_ raw: String) async throws -> String {
        let (name, write) = try DeviceNameRule.write(for: raw)
        try await applySetting(write)
        return name
    }

    func resetTripCounter() async throws {
        for w in OdometerReading.tripResetWrites { try await applySetting(w) }
    }

    /// Clock sync (§7.10): writes the phone time when the device is off by ≥ 60 s.
    /// Returns a line for the UI, or nil when nothing was needed.
    @discardableResult
    func syncClockIfNeeded(force: Bool = false) async throws -> String? {
        guard let s = settingsSession else { throw TerpyError.notConnected }
        let bytes = try? await s.readShort(Paths.clock, maxLength: 4)
        if bytes == nil && !force { return nil }   // path not supported: stay quiet
        let decision = try ClockSyncPolicy().decide(deviceBytes: bytes, phoneNow: Date())
        switch decision {
        case .inSync(let drift):
            if force { try await applySetting(try ClockSyncPolicy.write(for: Date())); return "Clock set (was \(Int(drift)) s off)." }
            return nil
        case .sync(let drift, let write):
            try await applySetting(write)
            return drift.map { "Clock synced (was \(Int(abs($0))) s \($0 < 0 ? "behind" : "ahead"))." } ?? "Clock set."
        }
    }

    // MARK: Power and link

    /// Sleep (1), power off (0) or battery-LED sweep (5), each behind a confirm in the UI.
    func sendPowerCommand(_ cmd: ModeCommand) async throws {
        guard [.sleep, .powerOff, .batterySweep].contains(cmd) else {
            throw TerpyError.unsafeWrite("only sleep, power off and battery sweep are available here")
        }
        guard let s = settingsSession else { throw TerpyError.notConnected }
        if cmd == .batterySweep && phase.isRunning { throw TerpyError.unsafeWrite("wait until the cycle ends") }
        try await s.send(cmd)
    }

    /// Forget all pairings on the device (`/p/app/bt/delb` ← 1). The link drops afterwards; the
    /// owner re-pairs from Settings → Device → Claim (and iOS Bluetooth settings).
    func forgetDevicePairings() async throws {
        guard let s = settingsSession else { throw TerpyError.notConnected }
        try await s.writeShort(Paths.deleteBonds, [1])
    }

    /// Restore the four slots from the first-connect backup, byte-exact, verified (§7.10).
    /// Takes a fresh "before-restore" backup first. Refuses during a cycle or with a hot chamber.
    func restoreOriginalProfiles() async throws -> String {
        guard let s = settingsSession, let id = claimedDeviceID else { throw TerpyError.notConnected }
        guard !phase.isRunning else { throw TerpyError.unsafeWrite("wait until the cycle ends") }
        // N1 S7: the same interlock as slot sync, from the session's own readings; an unknown
        // temperature blocks the write (the old `heaterF <= 480` read "unknown" as 0 °F).
        let machine = await s.machine
        try Interlocks.checkSlotRestore(state: machine.lastDeviceState ?? machine.lastState, lastTempC: machine.lastTempC)
        guard let url = originalBackupURL() else {
            throw TerpyError.unsafeWrite("no first-connect backup on this phone for this device")
        }
        let original = try DeviceBackup.decode(Data(contentsOf: url))
        if let info {
            let before = try await s.readBackup(deviceID: id.uuidString, info: info)
            let stamp = ISO8601DateFormatter().string(from: before.capturedAt).replacingOccurrences(of: ":", with: "-")
            let dir = BackupStore.folder(for: id)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try before.encoded().write(to: dir.appendingPathComponent("before-restore-\(stamp).json"), options: .atomic)
        }
        var written = 0, unchanged = 0
        var failed: [String] = []
        let fields: [ProfileField] = [.name, .temp, .time, .colr, .btmp, .btim, .intn]
        for slot in 0..<Paths.slotCount {
            for f in fields {
                let path = Paths.profile(slot, f)
                guard let want = original.values[path], !original.possiblyTruncated.contains(path) else { continue }
                let now = try? await s.readShort(path, maxLength: 64)
                if now == want { unchanged += 1; continue }
                do {
                    try await s.writeShort(path, want, flags: .truncate)
                    let back = try await s.readShort(path, maxLength: 64)
                    if back == want { written += 1 } else { failed.append("slot \(slot + 1) \(f.rawValue)") }
                } catch {
                    failed.append("slot \(slot + 1) \(f.rawValue): \((error as? TerpyError)?.userMessage ?? error.localizedDescription)")
                }
            }
        }
        var line = "Restored \(written) value\(written == 1 ? "" : "s"), \(unchanged) already matched."
        if !failed.isEmpty { line += " Not restored: " + failed.joined(separator: "; ") + "." }
        await reloadSlots()   // re-read the slots on the live link (N1 S2: no reconnect while connected)
        return line
    }

    // MARK: Advanced console

    func advancedRead(_ path: String, maxLength: UInt16 = 64) async throws -> [UInt8] {
        try AdvancedConsolePolicy.checkRead(path)
        guard let s = settingsSession else { throw TerpyError.notConnected }
        return try await s.readShort(path, maxLength: maxLength)
    }

    /// Allowlisted write + read-back. Returns the read-back bytes.
    func advancedWrite(_ path: String, value: [UInt8]) async throws -> [UInt8] {
        try AdvancedConsolePolicy.checkWrite(path: path, value: value, timeUnit: timeUnit)
        guard let s = settingsSession else { throw TerpyError.notConnected }
        try await s.writeShort(path, value)
        return try await s.readShort(path, maxLength: 64)
    }

    /// Raw frame (the UI only calls this while Unsafe writes is unlocked this launch).
    func advancedRawFrame(opcode: UInt8, payload: [UInt8]) async throws -> [UInt8] {
        let op = try AdvancedConsolePolicy.checkRaw(opcode: opcode, payload: payload, timeUnit: timeUnit)
        guard let s = settingsSession else { throw TerpyError.notConnected }
        return try await s.request(op, payload, context: "console \(op)")
    }
}
