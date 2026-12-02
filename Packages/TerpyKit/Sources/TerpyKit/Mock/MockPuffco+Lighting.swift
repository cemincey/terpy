// MockPuffco+Lighting.swift — M6: offset WriteShorts, so Demo mode accepts lighting docs larger
// than one frame (Proxy particle moods are ~600 B). Offset 0 replaces the value (as before);
// offset n > 0 keeps the first n bytes and appends the chunk. A gap (n > current length) is refused.
extension MockPuffco {
    static func splicedWrite(existing: [UInt8]?, offset: UInt16, chunk: [UInt8]) -> [UInt8]? {
        let n = Int(offset)
        guard n > 0 else { return chunk }
        guard let cur = existing, cur.count >= n else { return nil }
        return Array(cur.prefix(n)) + chunk
    }
}

/// Lighting behaviours a real device might show, so the colour and timer ladders are tested (R7).
public struct LightingQuirks: Equatable, Sendable {
    public enum Behaviour: Equatable, Sendable {
        /// Stores the value.
        case accept
        /// Answers with status 22 (invalid value).
        case refuse
        /// Answers OK but keeps its old value.
        case ignore
    }
    /// What a CBOR document written to `/p/app/ltrn/colr` does.
    public var cborLanternColor: Behaviour = .accept
    /// What a legacy 8-byte (or any non-CBOR) value written to `/p/app/ltrn/colr` does.
    public var legacyLanternColor: Behaviour = .accept
    /// false: `/p/app/ltrn/colr` can't be read (path not found), as on a write-only path.
    public var lanternColorReadable = true
    /// true: `/p/app/ltrn/time` holds uint32 seconds × 200 and refuses a float32 bit pattern.
    public var timerIsScaledUInt32 = false
    /// false: `cmd` and `stlm` read back 0 whatever was written (a stale or self-clearing command).
    public var commandReadsBack = true
    public init() {}
}
