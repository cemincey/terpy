import Foundation

/// The device side of a slot write. M5 integration adapts the protocol session to this:
/// logical values are encoded in the detected format (temp f32/i10, learned time unit, CBOR color,
/// name with the truncate flag); raw values are written byte-for-byte.
public protocol SlotIO: Sendable {
    func write(_ step: SlotWriteStep) async throws
    /// Reads a field back. `raw == true` must return `.bytes` of the stored value; otherwise the
    /// decoded logical value (`.text`, `.tempF`, `.tempDeltaF`, `.seconds`, `.bytes` for color).
    func readBack(slot: Int, field: SlotField, raw: Bool) async throws -> SlotFieldValue
    /// Called once after a slot's steps ran (a write, a failed write or a rollback).
    func finish(slot: Int) async
}

extension SlotIO {
    public func finish(slot: Int) async {}
}

public struct SlotStepResult: Sendable, Equatable {
    public let step: SlotWriteStep
    public let readBack: SlotFieldValue?
    public let verified: Bool
}

public enum SlotWriteOutcome: Sendable, Equatable {
    case succeeded
    case nothingToWrite
    case blocked([SlotWriteBlocker])
    case writeFailed(field: SlotField, message: String)
    case readBackFailed(field: SlotField, message: String)
    case verifyMismatch(field: SlotField, expected: SlotFieldValue, actual: SlotFieldValue)
}

public struct SlotWriteReport: Sendable, Equatable {
    public let slot: Int
    public let outcome: SlotWriteOutcome
    public let results: [SlotStepResult]
    /// Rollback steps for every field that was attempted (written or partially written), in write
    /// order. Offer these to the user on failure ("Restore previous slot?") — never auto-run them.
    public let rollbackSteps: [SlotWriteStep]

    public var succeeded: Bool { outcome == .succeeded || outcome == .nothingToWrite }
    public var needsRollbackOffer: Bool { !succeeded && !rollbackSteps.isEmpty }
}

public enum SlotSyncExecutor {
    /// Runs a plan: for each step in protocol order, write, read back, verify. Stops at the first
    /// failure. Refuses to run a plan with blockers. Retries a failed write once.
    public static func execute(_ plan: SlotWritePlan, io: some SlotIO) async -> SlotWriteReport {
        guard plan.canExecute else {
            return SlotWriteReport(slot: plan.slot, outcome: .blocked(plan.blockers), results: [], rollbackSteps: [])
        }
        if plan.isNoOp {
            return SlotWriteReport(slot: plan.slot, outcome: .nothingToWrite, results: [], rollbackSteps: [])
        }
        let r = await run(plan.steps, io: io)
        await io.finish(slot: plan.slot)
        let attempted = Set(r.attemptedFields)
        let rollback = plan.rollbackSteps.filter { attempted.contains($0.field) }
        return SlotWriteReport(slot: plan.slot, outcome: r.outcome, results: r.results,
                               rollbackSteps: r.outcome == .succeeded ? [] : rollback)
    }

    /// Runs the rollback steps from a failed report (after the user accepts the offer).
    public static func rollback(_ report: SlotWriteReport, io: some SlotIO) async -> SlotWriteReport {
        guard !report.rollbackSteps.isEmpty else {
            return SlotWriteReport(slot: report.slot, outcome: .nothingToWrite, results: [], rollbackSteps: [])
        }
        let r = await run(report.rollbackSteps, io: io)
        await io.finish(slot: report.slot)
        return SlotWriteReport(slot: report.slot, outcome: r.outcome, results: r.results, rollbackSteps: [])
    }

    struct RunResult {
        var outcome: SlotWriteOutcome
        var results: [SlotStepResult]
        var attemptedFields: [SlotField]
    }

    static func run(_ steps: [SlotWriteStep], io: some SlotIO) async -> RunResult {
        var results: [SlotStepResult] = []
        var attempted: [SlotField] = []
        for step in steps {
            attempted.append(step.field)
            var writeError: Error?
            for _ in 0..<2 {
                do { try await io.write(step); writeError = nil; break } catch { writeError = error }
            }
            if let e = writeError {
                results.append(SlotStepResult(step: step, readBack: nil, verified: false))
                return RunResult(outcome: .writeFailed(field: step.field, message: String(describing: e)), results: results, attemptedFields: attempted)
            }
            let actual: SlotFieldValue
            do { actual = try await io.readBack(slot: step.slot, field: step.field, raw: step.readsRaw) }
            catch {
                results.append(SlotStepResult(step: step, readBack: nil, verified: false))
                return RunResult(outcome: .readBackFailed(field: step.field, message: String(describing: error)), results: results, attemptedFields: attempted)
            }
            let ok = step.verify.accepts(expected: step.expected, actual: actual)
            results.append(SlotStepResult(step: step, readBack: actual, verified: ok))
            if !ok {
                return RunResult(outcome: .verifyMismatch(field: step.field, expected: step.expected, actual: actual), results: results, attemptedFields: attempted)
            }
        }
        return RunResult(outcome: .succeeded, results: results, attemptedFields: attempted)
    }
}
