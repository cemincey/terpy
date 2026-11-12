// LightingIO.swift — routes planned `LightingWrite`s through `DeviceSession` (M6 integration).
// Every write goes through the guarded `writeShort` (safety policy, serialized queue), with the
// truncate flag taken from the plan, a size check against the device limits, and a byte-exact
// read-back on the paths the device lets us read. Nothing here touches heat (§12.1).
import Foundation

public enum LightingIOError: Error, Equatable, Sendable {
    /// The encoded value doesn't fit one WriteShort payload for this device.
    case tooLarge(path: String, payloadBytes: Int, limit: Int)
    /// The device answered OK but reads back different bytes.
    case readBackMismatch(path: String, wrote: [UInt8], read: [UInt8])

    public var userMessage: String {
        switch self {
        case .tooLarge(_, let n, let limit):
            "That lighting is too big for this device (\(n) of \(limit) bytes). Try fewer colors or a simpler mood."
        case .readBackMismatch(let path, _, _):
            "The device didn't keep the new \(LightingIO.label(for: path)) value."
        }
    }
}

/// What happened to one write.
public struct LightingWriteResult: Equatable, Sendable {
    public enum Verification: Equatable, Sendable {
        /// Read back byte-exact.
        case matched
        /// The path can't be read back (write-only on this device); the write was acknowledged.
        case unreadable
        /// Not checked by design (live preview).
        case skipped
    }
    public var path: String
    public var verification: Verification
}

public enum LightingIO {
    /// WriteShort payload overhead: offset u16 + flags u8 + path + NUL.
    public static func payloadSize(_ w: LightingWrite) -> Int { 2 + 1 + w.path.utf8.count + 1 + w.value.count }

    /// Paths whose read-back must match byte-exact (a mismatch throws).
    public static func mustVerify(_ path: String) -> Bool {
        if path == LightingPaths.brightness || path == LightingPaths.stealth || path == LightingPaths.lanternCommand { return true }
        return (0...3).contains { LightingPaths.profileColor(slot: $0) == path }
    }

    /// Paths we try to read back but accept as unreadable if the device refuses (write-only in the table).
    public static func tryVerify(_ path: String) -> Bool {
        path == LightingPaths.lanternColor || path == LightingPaths.lanternTime
    }

    public static func flags(for w: LightingWrite) -> WriteFlags { w.truncate ? .truncate : [] }

    /// One ATT attribute value is at most 512 bytes, so a frame (3-byte header + payload) never exceeds that.
    public static let attributeLimit = 512
    /// Used when the device's LIMITS reply is unknown (MinceWare reads with 240).
    public static let fallbackMaxPayload = 240

    /// Value bytes that fit one WriteShort for `path`: min(device maxPayload, ATT limit) minus the
    /// 3-byte frame header and the WriteShort overhead. Conservative on purpose: whether the device's
    /// maxPayload counts the header is [UNCONFIRMED].
    public static func chunkCapacity(path: String, limits: DeviceLimits?) -> Int {
        let device = limits.map { Int($0.maxPayload) }.flatMap { $0 > 0 ? $0 : nil } ?? fallbackMaxPayload
        return min(device, attributeLimit) - 3 - (2 + 1 + path.utf8.count + 1)
    }

    public struct Chunk: Equatable, Sendable {
        public var offset: UInt16
        public var flags: WriteFlags
        public var value: [UInt8]
    }

    /// Splits a write into offset WriteShorts. The truncate flag rides on the first chunk only (it
    /// resets the value; later chunks extend it), which is right whether the device truncates before
    /// or after the write. Large values (Proxy particle moods, ~600 B) need this; [UNCONFIRMED] on device.
    public static func chunks(_ w: LightingWrite, limits: DeviceLimits?) throws -> [Chunk] {
        let cap = chunkCapacity(path: w.path, limits: limits)
        let bytes = [UInt8](w.value)
        guard cap > 0, bytes.count <= Int(UInt16.max) else {
            throw LightingIOError.tooLarge(path: w.path, payloadBytes: payloadSize(w), limit: max(cap, 0))
        }
        guard bytes.count > cap else { return [Chunk(offset: 0, flags: flags(for: w), value: bytes)] }
        return stride(from: 0, to: bytes.count, by: cap).map { start in
            Chunk(offset: UInt16(start), flags: start == 0 ? flags(for: w) : [],
                  value: Array(bytes[start..<min(start + cap, bytes.count)]))
        }
    }

    static func label(for path: String) -> String {
        switch path {
        case LightingPaths.brightness: "brightness"
        case LightingPaths.stealth: "stealth"
        case LightingPaths.lanternCommand: "lantern"
        case LightingPaths.lanternColor: "lantern color"
        case LightingPaths.lanternTime: "lantern timer"
        case LightingPaths.previewColor: "preview"
        default: "profile color"
        }
    }

    /// Lighting writes may only target lighting paths (belt and braces on top of `SafetyPolicy`).
    public static func isLightingPath(_ path: String) -> Bool {
        [LightingPaths.lanternCommand, LightingPaths.lanternColor, LightingPaths.lanternTime,
         LightingPaths.brightness, LightingPaths.stealth, LightingPaths.previewColor].contains(path)
            || (0...3).contains { LightingPaths.profileColor(slot: $0) == path }
    }
}

extension DeviceSession {
    /// Applies planned lighting writes in order. Stops at the first failure (throws).
    @discardableResult
    public func applyLighting(_ writes: [LightingWrite], verify: Bool = true) async throws -> [LightingWriteResult] {
        var out: [LightingWriteResult] = []
        for w in writes {
            guard LightingIO.isLightingPath(w.path) else {
                throw TerpyError.unsafeWrite("\(w.path) is not a lighting path")
            }
            let bytes = [UInt8](w.value)
            let chunks = try LightingIO.chunks(w, limits: limits)
            if chunks.count == 1 {
                try await writeShort(w.path, bytes, flags: LightingIO.flags(for: w))
            } else {
                // Same guard as writeShort, once for the whole value, then the offset frames.
                try policy.validateWrite(path: w.path, value: bytes, timeUnit: nil)
                for c in chunks {
                    _ = try await dispatch(.writeShort, Payload.writeShort(path: w.path, value: c.value, flags: c.flags, offset: c.offset),
                                           context: "write \(w.path) @\(c.offset)")
                }
            }
            // Values that needed chunks are too long to read back in one ReadShort: count as unreadable.
            guard verify, w.path != LightingPaths.previewColor, chunks.count == 1 else {
                if verify, chunks.count > 1, w.path != LightingPaths.previewColor { out.append(LightingWriteResult(path: w.path, verification: .unreadable)); continue }
                out.append(LightingWriteResult(path: w.path, verification: .skipped)); continue
            }
            let maxLen = UInt16(clamping: max(64, bytes.count + 16))
            if LightingIO.mustVerify(w.path) {
                let back = try await readShort(w.path, maxLength: maxLen)
                guard back == bytes else { throw LightingIOError.readBackMismatch(path: w.path, wrote: bytes, read: back) }
                out.append(LightingWriteResult(path: w.path, verification: .matched))
            } else if LightingIO.tryVerify(w.path) {
                if let back = try? await readShort(w.path, maxLength: maxLen) {
                    guard back == bytes else { throw LightingIOError.readBackMismatch(path: w.path, wrote: bytes, read: back) }
                    out.append(LightingWriteResult(path: w.path, verification: .matched))
                } else {
                    out.append(LightingWriteResult(path: w.path, verification: .unreadable))
                }
            } else {
                out.append(LightingWriteResult(path: w.path, verification: .skipped))
            }
        }
        return out
    }

    /// The raw `lbrt` array (read before every brightness change: read-modify-write index [2]).
    public func readBrightnessRaw() async throws -> Data {
        Data(try await readShort(LightingPaths.brightness, maxLength: 16))
    }

    /// Current lantern/stealth state. Unreadable paths count as off.
    public func readLanternStealth() async -> LanternStealthState {
        let lantern = (try? await readShort(LightingPaths.lanternCommand, maxLength: 4))?.first ?? 0
        let stealth = (try? await readShort(LightingPaths.stealth, maxLength: 4))?.first ?? 0
        return LanternStealthState(lanternOn: lantern != 0, stealthOn: stealth != 0)
    }
}
