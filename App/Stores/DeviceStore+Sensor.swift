import Foundation
import TerpyKit

/// Settings → Advanced → Diagnostics → Sensor check (N1 §2.1): what the draw sensor is really
/// sending. Reads ride on the normal poll (no extra traffic); the optional WATCH is the only
/// thing this adds, and only while the screen is open.
extension DeviceStore {

    struct SensorSnapshot: Equatable {
        var reading: DrawReading?
        var readCount: Int
        var readFailures: Int
        var format: NumberFormat?
        var watchBytes: [UInt8]?
        var watchAt: Date?
        var watchCount: Int
        var watching: Bool
        /// R6 F2: raw samples of the running/last cycle (newest last) and whether they look flat.
        var cycleSamples: Int
        var cycleRange: (min: Double, max: Double)?
        var cycleFlat: Bool
        var cycleCSV: String
        /// R11: which detector the heat path uses; R13: the lighting alpha is diagnostic only.
        var mode: DrawSensorMode
        var alpha: Double?
        /// R13: the pearl size the direct detector is calibrated for.
        var pearls: TerpPearlSize
        var meterLevel: Double
        var meterSeconds: Double
        var drawing: Bool
        var puffs: Int
        /// R12: stuck-sensor pulls thrown away, and the last corrected hit duration.
        var discardedPulls: Int
        var lastPullS: Double
        static func == (a: SensorSnapshot, b: SensorSnapshot) -> Bool {
            a.reading == b.reading && a.readCount == b.readCount && a.readFailures == b.readFailures
                && a.format == b.format && a.watchBytes == b.watchBytes && a.watchAt == b.watchAt
                && a.watchCount == b.watchCount && a.watching == b.watching
                && a.cycleSamples == b.cycleSamples && a.cycleFlat == b.cycleFlat
                && a.mode == b.mode && a.alpha == b.alpha && a.pearls == b.pearls
                && a.meterLevel == b.meterLevel && a.meterSeconds == b.meterSeconds
                && a.drawing == b.drawing && a.puffs == b.puffs
                && a.discardedPulls == b.discardedPulls && a.lastPullS == b.lastPullS
        }
    }

    /// The draw sensor as the session last saw it; nil when there's no session.
    func sensorSnapshot() async -> SensorSnapshot? {
        guard let session else { return nil }
        let formats = await session.formats
        let alpha = drawSensorMode == .direct01 ? await session.readDrawAlpha() : nil
        return SensorSnapshot(reading: await session.lastDrawReading,
                              readCount: await session.drawReadCount,
                              readFailures: await session.drawReadFailures,
                              format: formats.numberFormats[Paths.drawSensor],
                              watchBytes: drawWatchLast?.bytes, watchAt: drawWatchLast?.at,
                              watchCount: drawWatchCount, watching: drawWatchHandle != nil,
                              cycleSamples: drawMonitor.samples.count, cycleRange: drawMonitor.range,
                              cycleFlat: drawMonitor.health == .flat, cycleCSV: drawMonitor.csv,
                              mode: drawSensorMode, alpha: alpha, pearls: heat.terpPearls,
                              meterLevel: heat.drawLevel, meterSeconds: heat.drawSeconds,
                              drawing: heat.isDrawing, puffs: heat.liveDrawCount,
                              discardedPulls: heat.drawDiscardedCount, lastPullS: heat.lastDirectPullS)
    }

    /// Session clock "now", to age a `DrawReading`.
    var sessionNow: Double? { session?.now }

    /// Decode WATCH bytes the same way reads are decoded (without learning from them).
    func decodeDrawPreview(_ bytes: [UInt8], known: NumberFormat?) -> Decoded? {
        ValueCodec.draw(bytes, known: known)
    }

    /// Arm (`true`) or drop the `led/dif` WATCH. Failures come back as plain text.
    func setDrawWatch(_ on: Bool) async -> String? {
        guard let session, link.isConnected else { return on ? "Not connected." : nil }
        if on {
            guard drawWatchHandle == nil else { return nil }
            do {
                drawWatchHandle = try await session.watch(Paths.drawSensor, size: 4, periodMs: 100)
                log.connectionEvent("sensor check: led/dif watch armed")
                return nil
            } catch {
                let m = (error as? TerpyError)?.userMessage ?? error.localizedDescription
                log.connectionEvent("sensor check: led/dif watch failed: \(m)")
                return "The device refused the watch: \(m)"
            }
        }
        guard let h = drawWatchHandle else { return nil }
        drawWatchHandle = nil
        try? await session.unwatch(handle: h)
        log.connectionEvent("sensor check: led/dif watch removed")
        return nil
    }
}
