import Foundation

/// One recorded telemetry point (§7.3 recorder). `t` is seconds from the cycle start.
public struct CyclePoint: Sendable, Equatable, Codable {
    public var t: Double
    public var tempC: Double?
    /// Normalized draw 0…1 (DrawNormalizer), nil if not sampled.
    public var draw: Double?

    public init(t: Double, tempC: Double?, draw: Double? = nil) {
        self.t = t
        self.tempC = tempC
        self.draw = draw
    }

    public var tempF: Double? { tempC.map(Temperature.cToF) }
}

/// Compact binary telemetry series stored per session (§5.4 "compact binary blobs").
///
/// Layout v1 (little-endian): `"TB"` · version `0x01` · count `u16` · then 5 bytes per point:
/// `t` in deciseconds `u16` (clamped to 0…6553.5 s) · temperature in 0.1 °C `i16`
/// (`Int16.min` = none) · draw `u8` 0…254 = 0…1 (`255` = none). ~5 B/point: a 2-minute cycle at
/// 2 Hz is ~1.2 kB.
public enum TelemetryBlob {
    public static let magic: [UInt8] = [0x54, 0x42]  // "TB"
    public static let version: UInt8 = 1
    public static let headerSize = 5
    public static let pointSize = 5
    public static let maxPoints = Int(UInt16.max)

    public static func encode(_ points: [CyclePoint]) -> [UInt8] {
        let pts = points.prefix(maxPoints)
        var out = magic + [version]
        out += LE.u16(UInt16(pts.count))
        for p in pts {
            let ds = p.t.isFinite ? Swift.min(Swift.max((p.t * 10).rounded(), 0), Double(UInt16.max)) : 0
            out += LE.u16(UInt16(ds))
            let temp: Int16
            if let c = p.tempC, c.isFinite {
                temp = Int16(Swift.min(Swift.max((c * 10).rounded(), Double(Int16.min + 1)), Double(Int16.max)))
            } else {
                temp = Int16.min
            }
            out += LE.u16(UInt16(bitPattern: temp))
            if let d = p.draw, d.isFinite {
                out.append(UInt8(Swift.min(Swift.max((d * 254).rounded(), 0), 254)))
            } else {
                out.append(255)
            }
        }
        return out
    }

    public static func encodeData(_ points: [CyclePoint]) -> Data { Data(encode(points)) }

    /// nil for a wrong header, unknown version or truncated body.
    public static func decode(_ bytes: [UInt8]) -> [CyclePoint]? {
        guard bytes.count >= headerSize, Array(bytes[0..<2]) == magic, bytes[2] == version,
              let n = LE.u16(Array(bytes[3..<5])) else { return nil }
        let count = Int(n)
        guard bytes.count == headerSize + count * pointSize else { return nil }
        var pts: [CyclePoint] = []
        pts.reserveCapacity(count)
        var i = headerSize
        for _ in 0..<count {
            let ds = LE.u16(Array(bytes[i..<i + 2])) ?? 0
            let rawT = Int16(bitPattern: LE.u16(Array(bytes[i + 2..<i + 4])) ?? 0)
            let d = bytes[i + 4]
            pts.append(CyclePoint(t: Double(ds) / 10,
                                  tempC: rawT == Int16.min ? nil : Double(rawT) / 10,
                                  draw: d == 255 ? nil : Double(d) / 254))
            i += pointSize
        }
        return pts
    }

    public static func decode(_ data: Data) -> [CyclePoint]? { decode([UInt8](data)) }
}
