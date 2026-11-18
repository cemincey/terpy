import Foundation

// N1 B10: the app backup must round-trip the first-connect device backup byte-exact. Format-1
// app backups carried only slot values; format 2 embeds the whole `DeviceBackup`.

extension DeviceSlotBackup {
    /// A first-connect `DeviceBackup` as an app-backup entry; keeps the exact copy in `device`.
    public static func firstConnect(_ b: DeviceBackup) -> DeviceSlotBackup {
        var slots: [SlotSnapshot] = []
        for slot in 0..<Paths.slotCount {
            var raw: [SlotField: [UInt8]] = [:]
            for f in SlotField.allCases {
                if let bytes = b.values["/u/app/hc/\(slot)/\(f.deviceKey)"] { raw[f] = bytes }
            }
            guard !raw.isEmpty else { continue }
            let name = raw[.name].map { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } ?? "Slot \(slot + 1)"
            let tempF = raw[.temp].flatMap { ValueCodec.profileTemp($0) }.map { Temperature.cToF($0.value) } ?? 0
            slots.append(SlotSnapshot(slot: slot, values: SlotValues(name: name, tempF: tempF, timeS: 0, colorBytes: raw[.color] ?? []),
                                      raw: raw, capturedAt: b.capturedAt))
        }
        let id = "first-connect-\(b.deviceID)-\(Int(b.capturedAt.timeIntervalSince1970))"
        return DeviceSlotBackup(id: id, deviceID: b.deviceID, deviceName: b.info.name, kind: .firstConnect,
                                capturedAt: b.capturedAt, slots: slots, device: b)
    }

    /// The device backup to write back to disk: the exact copy when the entry has one (format 2+);
    /// otherwise rebuilt from the slot values, with every value that filled the read window flagged
    /// `possiblyTruncated`, so "Restore originals" never writes a cut-off colour blob.
    public var deviceBackup: DeviceBackup {
        if let device { return device }
        var values: [String: [UInt8]] = [:]
        for snap in slots {
            for (f, bytes) in snap.raw { values["/u/app/hc/\(snap.slot)/\(f.deviceKey)"] = bytes }
        }
        let truncated = values.filter { $0.value.count >= Int(DeviceSession.backupReadWindow) }.map(\.key).sorted()
        return DeviceBackup(deviceID: deviceID, capturedAt: capturedAt, info: DeviceInfo(name: deviceName),
                            values: values, missing: [:], possiblyTruncated: truncated)
    }
}
