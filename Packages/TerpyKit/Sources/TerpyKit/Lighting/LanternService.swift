// LanternService.swift — the one place lantern/stealth/brightness/colour reach the device (R7).
//
// What it fixes over the old store-side plumbing:
//  - State (lantern/stealth/brightness/timer/colour) is re-read from the device before each write,
//    so a lantern turned on or off by the device's own button is never stale.
//  - Colour goes through a format ladder (CBOR → legacy 8-byte → the device's own profile-colour
//    format), remembers which one the device accepted, and reports sent / confirmed / failed.
//  - The auto-off timer encoding is detected from the current read, then laddered; never guessed.
//  - Command/stealth read-back is warn-only; every read and write lands in the ledger.
// Writes only touch lighting paths (`LightingIO.isLightingPath`); never `/p/app/mc`.
import Foundation

/// What the device showed on the last fresh read. nil = the path could not be read.
public struct LanternReading: Equatable, Sendable {
    public var lanternOn: Bool?
    public var stealthOn: Bool?
    public var brightnessRaw: Data?
    public var timerRaw: Data?
    public var colorRaw: Data?
    public var colors: [LightColor]

    public var brightnessPercent: Int? { brightnessRaw.flatMap { LightingBrightness.read($0) }.map { LightingBrightness.percent(fromByte: $0) } }
    public var timerDetection: LanternTimerDetection { LanternTimerEncoding.detect(timerRaw) }
    /// Unreadable paths count as off (the old behaviour), but callers can see `nil` too.
    public var state: LanternStealthState { LanternStealthState(lanternOn: lanternOn ?? false, stealthOn: stealthOn ?? false) }
}

public struct LanternShowRequest: Sendable {
    public var effect: LightingEffect
    public var capability: LightingCapability
    public var timeoutSeconds: Double
    /// Turn the lantern on (stealth off) first if it isn't. false = per-phase write: colour only.
    public var turnOn: Bool
    public var profileSlot: Int
    /// Manual retry: start the ladder after the format that was last used.
    public var advanceFormat: Bool

    public init(effect: LightingEffect, capability: LightingCapability, timeoutSeconds: Double = LanternControl.defaultTimeoutSeconds,
                turnOn: Bool = true, profileSlot: Int = 0, advanceFormat: Bool = false) {
        self.effect = effect; self.capability = capability; self.timeoutSeconds = timeoutSeconds
        self.turnOn = turnOn; self.profileSlot = profileSlot; self.advanceFormat = advanceFormat
    }
}

public struct LanternOutcome: Equatable, Sendable {
    public enum Confirmation: Equatable, Sendable {
        /// The device read back the colour we sent (byte-exact, or the same first colour).
        case confirmed
        /// The device accepted the write but won't let Terpy read the colour back.
        case sentUnconfirmed
        case failed
    }
    public var confirmation: Confirmation
    public var format: LanternColorFormat?
    /// The colours that were sent (what the owner asked for, even if the format dropped some).
    public var colors: [LightColor]
    /// Format couldn't carry everything (e.g. a gradient sent as one still colour).
    public var degraded: Bool
    /// Plain-language problems that did not stop the write (timer refused, stealth turned off…).
    public var warnings: [String]
    public var failure: String?
    /// The bytes that were sent on the colour path (nil when nothing was sent).
    public var sentBytes: Data?
    /// Formats the device refused or ignored on the way here.
    public var refusedFormats: [LanternColorFormat]
}

public struct LanternRestorePoint: Equatable, Sendable {
    public var lanternOn: Bool?
    public var colorBytes: Data?
    public var format: LanternColorFormat?
}

public struct LanternSelfTestStep: Equatable, Sendable {
    public var label: String
    public var confirmation: LanternOutcome.Confirmation
    public var format: LanternColorFormat?
    /// What the device answered, in words.
    public var answer: String
}

public struct LanternSelfTestReport: Equatable, Sendable {
    public var steps: [LanternSelfTestStep]
    public var restoreNote: String
    public var passed: Bool { !steps.isEmpty && steps.allSatisfy { $0.confirmation != .failed } }
}

public actor LanternService {
    public nonisolated let ledger: LightingLedger
    private let session: DeviceSession
    private let deviceKey: String
    public private(set) var memory: LanternFormatMemory
    private let sleeper: @Sendable (Double) async -> Void
    private var lastSent: (bytes: Data, format: LanternColorFormat)?
    private var lastFormatTried: LanternColorFormat?

    public init(session: DeviceSession, deviceKey: String, ledger: LightingLedger = LightingLedger(),
                memory: LanternFormatMemory = LanternFormatMemory(),
                sleeper: @escaping @Sendable (Double) async -> Void = { try? await Task.sleep(nanoseconds: UInt64(max(0, $0) * 1_000_000_000)) }) {
        self.session = session; self.deviceKey = deviceKey; self.ledger = ledger; self.memory = memory; self.sleeper = sleeper
    }

    // MARK: Reads

    private func get(_ path: String, _ max: UInt16) async -> Data? {
        do {
            let b = try await session.readShort(path, maxLength: max)
            ledger.record(kind: .read, path: path, bytes: b, result: .ok)
            return Data(b)
        } catch {
            let code = LightingLedger.errno(of: error)
            ledger.record(kind: .read, path: path, bytes: [], result: code == nil ? .failed : .warning, errno: code,
                          note: code == nil ? String(describing: error) : "unreadable")
            return nil
        }
    }

    /// Fresh read of everything lighting shows. Every failure is a ledger entry.
    public func read() async -> LanternReading {
        let cmd = await get(LightingPaths.lanternCommand, 4)
        let stealth = await get(LightingPaths.stealth, 4)
        let lbrt = await get(LightingPaths.brightness, 16)
        let time = await get(LightingPaths.lanternTime, 8)
        let colr = await get(LightingPaths.lanternColor, 240)
        return LanternReading(lanternOn: cmd?.first.map { $0 != 0 }, stealthOn: stealth?.first.map { $0 != 0 },
                              brightnessRaw: lbrt, timerRaw: time, colorRaw: colr,
                              colors: colr.map { LanternColorLadder.decodeColors($0) } ?? [])
    }

    /// Cheap read: lantern and stealth only.
    public func readState() async -> LanternReading {
        let cmd = await get(LightingPaths.lanternCommand, 4)
        let stealth = await get(LightingPaths.stealth, 4)
        return LanternReading(lanternOn: cmd?.first.map { $0 != 0 }, stealthOn: stealth?.first.map { $0 != 0 },
                              brightnessRaw: nil, timerRaw: nil, colorRaw: nil, colors: [])
    }

    // MARK: Lantern / stealth / brightness

    /// Lantern off (or on without touching the colour). Re-reads first and skips a no-op write.
    public func setLanternOff() async throws -> LanternReading {
        let before = await readState()
        if before.lanternOn != false {
            try await session.applyLighting([LanternControl.command(on: false)], ledger: ledger)
        }
        return await readState()
    }

    /// Stealth on turns the lantern off first; stealth off writes only when the device says it is on.
    public func setStealth(_ on: Bool) async throws -> LanternReading {
        let before = await readState()
        var writes: [LightingWrite] = []
        if on {
            if before.lanternOn != false { writes.append(LanternControl.command(on: false)) }
            if before.stealthOn != true { writes.append(LanternStealthState.stealthWrite(true)) }
        } else if before.stealthOn != false {
            writes.append(LanternStealthState.stealthWrite(false))
        }
        if !writes.isEmpty { try await session.applyLighting(writes, ledger: ledger) }
        return await readState()
    }

    /// Brightness: reads the live `lbrt` array right before writing (read-modify-write on byte [2]).
    @discardableResult
    public func setBrightness(percent: Double) async throws -> Int {
        let raw = Data(try await session.readBrightnessRaw())
        ledger.record(kind: .read, path: LightingPaths.brightness, bytes: [UInt8](raw), result: .ok)
        let w = try LightingBrightness.write(current: raw, percent: percent)
        try await session.applyLighting([w], ledger: ledger)
        return LightingBrightness.read(w.value).map { LightingBrightness.percent(fromByte: $0) } ?? Int(percent)
    }

    // MARK: Colour

    /// Shows `effect` on the lantern. Order: stealth off (if on) → `cmd` on (if off) → timer → colour.
    public func show(_ req: LanternShowRequest) async throws -> LanternOutcome {
        let reading = await read()
        var warnings: [String] = []
        if req.turnOn {
            if reading.stealthOn == true {
                try await session.applyLighting([LanternStealthState.stealthWrite(false)], ledger: ledger)
                warnings.append("Stealth was on, so Terpy turned it off to show the lantern.")
            }
            if reading.lanternOn != true {
                try await session.applyLighting([LanternControl.command(on: true)], ledger: ledger)
                if let w = await writeTimer(seconds: req.timeoutSeconds, reading: reading) { warnings.append(w) }
            }
        }
        return try await writeColor(req, warnings: warnings)
    }

    private func mirrorTemplate(slot: Int) async -> Data? {
        guard (0...3).contains(slot) else { return nil }
        return await get(Paths.profile(slot, .colr), 240)
    }

    private func writeColor(_ req: LanternShowRequest, warnings: [String]) async throws -> LanternOutcome {
        let wanted = req.effect.colors
        let order = LanternColorLadder.order(capability: req.capability, remembered: memory.colorFormat[deviceKey],
                                             startingAfter: req.advanceFormat ? lastFormatTried : nil)
        var template: Data?
        var templateRead = false
        var refused: [LanternColorFormat] = []
        var failure: String?
        for f in order {
            if f == .mirror, !templateRead { template = await mirrorTemplate(slot: req.profileSlot); templateRead = true }
            guard let enc = try LanternColorLadder.encode(f, effect: req.effect, mirrorTemplate: template) else {
                ledger.record(kind: .write, path: LightingPaths.lanternColor, bytes: [], result: .warning, format: f.rawValue,
                              note: "skipped: \(f.displayName) can't be built here")
                continue
            }
            lastFormatTried = f
            do {
                let r = try await session.applyLighting([LanternControl.color(enc.data)], ledger: ledger, format: f.rawValue)
                var confirmation = LanternOutcome.Confirmation.sentUnconfirmed
                switch r.first?.verification {
                case .matched?: confirmation = .confirmed
                case .mismatch(let read)?:
                    if LanternColorLadder.showsColor(Data(read), wanted: wanted) { confirmation = .confirmed }
                    else { refused.append(f); failure = "The device accepted the \(f.displayName) but kept its old colour."; continue }
                default: break
                }
                if confirmation == .confirmed || !refused.isEmpty { memory.colorFormat[deviceKey] = f }
                lastSent = (enc.data, f)
                var w = warnings
                if enc.degraded { w.append("This device took only the first colour as a still.") }
                return LanternOutcome(confirmation: confirmation, format: f, colors: wanted, degraded: enc.degraded, warnings: w,
                                      failure: nil, sentBytes: enc.data, refusedFormats: refused)
            } catch {
                guard LightingLedger.errno(of: error) != nil else { throw error }   // link problems are not format problems
                refused.append(f)
                failure = (error as? TerpyError)?.userMessage ?? String(describing: error)
            }
        }
        return LanternOutcome(confirmation: .failed, format: nil, colors: wanted, degraded: false, warnings: warnings,
                              failure: failure ?? "The device didn't take the colour in any format.",
                              sentBytes: nil, refusedFormats: refused)
    }

    /// Timer ladder: detected (or remembered) encoding first, then the other. Returns a warning, or nil.
    private func writeTimer(seconds: Double, reading: LanternReading) async -> String? {
        let detected = reading.timerDetection
        let first = detected.kind ?? memory.timerKind[deviceKey] ?? .float32
        for kind in [first, first.other] {
            do {
                let w = try LanternControl.timer(seconds: seconds, encoding: kind.encoding)
                try await session.applyLighting([w], ledger: ledger)
                if detected.kind != nil || kind != first { memory.timerKind[deviceKey] = kind }
                return nil
            } catch {
                if LightingLedger.errno(of: error) != nil { continue }
                return "The auto-off timer wasn't set: \((error as? TerpyError)?.userMessage ?? String(describing: error))"
            }
        }
        return "The device refused the auto-off timer in both formats, so the lantern may stay on until you turn it off."
    }

    // MARK: Restore (per-phase lighting must not clobber the lantern)

    /// What to put back after a heat cycle: lantern state and the best-known colour bytes.
    public func captureRestorePoint() async -> LanternRestorePoint {
        let r = await read()
        let bytes = r.colorRaw ?? lastSent?.bytes
        return LanternRestorePoint(lanternOn: r.lanternOn, colorBytes: bytes, format: lastSent?.format)
    }

    @discardableResult
    public func restore(_ p: LanternRestorePoint) async throws -> String {
        var note = "Lantern restored"
        if let bytes = p.colorBytes {
            try await session.applyLighting([LanternControl.color(bytes)], ledger: ledger, format: p.format?.rawValue)
        } else {
            note = "Lantern colour couldn't be restored (Terpy never learned it)"
        }
        if p.lanternOn == false {
            let now = await readState()
            if now.lanternOn != false { try await session.applyLighting([LanternControl.command(on: false)], ledger: ledger) }
        }
        return note
    }

    // MARK: Self test

    public static let selfTestColors: [(String, LightColor)] = [
        ("Red", LightColor(r: 255, g: 0, b: 0)), ("Green", LightColor(r: 0, g: 255, b: 0)),
        ("Blue", LightColor(r: 0, g: 0, b: 255)), ("White", .white),
    ]

    /// Red, green, blue, white (each held for `dwellSeconds`), then back to how it was. Reports what the
    /// device answered at each step. The caller must make sure no heat cycle is running.
    public func selfTest(capability: LightingCapability, profileSlot: Int = 0, dwellSeconds: Double = 1.5) async -> LanternSelfTestReport {
        let before = await captureRestorePoint()
        var steps: [LanternSelfTestStep] = []
        var aborted = false
        for (label, color) in Self.selfTestColors {
            let req = LanternShowRequest(effect: .solid(colors: [color], inhaleReactive: false), capability: capability,
                                         timeoutSeconds: 600, turnOn: true, profileSlot: profileSlot, advanceFormat: false)
            do {
                let o = try await show(req)
                steps.append(LanternSelfTestStep(label: label, confirmation: o.confirmation, format: o.format, answer: Self.answer(o)))
                if o.confirmation == .failed { aborted = true }
            } catch {
                steps.append(LanternSelfTestStep(label: label, confirmation: .failed, format: nil,
                                                 answer: "The device refused: \((error as? TerpyError)?.userMessage ?? String(describing: error))"))
                aborted = true
            }
            if aborted { break }
            await sleeper(dwellSeconds)
        }
        var note: String
        do { note = try await restore(before) } catch { note = "Couldn't restore the lantern: \((error as? TerpyError)?.userMessage ?? String(describing: error))" }
        if aborted { note = "Stopped at the first refusal. " + note }
        return LanternSelfTestReport(steps: steps, restoreNote: note)
    }

    static func answer(_ o: LanternOutcome) -> String {
        let fmt = o.format?.displayName ?? "no format"
        switch o.confirmation {
        case .confirmed: return "Accepted as \(fmt); the device read the colour back."
        case .sentUnconfirmed: return "Accepted as \(fmt); the device won't let Terpy read the colour back, so check the lantern by eye."
        case .failed: return o.failure ?? "Refused."
        }
    }
}
