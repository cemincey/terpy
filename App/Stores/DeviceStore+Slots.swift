import Foundation
import Observation
import TerpyKit
import UIKit

// M5: device-slot access for the Device Slots screen, slot sets, presets and Home's quick edit.

extension DeviceStore {
    /// Key for per-device data (slot bindings, ramp memory): "demo" or the claimed peripheral UUID.
    var profileDeviceKey: String? {
        switch source {
        case .none: return nil
        case .demo: return "demo"
        case .device(let id): return id.uuidString
        }
    }

    /// Interlock inputs for a slot write (§6.9). An unknown chamber temperature blocks (deliberate).
    var slotWriteContext: SlotWriteContext {
        let heating = (dashboard.operatingState?.isHeating ?? false) || phase.isRunning
        return SlotWriteContext(isHeating: heating, chamberF: dashboard.tempC.map(Temperature.cToF))
    }

    /// The slot adapter over the live session (nil when not connected or in screenshot mode).
    var slotIO: SessionSlotIO? {
        guard link.isConnected, let session else { return nil }
        return SessionSlotIO(session: session)
    }

    /// The M3 first-connect byte-exact backup of the claimed device, as slot snapshots.
    func firstConnectOriginals() -> [SlotSnapshot]? {
        guard case .device(let id) = source, let url = BackupStore.firstConnectBackup(for: id),
              let data = try? Data(contentsOf: url), let backup = try? DeviceBackup.decode(data) else { return nil }
        let snaps = SlotDecoding.snapshots(from: backup, unit: timeUnit)
        return snaps.isEmpty ? nil : snaps
    }
}

/// The one way Terpy writes profile slots (§7.6): read the slots → plan (clamp, diff, interlocks)
/// → the owner reviews old → new and confirms → the old values are backed up → fields are written
/// in protocol order with read-back verify → success haptic, or a rollback *offer* (never automatic).
@MainActor
@Observable
final class SlotSyncFlow {

    enum Job: Equatable {
        case profile(id: String, name: String, slot: Int)
        case set(SlotSet)
        case restoreOriginals
        case quickEdit(slot: Int, profileID: String?)

        var title: String {
            switch self {
            case .profile(_, let name, let slot): return "Write \(name) to slot \(slot + 1)"
            case .set(let s): return "Write slot set “\(s.name)”"
            case .restoreOriginals: return "Restore original slots"
            case .quickEdit(let slot, _): return "Save slot \(slot + 1)"
            }
        }
    }

    enum Stage: Equatable {
        case idle, loading, review, writing, succeeded(String), failed(String), rollingBack, rolledBack(String)
    }

    private(set) var stage: Stage = .idle
    private(set) var job: Job?
    /// The slots as last read from the device.
    private(set) var slots: [SlotSnapshot] = []
    private(set) var slotsError: String?
    private(set) var loadingSlots = false
    /// What the review shows: one plan per slot that changes.
    private(set) var plans: [SlotWritePlan] = []
    private(set) var problems: [String] = []
    private(set) var written = 0
    private(set) var failedReports: [SlotWriteReport] = []
    /// Drives the review sheet.
    var isPresented = false

    @ObservationIgnored private let device: DeviceStore
    @ObservationIgnored private let profiles: ProfileStore
    @ObservationIgnored private var demoOriginals: [SlotSnapshot]?

    init(device: DeviceStore, profiles: ProfileStore) {
        self.device = device
        self.profiles = profiles
    }

    var canExecute: Bool {
        stage == .review && problems.isEmpty && !plans.isEmpty && plans.allSatisfy(\.canExecute)
    }

    var changeCount: Int { plans.reduce(0) { $0 + $1.changes.count } }

    // MARK: Reading

    func loadSlots() async {
        guard let io = device.slotIO else {
            slotsError = device.isConnected ? "Slots can't be read in this mode." : "Connect your device to see its slots."
            slots = []
            return
        }
        loadingSlots = true
        defer { loadingSlots = false }
        do {
            slots = try await io.snapshots()
            slotsError = nil
            if device.isDemo, demoOriginals == nil { demoOriginals = slots }
        } catch {
            slotsError = Self.message(error)
        }
    }

    /// Originals for "restore originals": the M3 first-connect backup (Demo: the first read).
    var originals: [SlotSnapshot]? { device.isDemo ? demoOriginals : device.firstConnectOriginals() }

    // MARK: Planning

    func begin(profile: Profile, slot: Int) async {
        await start(.profile(id: profile.id, name: profile.name, slot: slot)) { [self] current, ctx in
            guard let snap = current.first(where: { $0.slot == slot }) else { return ([], ["Slot \(slot + 1) couldn't be read."]) }
            return ([SlotSyncPlanner.plan(profile: profile, current: snap, limits: profiles.limits, context: ctx)], [])
        }
    }

    func beginSet(_ set: SlotSet) async {
        await start(.set(set)) { [self] current, ctx in
            let p = SlotSetPlanner.plan(set, library: profiles.profiles, current: current, limits: profiles.limits, context: ctx)
            return (p.slotPlans.filter { !$0.isNoOp }, p.problems.map { Self.describe($0) })
        }
    }

    func beginRestore() async {
        await start(.restoreOriginals) { [self] current, ctx in
            guard let originals = self.originals else {
                return ([], ["No first-connect backup on file for this device, so there's nothing to restore from."])
            }
            let plans = originals.compactMap { o -> SlotWritePlan? in
                guard let cur = current.first(where: { $0.slot == o.slot }) else { return nil }
                return SlotSyncPlanner.restorePlan(backup: o, current: cur, limits: profiles.limits, context: ctx)
            }
            return (plans.filter { !$0.isNoOp }, [])
        }
    }

    /// Home's dial long-press: new temp/time for the active slot, everything else kept.
    func beginQuickEdit(slot: Int, tempF: Double, timeS: Double) async {
        let bound = profiles.boundProfile(slot: slot)
        await start(.quickEdit(slot: slot, profileID: bound?.id)) { [self] current, ctx in
            guard let snap = current.first(where: { $0.slot == slot }) else { return ([], ["Slot \(slot + 1) couldn't be read."]) }
            let v = snap.values
            let p = Profile(id: bound?.id ?? "slot-\(slot)", name: v.name, tempF: tempF, timeS: timeS,
                            colorBytes: v.colorBytes, boostTempF: v.boostTempF, boostTimeS: v.boostTimeS)
            return ([SlotSyncPlanner.plan(profile: p, current: snap, limits: profiles.limits, context: ctx)], [])
        }
    }

    private func start(_ job: Job, plan: @MainActor ([SlotSnapshot], SlotWriteContext) -> ([SlotWritePlan], [String])) async {
        self.job = job
        plans = []
        problems = []
        failedReports = []
        written = 0
        stage = .loading
        isPresented = true
        await loadSlots()
        if let e = slotsError {
            problems = [e]
            stage = .review
            return
        }
        let (p, issues) = plan(slots, device.slotWriteContext)
        plans = p
        problems = issues
        stage = .review
    }

    // MARK: Writing

    /// Confirmed by the owner: back up, write, verify. Stops at the first failed slot.
    func confirm() async {
        guard canExecute, let io = device.slotIO else { return }
        // Re-check the interlocks right before writing (the device may have started a cycle).
        let ctx = device.slotWriteContext
        if ctx.isHeating || (ctx.chamberF ?? 999) > profiles.limits.hotChamberF {
            stage = .failed("The device is heating or still hot. Nothing was written.")
            return
        }
        stage = .writing
        saveBackup(plans.map(\.backup))
        written = 0
        var failures: [SlotWriteReport] = []
        var failText: String?
        for plan in plans {
            let r = await SlotSyncExecutor.execute(plan, io: io)
            if r.succeeded {
                written += 1
                noteSuccess(plan)
            } else {
                failures.append(r)
                failText = Self.describe(r.outcome, slot: plan.slot)
                break
            }
        }
        failedReports = failures.filter(\.needsRollbackOffer)
        await device.reloadSlots()
        await loadSlots()
        if let failText {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            device.log.connectionEvent("slot write failed: \(failText)")
            stage = .failed(failText)
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            device.log.connectionEvent("slot write verified (\(written) slot\(written == 1 ? "" : "s"))")
            stage = .succeeded(written == 1 ? "Written and verified." : "\(written) slots written and verified.")
        }
    }

    /// The owner accepted the rollback offer: restore the previous values of the failed slot.
    func rollback() async {
        guard !failedReports.isEmpty, let io = device.slotIO else { return }
        stage = .rollingBack
        var ok = true
        for r in failedReports {
            let back = await SlotSyncExecutor.rollback(r, io: io)
            if !back.succeeded { ok = false }
        }
        failedReports = []
        await device.reloadSlots()
        await loadSlots()
        device.log.connectionEvent("slot rollback \(ok ? "verified" : "failed")")
        stage = .rolledBack(ok ? "The previous values are back on the device."
                               : "Rollback didn't verify. Your before-write backup is saved; try again or use Restore originals.")
    }

    func dismiss() {
        isPresented = false
        stage = .idle
        job = nil
        plans = []
        problems = []
        failedReports = []
    }

    private func noteSuccess(_ plan: SlotWritePlan) {
        switch job {
        case .profile(let id, _, let slot): profiles.noteWritten(id, slot: slot)
        case .set: if let id = plan.profileId { profiles.noteWritten(id, slot: plan.slot) }
        case .restoreOriginals: profiles.bind(slot: plan.slot, to: nil)
        case .quickEdit(let slot, let id):
            // Keep the bound library profile in step with what's now on the device.
            if let id, var p = profiles.profile(id: id) {
                for c in plan.changes {
                    if c.field == .temp, case .tempF(let f) = c.new { p.tempF = f }
                    if c.field == .time, case .seconds(let s) = c.new { p.timeS = s }
                }
                profiles.save(p)
                profiles.bind(slot: slot, to: id)
            }
        case .none: break
        }
    }

    private func saveBackup(_ snaps: [SlotSnapshot]) {
        guard let key = device.profileDeviceKey, !snaps.isEmpty else { return }
        let b = DeviceSlotBackup(deviceID: key, deviceName: device.deviceName, kind: .beforeWrite,
                                 capturedAt: Date(), slots: snaps)
        profiles.archive.save(b, kind: .slotBackup, id: b.id)
    }

    // MARK: Text

    static func message(_ error: Error) -> String {
        (error as? TerpyError)?.userMessage ?? error.localizedDescription
    }

    static func describe(_ p: SlotSetProblem) -> String {
        switch p {
        case .empty: return "This set has no slots assigned."
        case .slotOutOfRange(let s): return "Slot \(s + 1) doesn't exist on this device."
        case .duplicateSlot(let s): return "Slot \(s + 1) is assigned twice."
        case .missingProfile: return "A profile in this set was deleted."
        case .missingSnapshot(let s): return "Slot \(s + 1) couldn't be read."
        }
    }

    static func describe(_ b: SlotWriteBlocker) -> String {
        switch b {
        case .inSession: return "A cycle is running. Stop it first."
        case .chamberTooHot(let c, let limit): return "Chamber is \(Int(c)) °F; wait until it's under \(Int(limit)) °F."
        case .chamberTemperatureUnknown: return "Waiting for a chamber temperature from the device."
        case .slotOutOfRange(let s): return "Slot \(s + 1) doesn't exist."
        case .invalidProfile(let errs): return errs.map(\.message).joined(separator: " ")
        }
    }

    static func describe(_ o: SlotWriteOutcome, slot: Int) -> String {
        let n = slot + 1
        switch o {
        case .succeeded, .nothingToWrite: return "Slot \(n) is up to date."
        case .blocked(let b): return b.map { describe($0) }.joined(separator: " ")
        case .writeFailed(let f, _): return "Slot \(n): the device refused the \(SlotChangeText.fieldName(f)) write."
        case .readBackFailed(let f, _): return "Slot \(n): couldn't read the \(SlotChangeText.fieldName(f)) back to check it."
        case .verifyMismatch(let f, _, _): return "Slot \(n): the \(SlotChangeText.fieldName(f)) read back different from what was written."
        }
    }
}

/// Plain-language text for slot fields and values (diff rows).
enum SlotChangeText {
    static func fieldName(_ f: SlotField) -> String {
        switch f {
        case .name: return "name"
        case .temp: return "temperature"
        case .time: return "time"
        case .color: return "color"
        case .boostTemp: return "boost temperature"
        case .boostTime: return "boost time"
        }
    }

    static func value(_ v: SlotFieldValue, celsius: Bool) -> String {
        switch v {
        case .text(let s): return s.isEmpty ? "—" : s
        case .tempF(let f): return celsius ? "\(Int(((f - 32) * 5 / 9).rounded())) °C" : "\(Int(f.rounded())) °F"
        case .tempDeltaF(let d): return celsius ? "+\(Int((d * 5 / 9).rounded())) °C" : "+\(Int(d.rounded())) °F"
        case .seconds(let s): return "\(Int(s.rounded())) s"
        case .bytes(let b): return b.isEmpty ? "—" : "\(b.count)-byte color"
        }
    }
}
