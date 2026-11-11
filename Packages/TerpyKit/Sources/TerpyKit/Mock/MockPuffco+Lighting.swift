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
