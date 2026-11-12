import Foundation
import Observation
import TerpyKit

/// Recorded heat cycles (§7.3 session recorder), persisted with SwiftData (`App/Persistence`).
///
/// Two stores: the real device's history on disk, and an in-memory one for Demo/screenshot mode
/// so virtual cycles never mix with real history. `DeviceStore` switches them with the source.
///
/// API (M7/M8/M9): `recent`, `todayCycles`, `todayCountedCount`, `lastCycle`, `save(_:)`,
/// `cycles(from:to:)`.
@MainActor
@Observable
final class SessionStore {
    private(set) var recent: [RecordedCycle] = []
    private(set) var todayCycles: [RecordedCycle] = []
    private(set) var isDemo = false
    private(set) var lastError: String?

    @ObservationIgnored private var diskRepo: CycleRepository?
    @ObservationIgnored private var demoRepo: CycleRepository?
    private let calendar = Calendar.current

    init() {}

    var todayCountedCount: Int { todayCycles.filter(\.counted).count }
    var lastCycle: RecordedCycle? { recent.first }

    private var repo: CycleRepository {
        if isDemo {
            if let demoRepo { return demoRepo }
            let r: CycleRepository
            if let s = try? SwiftDataCycleRepository(inMemory: true) { r = s } else { r = MemoryCycleRepository() }
            demoRepo = r
            return r
        }
        if let diskRepo { return diskRepo }
        let r: CycleRepository
        do { r = try SwiftDataCycleRepository(inMemory: false) } catch {
            lastError = "Session history couldn't be opened (\(error.localizedDescription)). Cycles this run won't be saved."
            r = MemoryCycleRepository()
        }
        diskRepo = r
        return r
    }

    /// Switch between the device history and the Demo store. Demo starts with three sample cycles
    /// from earlier today so Home's Today strip and the Heat screen's list have content.
    func use(demo: Bool) {
        isDemo = demo
        if demo, (try? repo.recent(limit: 1))?.isEmpty ?? true {
            for r in Self.demoSeed() { try? repo.save(r) }
        }
        reload()
    }

    /// Saves a finished cycle and returns it as stored (a pending faceoff Rip Score is attached here).
    @discardableResult
    func save(_ r: RecordedCycle) -> RecordedCycle {
        var r = r
        r.isDemo = isDemo
        if let link = pendingRip {
            if link.isExpired(at: Date()) {
                pendingRip = nil
            } else if r.ripScore == nil, link.matches(cycleStartedAt: r.startedAt) {
                r.ripScore = link.score
                pendingRip = nil
                ripAttached = r
            }
        }
        do { try repo.save(r) } catch {
            lastError = "Couldn't save the last cycle: \(error.localizedDescription)"
        }
        reload()
        if ripAttached?.id == r.id { notifyRip(r) }
        return r
    }

    // MARK: Rip Score (M7 → M4 wiring, M10)

    /// Called after a Rip Score lands on a stored cycle (BackgroundServices updates widgets/cycles.json).
    @ObservationIgnored var onRipScore: (@MainActor (RecordedCycle) -> Void)?
    @ObservationIgnored private var pendingRip: RipScoreLink?
    @ObservationIgnored private var ripAttached: RecordedCycle?

    /// A faceoff round resolved with `score`. Attach it to the cycle that round scored: now, if that
    /// cycle is already saved, otherwise when the recorder saves it (within `RipScoreLink.maxPendingS`).
    func attachRipScore(_ score: Double, roundStartedAt: Date, resolvedAt: Date = Date()) {
        let link = RipScoreLink(score: score, roundStartedAt: roundStartedAt, resolvedAt: resolvedAt)
        let candidates = cycles(from: roundStartedAt.addingTimeInterval(-RipScoreLink.leadS),
                                to: link.resolvedAt.addingTimeInterval(1))
        if var hit = link.pick(candidates) {
            hit.ripScore = link.score
            do { try repo.save(hit) } catch {
                lastError = "Couldn't save the Rip Score: \(error.localizedDescription)"
            }
            pendingRip = nil
            reload()
            notifyRip(hit)
        } else {
            pendingRip = link
        }
    }

    private func notifyRip(_ r: RecordedCycle) {
        ripAttached = nil
        onRipScore?(r)
    }

    func cycles(from: Date, to: Date) -> [RecordedCycle] { (try? repo.cycles(from: from, to: to)) ?? [] }

    /// M8: every cycle in the active store, oldest first (Stats, export, backup).
    func allCycles() -> [RecordedCycle] { cycles(from: .distantPast, to: .distantFuture) }

    /// M8: delete one cycle (restore in replace mode, reset app data).
    func delete(id: String) {
        do { try repo.delete(id: id) } catch { lastError = "Couldn't delete a cycle: \(error.localizedDescription)" }
        reload()
    }

    func reload() {
        recent = (try? repo.recent(limit: 20)) ?? []
        let start = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        todayCycles = cycles(from: start, to: end)
    }

    // MARK: Demo content

    private static func demoSeed() -> [RecordedCycle] {
        let now = Date()
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        // Three cycles spread over "earlier today" (never in the future).
        let span = max(now.timeIntervalSince(today) - 600, 60)
        let specs: [(name: String, f: Double, s: Double, slot: Int, color: UInt32, frac: Double)] = [
            ("Flavor", 485, 45, 0, 0x7FE3FF, 0.25), ("Balanced", 525, 40, 1, 0xFFC46B, 0.55), ("Max Vapor", 565, 35, 2, 0xFF8A3D, 0.85),
        ]
        return specs.map { spec in
            let start = today.addingTimeInterval(span * spec.frac)
            let pts = demoCurve(targetF: spec.f, activeS: spec.s)
            return RecordedCycle(
                startedAt: start, durationS: pts.last?.t ?? spec.s, source: .terpy, endReason: .completed,
                profile: .init(slot: spec.slot, name: spec.name, tempF: spec.f, timeS: spec.s, colorHex: spec.color),
                targetTempF: spec.f, peakTempF: spec.f + 2, averageTempF: spec.f - 6, boostOffsetsS: [],
                drawCount: 2, batteryStartPct: 82, batteryEndPct: 80, isDemo: true,
                telemetry: TelemetryBlob.encodeData(pts))
        }
    }

    /// A plausible preheat → active curve for seeded Demo cycles (first-order approach to target).
    private static func demoCurve(targetF: Double, activeS: Double) -> [CyclePoint] {
        let targetC = Temperature.fToC(targetF)
        var pts: [CyclePoint] = []
        var t = 0.0
        var c = 30.0
        while t <= 20 + activeS {
            pts.append(CyclePoint(t: t, tempC: c, draw: (t > 26 && t < 29) ? 0.8 : 0))
            c += (targetC - c) * (1 - exp(-0.5 / 6))
            t += 0.5
        }
        return pts
    }
}
