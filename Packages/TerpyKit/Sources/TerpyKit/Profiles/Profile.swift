import Foundation

/// A Terpy library profile (§7.6). Unlimited in the library; up to `slotCount` live on the device.
///
/// Fields the device stores: name, temp, time, color, boost temp, boost time. Everything else
/// (ramp, lighting per phase, tags, notes, favorite, usage, dates) stays in Terpy; a profile that
/// carries any of those is "Terpy-enhanced" (`isTerpyEnhanced`).
public struct Profile: Sendable, Equatable, Codable, Identifiable {
    public var id: String
    public var name: String
    public var tempF: Double
    public var timeS: Double
    /// Raw device color bytes (Proxy: CBOR doc, first byte 0xA0–0xBF; legacy: 8 bytes). Empty = leave as is.
    public var colorBytes: [UInt8]
    /// Boost temperature delta (°F above the target) and boost time (s).
    public var boostTempF: Double
    public var boostTimeS: Double
    public var ramp: RampCurve?
    public var lightingPresetId: String?
    public var tags: [String]
    public var notes: String
    public var favorite: Bool
    public var usageCount: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: String = UUID().uuidString, name: String, tempF: Double, timeS: Double,
                colorBytes: [UInt8] = [], boostTempF: Double = 0, boostTimeS: Double = 0,
                ramp: RampCurve? = nil, lightingPresetId: String? = nil, tags: [String] = [],
                notes: String = "", favorite: Bool = false, usageCount: Int = 0,
                createdAt: Date = Date(timeIntervalSince1970: 0), updatedAt: Date? = nil) {
        self.id = id
        self.name = name
        self.tempF = tempF
        self.timeS = timeS
        self.colorBytes = colorBytes
        self.boostTempF = boostTempF
        self.boostTimeS = boostTimeS
        self.ramp = ramp
        self.lightingPresetId = lightingPresetId
        self.tags = tags
        self.notes = notes
        self.favorite = favorite
        self.usageCount = usageCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    /// True when the profile has data the device cannot store (shows the "Terpy-enhanced" badge).
    public var isTerpyEnhanced: Bool { ramp != nil || lightingPresetId != nil }

    /// The values a device slot would hold for this profile (no clamping — validate first).
    public var slotValues: SlotValues {
        SlotValues(name: name, tempF: tempF, timeS: timeS, colorBytes: colorBytes,
                   boostTempF: boostTempF, boostTimeS: boostTimeS)
    }

    /// A copy with a new id and a "copy" name, usage reset (library "duplicate").
    public func duplicated(newId: String = UUID().uuidString, at date: Date) -> Profile {
        var p = self
        p.id = newId
        p.name = name + " copy"
        p.usageCount = 0
        p.favorite = false
        p.createdAt = date
        p.updatedAt = date
        return p
    }

    /// Record one use of the profile.
    public mutating func recordUse(at date: Date) {
        usageCount += 1
        updatedAt = date
    }
}

/// Name handling for device slots: write ≤ 16 UTF-8 bytes, read up to 32 (§7.6).
public enum ProfileName {
    /// Cleans a name for the device: trims whitespace, drops control characters, and truncates on a
    /// character boundary so the UTF-8 form fits `maxBytes`. Never splits a multi-byte character.
    public static func sanitizedForWrite(_ raw: String, maxBytes: Int = 16) -> String {
        let cleaned = String(String.UnicodeScalarView(raw.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        })).trimmingCharacters(in: .whitespacesAndNewlines)
        var out = ""
        var bytes = 0
        for ch in cleaned {
            let n = String(ch).utf8.count
            if bytes + n > maxBytes { break }
            out.append(ch)
            bytes += n
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    /// Decodes a name read from the device: up to `maxBytes`, stops at the first NUL, lossy UTF-8.
    public static func decodeRead(_ bytes: [UInt8], maxBytes: Int = 32) -> String {
        let capped = bytes.prefix(maxBytes)
        let upToNul = capped.prefix { $0 != 0 }
        return String(decoding: upToNul, as: UTF8.self)
    }

    /// UTF-8 byte count, which is what the device limits (the UI's character counter).
    public static func byteCount(_ s: String) -> Int { s.utf8.count }
}
