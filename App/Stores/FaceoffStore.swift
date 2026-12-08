import Foundation
import Observation
import SwiftUI
import UIKit
import TerpyKit

/// 1v1 Faceoffs (§7.8): adapts the device telemetry stream to `FaceoffSample`, runs TerpyKit's
/// match / round / bot engines, and persists rating, progress, normalizer peaks and the Ghost record.
///
/// Safety (§12.1): this store only OBSERVES the device. It never starts heat — the owner starts each
/// round from the device button or the live screen's Start button (which calls `DeviceStore.startHeat()`
/// from a direct tap). The only device write is the owner-confirmed Bot's Rules profile load.
///
/// One instance per app (`FaceoffHub`), so a match survives tab switches.
@MainActor
@Observable
final class FaceoffStore {

    enum Stage: Equatable {
        case lobby, preRound, countdown(Int), live, roundResult, matchResult
    }

    struct LiveState: Equatable {
        var phase: FaceoffRoundPhase = .waitingForHeat
        /// (seconds since the round screen opened, chamber °F) once heat started.
        var curve: [CGPoint] = []
        var level: Double = 0
        var tempF: Double = 0
        var targetF: Double = 0
        var heatStartedAt: Double?
        /// Wall-clock time the scored window opened (drives the bot's animation).
        var windowOpenedDate: Date?
        var windowOpenedAt: Double?
        var roundClock: Double = 0
        var pulls = 0
        /// R11: live hit time on the Proxy's direct sensor (0 on the adaptive path).
        var hitSeconds: Double = 0
        var hardPullWarnings = 0
        var linkNote: String?
        var cappedWindow = false
        /// N1 §2.1: no draw value for more than 2 s while heating — the Rip Meter says so.
        var drawMissing = false
    }

    struct MatchResult: Equatable {
        var outcome: MatchOutcome
        var rated: Bool
        var ratingBefore: Double
        var ratingAfter: Double
        var delta: Double
        var rankBefore: TerpRank
        var rankAfter: TerpRank
        var unlocks: [FaceoffUnlockItem]
        var newGhost: Bool
        var note: String?
        /// N3: the bot whose first win earned a trophy this match (nil = none).
        var trophyBotID: String? = nil
        /// N3: personal bests set across this match (one per kind; baselines included, the
        /// callout skips them).
        var personalBests: [PersonalBestEvent] = []

        var isRankUp: Bool { rankAfter.ladderIndex > rankBefore.ladderIndex }

        /// Opponents this match opened (the Ladder tier callout).
        var openedOpponentIDs: [String] {
            unlocks.compactMap { (item: FaceoffUnlockItem) -> String? in
                if case .opponent(let id) = item { return id }
                return nil
            }
        }
    }

    struct PresetLoad: Codable, Equatable {
        var preset: Preset
        var slot: Int
        /// What the device actually holds after the write (never-exceed and device limits applied).
        var appliedTempF: Double
        var appliedSeconds: Double
        var previousName: String
        var previousTempF: Double
        var previousSeconds: Double
    }

    // MARK: Content

    let roster: PersonaRoster
    private let scoringBase: ScoringConfig

    // MARK: Persisted

    private(set) var rating: TerpRating
    private(set) var progress: FaceoffProgress
    private(set) var peaks: [Double]
    private(set) var ghost: GhostRecord?
    private(set) var history: [FaceoffMatchSummary]
    /// N3 personal bests (TerpyKit `PersonalBests`), persisted in the faceoff archive.
    private(set) var personalBests: PersonalBests
    /// Real counted round scores, oldest first (last 20): the over/under line is their median.
    private(set) var countedRoundScores: [Double]
    /// Demo rounds' bests (memory only; never saved, never mixed with the real ones).
    @ObservationIgnored private var demoPersonalBests = PersonalBests()
    private var storedPrefs: FaceoffPrefs
    /// Saved on every change.
    var prefs: FaceoffPrefs {
        get { storedPrefs }
        set {
            guard newValue != storedPrefs else { return }
            storedPrefs = newValue
            archive.save(newValue, .prefs)
        }
    }

    // MARK: Match flow

    private(set) var stage: Stage = .lobby
    private(set) var match: FaceoffMatch?
    /// N4/N5: identifies the current match for Progression, the ledger and wagers (new on every `begin`).
    private(set) var matchID = UUID().uuidString
    /// Each finished round's target temperature, for the Flavor-band quests (N4).
    @ObservationIgnored private var roundTargetsF: [Int: Double] = [:]
    /// The match id `finishMatch` already booked (a second call for it does nothing).
    @ObservationIgnored private var finishedMatchID: String?
    private(set) var opponent: OpponentRound?
    private(set) var introLine: String?
    private(set) var lastRecord: FaceoffRoundRecord?
    private(set) var lastReport: RipReport?
    private(set) var lastBanter: String?
    private(set) var result: MatchResult?
    /// Plain note for the lobby after the app ended a wagered match on a lost connection.
    private(set) var abandonNote: String?
    private(set) var live = LiveState()

    // MARK: N3 moments

    /// Bests the last round set (the round result's callout).
    private(set) var lastRoundBests: [PersonalBestEvent] = []
    /// Bests set so far in this match, one per kind.
    private(set) var matchBests: [PersonalBestEvent] = []
    /// The last round's score reveal hasn't played yet (it plays once per round).
    private(set) var revealPending = false
    /// The match result's rank-up takeover hasn't been dismissed yet.
    private(set) var rankUpPending = false
    @ObservationIgnored private var matchBestEvents: [PersonalBestEvent] = []

    func markRevealDone() { revealPending = false }
    func acknowledgeRankUp() { rankUpPending = false }
    /// Demo mode only: the "Hold to draw" control.
    var demoHolding = false

    // Bot's Rules
    /// The preset loaded on the device for this match (nil = the owner's own profile).
    private(set) var loaded: PresetLoad?
    /// One restore record per slot Bot's Rules changed, holding that slot's own values from before
    /// its first load (N1 B1). Persisted so a relaunch can still put the owner's profile back.
    private(set) var restoreRecords: [Int: PresetLoad] = [:] {
        didSet { archive.save(restoreRecords.values.sorted { $0.slot < $1.slot }, .restoreRecords) }
    }
    /// The record to offer: the active slot's, else the lowest slot that has one.
    var restoreAvailable: PresetLoad? {
        restoreRecords[device.activeProfileID] ?? restoreRecords.keys.sorted().first.flatMap { restoreRecords[$0] }
    }
    private(set) var presetBusy = false
    var presetError: String?
    /// A result note for the pre-round card (UI only), e.g. a double-or-nothing that wasn't booked.
    var wagerNotice: String?

    // Calibration
    private(set) var calibration: DrawCalibration?
    private(set) var calibrationResult: DrawCalibration.Result?
    private(set) var calibrationError: String?

    // MARK: Plumbing

    private let model: AppModel
    private var device: DeviceStore { model.device }
    /// For the M10 wiring extension (`FaceoffStore+Wiring.swift`).
    var deviceStore: DeviceStore { model.device }
    var isScreenshotMode: Bool { model.screenshotMode }
    private let archive: FaceoffArchive
    @ObservationIgnored private var engine: FaceoffRoundEngine?
    @ObservationIgnored private var normalizer = DrawNormalizer()
    @ObservationIgnored private var hardWatch = HardPullWatch(threshold: 0.85)
    @ObservationIgnored private var synth = DemoDrawSynth()
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var liveStart = Date()
    @ObservationIgnored private var lastRaw = 0.0
    @ObservationIgnored private var lastDrawAt: Double?
    @ObservationIgnored private var disconnectedSince: Double?
    /// R11b: the previous direct pull flag, so the live `Pulls` counts pull starts instead of
    /// subtracting a recorder count that resets when a new heat cycle begins.
    @ObservationIgnored private var wasDirectPulling = false

    static let disconnectGraceSeconds = 15.0
    static let sampleInterval = Duration.milliseconds(50)

    init(model: AppModel) {
        self.model = model
        let archive = FaceoffArchive(inMemory: model.screenshotMode)
        self.archive = archive
        roster = Self.loadRoster()
        scoringBase = Self.loadScoring()
        rating = archive.load(TerpRating.self, .rating) ?? TerpRating()
        progress = archive.load(FaceoffProgress.self, .progress) ?? FaceoffProgress()
        peaks = archive.load([Double].self, .peaks) ?? []
        ghost = archive.load(GhostRecord.self, .ghost)
        history = archive.load([FaceoffMatchSummary].self, .history) ?? []
        personalBests = archive.load(PersonalBests.self, .personalBests) ?? PersonalBests()
        countedRoundScores = archive.load([Double].self, .countedScores) ?? []
        restoreRecords = Self.restoreDictionary(archive.load([PresetLoad].self, .restoreRecords))
        var prefs = archive.load(FaceoffPrefs.self, .prefs) ?? FaceoffPrefs()
        if model.screenshotMode { prefs.disclaimerSeen = true }
        storedPrefs = prefs
    }

    /// Re-read rating, progress, peaks, Ghost and history from disk after a backup restore or an
    /// app-data reset wrote the archive (N1 B9), so the next match can't overwrite the file with
    /// stale in-memory state. Not during a match.
    func reloadFromArchive() {
        rating = archive.load(TerpRating.self, .rating) ?? TerpRating()
        progress = archive.load(FaceoffProgress.self, .progress) ?? FaceoffProgress()
        peaks = archive.load([Double].self, .peaks) ?? []
        ghost = archive.load(GhostRecord.self, .ghost)
        history = archive.load([FaceoffMatchSummary].self, .history) ?? []
        personalBests = archive.load(PersonalBests.self, .personalBests) ?? PersonalBests()
        countedRoundScores = archive.load([Double].self, .countedScores) ?? []
        restoreRecords = Self.restoreDictionary(archive.load([PresetLoad].self, .restoreRecords))
    }

    // MARK: Resources

    private static func restoreDictionary(_ records: [PresetLoad]?) -> [Int: PresetLoad] {
        var out: [Int: PresetLoad] = [:]
        for r in records ?? [] { out[r.slot] = r }
        return out
    }

    /// `App/Resources/Faceoff/Personas.json` (grows without code changes, §7.8.6); falls back to
    /// the embedded roster if the file is missing or invalid.
    private static func loadRoster() -> PersonaRoster {
        if let url = Bundle.main.url(forResource: "Personas", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let roster = try? PersonaRoster.load(from: data), !roster.personas.isEmpty {
            return roster
        }
        return .builtIn
    }

    /// Optional `Scoring.json` override (full shape only, see M7-core handoff); embedded defaults otherwise.
    private static func loadScoring() -> ScoringConfig {
        if let url = Bundle.main.url(forResource: "Scoring", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let config = try? JSONDecoder().decode(ScoringConfig.self, from: data) {
            return config
        }
        return .default
    }

    var scoring: ScoringConfig {
        var s = scoringBase
        s.pullWarnThreshold = prefs.pullWarn
        return s
    }

    // MARK: Names, locks, records

    var disclaimer: String { roster.disclaimer }

    func name(_ persona: BotPersona) -> String {
        if let custom = prefs.renames[persona.id]?.trimmingCharacters(in: .whitespacesAndNewlines), !custom.isEmpty {
            return custom
        }
        return prefs.parodyAliases ? persona.parodyAlias : persona.displayName
    }

    func rename(_ id: String, to name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        prefs.renames[id] = trimmed.isEmpty ? nil : trimmed
    }

    func isUnlocked(_ persona: BotPersona) -> Bool { progress.isUnlocked(persona, roster: roster) }
    func isBeaten(_ persona: BotPersona) -> Bool { progress.beatenBotIDs.contains(persona.id) }
    func record(_ persona: BotPersona) -> HeadToHead { progress.records[persona.id] ?? HeadToHead() }

    var tiers: [Int] { Array(Set(roster.personas.map(\.tier))).sorted() }

    /// What a locked persona needs.
    func lockReason(_ persona: BotPersona) -> String {
        if persona.isFinalBoss { return "Beat every Tier 4 bot" }
        return "Beat every Tier \(persona.tier - 1) bot"
    }

    var opponentName: String {
        guard let match else { return "" }
        if let p = match.persona { return name(p) }
        return "Your ghost"
    }

    var todayChallenge: DailyChallenge {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return DailyChallenge.make(year: c.year ?? 2026, month: c.month ?? 1, day: c.day ?? 1, roster: roster)
    }

    var bestRoundScore: Int {
        Int((history.map(\.bestRoundScore).max() ?? 0).rounded())
    }

    /// Mirror the faceoff record into the Home "Today" strip.
    func syncHomeStats() {
        guard !model.screenshotMode, !history.isEmpty else { return }
        device.bestRipScore = bestRoundScore
        device.faceoffWins = history.filter { $0.outcome == .win }.count
        device.faceoffLosses = history.filter { $0.outcome == .loss }.count
    }

    // MARK: Starting a match

    /// Start a match. `botID` is required for Quick / Ladder / Steady Hand / Precision; Daily picks
    /// its own bot; Ghost races the stored best session.
    func begin(mode: FaceoffMode, botID: String? = nil) {
        cancelLoops()
        presetError = nil
        // A new match has not loaded a bot preset yet. The physical slot may still hold an old
        // one; `needsPresetLoad` + `heatSetupBlocker` make the owner resolve that before Round 1.
        loaded = nil
        wagerNotice = nil
        let hour = Calendar.current.component(.hour, from: Date())
        let config: FaceoffMatchConfig
        switch mode {
        case .daily:
            config = todayChallenge.matchConfig(localHour: hour)
        case .ghost:
            guard let ghost else { return }
            config = FaceoffMatchConfig(mode: .ghost, opponent: .ghost(ghost), difficulty: prefs.difficulty,
                                        rules: .yourRules, seed: UInt64.random(in: 1...UInt64.max), localHour: hour)
        default:
            guard let botID, let p = roster.persona(id: botID), isUnlocked(p) else { return }
            config = FaceoffMatchConfig(mode: mode, opponent: .bot(id: botID), difficulty: prefs.difficulty,
                                        rules: .yourRules, keepItClose: prefs.keepItClose,
                                        enduranceRules: prefs.enduranceRules && mode.baseRounds > 1,
                                        seed: UInt64.random(in: 1...UInt64.max), localHour: hour)
        }
        guard makeMatch(config) else { return }
        // R15 M6: a Faceoff round drops any one-cycle ramp arm instead of running it.
        device.faceoffRoundActive = true
        matchID = UUID().uuidString
        roundTargetsF = [:]
        result = nil
        lastRecord = nil
        lastReport = nil
        lastBanter = nil
        lastRoundBests = []
        matchBests = []
        matchBestEvents = []
        revealPending = false
        rankUpPending = false
        stage = .preRound
        activityMatchStarted()
    }

    @discardableResult
    private func makeMatch(_ config: FaceoffMatchConfig) -> Bool {
        guard var m = try? FaceoffMatch(config: config, roster: roster, scoring: scoring) else { return false }
        opponent = try? m.prepareRound()
        introLine = m.banter(.intro)
        match = m
        return true
    }

    /// Rules toggle (pre-round card, before round 1 only; Daily fixes its rules).
    var canChangeRules: Bool {
        guard let match else { return false }
        return match.rounds.isEmpty && match.config.mode != .daily && match.config.mode != .ghost
    }

    var rules: FaceoffRules { match?.config.rules ?? .yourRules }

    func setRules(_ rules: FaceoffRules) {
        guard canChangeRules, var config = match?.config, config.rules != rules else { return }
        config.rules = rules
        makeMatch(config)
        // Choosing Your Rules means the owner wants their own profile back. If a previous
        // Bot's Rules round is still on this slot, restore it now instead of heating the bot's temp.
        if rules == .yourRules, restoreRecords[device.activeProfileID] != nil {
            restoreProfile()
        }
    }

    /// The bot's preset for the coming round, mapped to M5's presets (Bot's Rules).
    var roundPreset: Preset? {
        guard let match, let persona = match.persona else { return nil }
        let id = opponent?.bot?.presetID ?? persona.preset(forRound: match.currentRound)
        return FaceoffPresetMap.preset(for: id)
    }

    /// Bot's Rules is chosen but this round's preset isn't on the active profile yet.
    var needsPresetLoad: Bool {
        guard rules == .botsRules, let p = roundPreset else { return false }
        guard let loaded else { return true }
        return loaded.slot != device.activeProfileID
            || loaded.preset.targetF != p.targetF
            || loaded.preset.durationS != p.durationS
    }

    /// Why the round cannot start yet because the heat settings would be wrong. nil = start.
    /// The round always heats the active device profile, so Bot's Rules must load its preset and
    /// Your Rules must not run on a profile a previous Bot's Rules match changed.
    /// R14: the round is self-contained. A ramp armed on the active slot would climb past the
    /// fixed round target, and the Ready bar offers the disarm itself.
    var rampArmedForRound: Bool { ProfilesHub.ramps(for: model).nextRamp != nil }

    var heatSetupBlocker: String? {
        // A ramp armed on the active slot makes the device climb past the round's fixed target.
        // Faceoff scores temperature adherence against that target, so the round would be wrong.
        if rampArmedForRound {
            return "A ramp is armed on profile \(device.activeProfileID + 1), so the heat will climb past the round target. Disarm it below to play this round."
        }
        switch rules {
        case .botsRules:
            guard let p = roundPreset else { return nil }
            if needsPresetLoad {
                return "Load \(p.name) on profile \(device.activeProfileID + 1) first. This round heats that profile, not the last bot's."
            }
        case .yourRules:
            if let r = restoreRecords[device.activeProfileID] {
                return "Profile \(r.slot + 1) still has Bot's Rules settings. Restore \(r.previousName) or choose Keep it before starting."
            }
        }
        return nil
    }

    /// Called only from the confirmation dialog's "Load" button (the owner confirmed).
    func confirmPresetLoad() {
        guard let preset = roundPreset, !presetBusy else { return }
        if let blocker = device.faceoffPresetBlocker { presetError = blocker; return }
        presetBusy = true
        presetError = nil
        // N1 B1: the "previous" values are this slot's own, captured at the moment of its first load.
        // A later load on the same slot keeps that original; a load on another slot gets its own record.
        let slotNow = device.activeProfileID
        let previous: (String, Double, Double) = restoreRecords[slotNow].map { ($0.previousName, $0.previousTempF, $0.previousSeconds) }
            ?? (device.activeProfile.name, Double(device.activeProfile.tempF), Double(device.activeProfile.seconds))
        Task {
            defer { presetBusy = false }
            do {
                let applied = try await device.loadFaceoffProfile(tempF: preset.targetF, seconds: preset.durationS)
                // Refresh the slots so the card shows what the device really holds (a never-exceed
                // cap or the device's own limit can turn 575 into 570).
                await device.reloadSlots()
                let chip = device.profiles.first { $0.id == applied.slot }
                let record = applied.slot == slotNow ? previous
                    : (restoreRecords[applied.slot].map { ($0.previousName, $0.previousTempF, $0.previousSeconds) } ?? previous)
                loaded = PresetLoad(preset: preset, slot: applied.slot,
                                    appliedTempF: Double(chip?.tempF ?? Int(applied.tempF.rounded())),
                                    appliedSeconds: Double(chip?.seconds ?? Int(applied.seconds.rounded())),
                                    previousName: record.0,
                                    previousTempF: record.1, previousSeconds: record.2)
                restoreRecords[applied.slot] = loaded
            } catch {
                presetError = (error as? TerpyError)?.userMessage ?? error.localizedDescription
            }
        }
    }

    /// Put the owner's own temperature and time back on the slot Bot's Rules changed. The slot is
    /// written directly, so the owner never has to make it active somewhere else first.
    func restoreProfile() {
        guard let r = restoreAvailable, !presetBusy else { return }
        if let blocker = device.faceoffPresetBlocker { presetError = blocker; return }
        presetBusy = true
        Task {
            defer { presetBusy = false }
            do {
                _ = try await device.loadFaceoffProfile(tempF: r.previousTempF, seconds: r.previousSeconds,
                                                        slot: r.slot)
                await device.reloadSlots()
                restoreRecords[r.slot] = nil
                if loaded?.slot == r.slot { loaded = nil }
                presetError = nil
            } catch {
                presetError = (error as? TerpyError)?.userMessage ?? error.localizedDescription
            }
        }
    }

    func dismissRestore() {
        if let r = restoreAvailable { restoreRecords[r.slot] = nil }
    }

    // MARK: Round flow

    /// Pre-round "Ready": 3-2-1 with haptics, then the live screen (the owner then starts heat).
    func startCountdown() {
        guard match != nil, stage == .preRound else { return }
        if let blocker = heatSetupBlocker {
            presetError = blocker
            return
        }
        countdownTask?.cancel()
        stage = .countdown(3)
        FeedbackCenter.send(.firmTouch)
        countdownTask = Task { [weak self] in
            for n in [2, 1] {
                try? await Task.sleep(for: .seconds(1))
                guard let self, !Task.isCancelled else { return }
                self.stage = .countdown(n)
                FeedbackCenter.send(.firmTouch)
            }
            try? await Task.sleep(for: .seconds(1))
            guard let self, !Task.isCancelled else { return }
            FeedbackCenter.send(.matchRoundStart)
            self.startLive()
        }
    }

    /// Countdown "Back": return to the pre-round card without leaving the match, so nothing is
    /// forfeited. (UI-facing; starts nothing and touches no device.)
    func cancelCountdown() {
        guard case .countdown = stage else { return }
        countdownTask?.cancel()
        countdownTask = nil
        stage = .preRound
    }

    private var roundIntent: FaceoffProfileIntent {
        if rules == .botsRules, let p = roundPreset {
            // Score against what the device really holds. The bot's requested temp is the fallback
            // before the load (start is blocked then), but never the stale previous round's preset.
            let applied: Double? = (loaded?.slot == device.activeProfileID) ? loaded?.appliedTempF : nil
            return FaceoffProfileIntent(targetTempF: applied ?? p.targetF)
        }
        return FaceoffProfileIntent(targetTempF: Double(device.activeProfile.tempF))
    }

    private func startLive() {
        let intent = roundIntent
        engine = FaceoffRoundEngine(intent: intent)
        normalizer = DrawNormalizer(peaks: peaks)
        hardWatch = HardPullWatch(threshold: scoring.pullWarnThreshold,
                                  minOverSeconds: scoring.controlPenalty.minOverSeconds)
        live = LiveState(targetF: intent.targetTempF)
        liveStart = Date()
        lastDrawAt = nil   // round clock restarts at 0
        wasDirectPulling = device.heat.isDrawing
        disconnectedSince = nil
        demoHolding = false
        stage = .live
        activityUpdate("Round \(match?.currentRound ?? 1) · live")
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                guard await self.tick() else { return }
                try? await Task.sleep(for: Self.sampleInterval)
            }
        }
    }

    /// One telemetry sample → round engine. Returns false once the round has resolved.
    private func tick() async -> Bool {
        guard stage == .live, engine != nil else { return false }
        let t = Date().timeIntervalSince(liveStart)
        guard let state = device.faceoffHeatState else {
            // Link down: skip samples; resolve the round after a grace period if it was under way.
            if disconnectedSince == nil { disconnectedSince = t }
            live.linkNote = "Waiting for the device…"
            if let since = disconnectedSince, t - since > Self.disconnectGraceSeconds {
                // A wagered match the app can't continue is abandoned: the stake comes back, no rating change.
                if abandonForLinkLoss() { return false }
                if let phase = engine?.phase, phase != .waitingForHeat {
                    engine?.finish(at: t)
                    finishRound()
                    return false
                }
            }
            return true
        }
        disconnectedSince = nil
        live.linkNote = nil

        let direct = !device.isDemo && device.drawSensorMode == .direct01
        let raw: Double
        var gotDraw = true
        var directLevel: Double?
        if device.isDemo {
            raw = synth.sample(time: t, holding: demoHolding)
        } else if direct {
            // R11: the Proxy path uses the same detector as the Dab meter. `faceoffDraw()`'s
            // adaptive normalizer treats the Proxy's pinned 0-1 inhale reading as a maximum, so
            // pulls either scored at full strength or were absorbed into the baseline.
            raw = device.latestDrawRaw ?? lastRaw
            directLevel = device.heat.drawLevel
            gotDraw = device.latestDrawAt.map { Date().timeIntervalSince($0) < 2 } ?? false
        } else if let r = await device.faceoffDraw() {
            raw = r
        } else {
            raw = lastRaw
            gotDraw = false
        }
        guard stage == .live, var engine = self.engine else { return false }
        lastRaw = raw
        if gotDraw { lastDrawAt = t }
        let drawMissing = state.isInCycle && t - (lastDrawAt ?? (live.heatStartedAt ?? t)) > 2
        if live.drawMissing != drawMissing { live.drawMissing = drawMissing }
        let tempF = device.heaterF
        let directPulling: Bool? = direct ? device.heat.isDrawing : nil
        let sample = FaceoffSample(time: t, tempF: tempF, drawRaw: raw, state: state,
                                   drawLevel: directLevel,
                                   drawPulling: directPulling)
        let events = engine.ingest(sample)
        self.engine = engine

        if direct {
            let drawing = device.heat.isDrawing
            // Count pull starts whenever the device is in a cycle. The home meter counts via
            // InhaleMeter during ready/active/fading; gating on engine.phase == .live hid real
            // pulls before the scored window opened (preheat/ready edge) in faceoffs.
            if drawing, !wasDirectPulling, state.isInCycle { live.pulls += 1 }
            wasDirectPulling = drawing
            live.level = device.heat.drawLevel
            live.hitSeconds = device.heat.drawSeconds
        } else {
            let out = normalizer.update(raw: raw, time: t)
            live.level = out.level
            live.hitSeconds = 0
            if out.pullEnded { live.pulls += 1 }
            if state.isInCycle, hardWatch.update(level: out.level, time: t) {
                live.hardPullWarnings += 1
                FeedbackCenter.send(.refused)   // MinceWare's "ease off" haptic; no banner without heat
            }
        }
        live.tempF = tempF
        live.phase = engine.phase
        live.roundClock = engine.roundClock
        for e in events {
            switch e {
            case .heatStarted(let at): live.heatStartedAt = at
            case .windowOpened(let at, let capped):
                live.windowOpenedAt = at
                live.windowOpenedDate = Date()
                live.cappedWindow = capped
                FeedbackCenter.send(.touchDown)
            default: break
            }
        }
        if live.heatStartedAt != nil {
            live.curve.append(CGPoint(x: t, y: tempF))
            if live.curve.count > 900 { live.curve.removeFirst(live.curve.count - 900) }
        }
        if engine.phase == .finished {
            finishRound()
            return false
        }
        return true
    }

    /// The bot's animated meter / ghost temperature at `date` (from `BotPerformanceScript`).
    func botLevel(at date: Date) -> Double {
        guard let script = opponent?.bot?.script, let open = live.windowOpenedDate else { return 0 }
        return script.drawLevel(at: date.timeIntervalSince(open))
    }

    func botTempF(at date: Date) -> Double? {
        guard let script = opponent?.bot?.script else { return nil }
        guard let open = live.windowOpenedDate else { return nil }
        return script.tempF(at: min(date.timeIntervalSince(open), script.windowSeconds))
    }

    /// The bot's full ghost curve for the window (drawn faintly behind its live point).
    func botCurve(points: Int = 60) -> [CGPoint] {
        guard let script = opponent?.bot?.script, script.windowSeconds > 0 else { return [] }
        return (0...points).map { i in
            let t = script.windowSeconds * Double(i) / Double(points)
            return CGPoint(x: t, y: script.tempF(at: t))
        }
    }

    /// Owner's "End round now" (e.g. they stopped early). Scores what was captured.
    func endRoundNow() {
        guard stage == .live, engine != nil else { return }
        engine?.finish(at: Date().timeIntervalSince(liveStart))
        finishRound()
    }

    private func finishRound() {
        loop?.cancel()
        loop = nil
        demoHolding = false
        guard var match = self.match, let engine = self.engine else { return }
        let report = engine.report(config: scoring, priorPeaks: peaks, normalizeHeat: match.normalizeHeat)
        guard let record = try? match.submitPlayerRound(report.breakdown, counted: report.gate.counted) else { return }
        peaks = Array(report.drawPeaks.suffix(30))
        archive.save(peaks, .peaks)
        self.match = match
        self.engine = nil
        lastReport = report
        lastRecord = record
        roundTargetsF[record.round] = live.targetF
        lastBanter = match.reactionBanter()
        trackPersonalBests(record, match: match)
        if record.playerCounted, !device.isDemo {
            countedRoundScores = Array((countedRoundScores + [record.playerScore]).suffix(20))
            archive.save(countedRoundScores, .countedScores)
        }
        revealPending = true
        roundScored(record, roundStartedAt: liveStart, heatRan: live.heatStartedAt != nil)
        FeedbackCenter.send(record.winner == .player ? .matchWin : .matchLoss)
        stage = .roundResult
    }

    /// From the round result: next round, or the match result.
    func continueAfterRound() {
        guard stage == .roundResult, var match = self.match else { return }
        if match.isFinished {
            finishMatch()
        } else {
            opponent = try? match.prepareRound()
            self.match = match
            stage = .preRound
            activityUpdate("Round \(match.currentRound) · get ready")
        }
    }

    private func finishMatch() {
        guard let match = self.match, let outcome = match.outcome, finishedMatchID != matchID else { return }
        device.faceoffRoundActive = false
        finishedMatchID = matchID
        let before = rating.rating
        let rankBefore = rating.rank
        var delta = 0.0
        if match.config.mode.isRated {
            delta = rating.apply(match: match, dayKey: Self.dayKey())
        }
        let trophiesBefore = progress.trophies.count
        let unlocks = progress.record(match, roster: roster)
        let trophyBotID: String? = progress.trophies.count > trophiesBefore ? progress.trophies.last : nil
        var note: String?
        if !match.isRatedEligible, match.config.mode.isRated {
            note = "Unrated: every round has to be a full cycle (at least 20 s and 450 °F)."
        } else if delta == 0, match.isRatedEligible, outcome == .win {
            note = "Daily rating gain cap reached. Wins still count for unlocks."
        }

        // Ghost: keep the best counted best-of-3 run.
        var newGhost = false
        if [.quick, .ladder, .daily].contains(match.config.mode), match.rounds.allSatisfy(\.playerCounted) {
            let mean = FaceoffStats.mean(match.rounds.map(\.player.total))
            let best = ghost.map { FaceoffStats.mean($0.breakdowns.map(\.total)) } ?? -1
            if mean > best {
                let label = "Your best · \(Date().formatted(date: .abbreviated, time: .omitted))"
                ghost = GhostRecord(label: label, breakdowns: match.rounds.map(\.player))
                archive.save(ghost, .ghost)
                newGhost = true
            }
        }

        let summary = FaceoffMatchSummary(
            date: Date(), mode: match.config.mode, opponentID: match.persona?.id, opponentName: opponentName,
            outcome: outcome, playerWins: match.playerWins, opponentWins: match.opponentWins,
            bestRoundScore: match.rounds.map(\.playerScore).max() ?? 0, ratingDelta: delta,
            rated: match.isRatedEligible && match.config.mode.isRated)
        history.insert(summary, at: 0)
        if history.count > 100 { history.removeLast(history.count - 100) }

        archive.save(rating, .rating)
        archive.save(progress, .progress)
        archive.save(history, .history)
        syncHomeStats()

        result = MatchResult(outcome: outcome, rated: summary.rated, ratingBefore: before,
                             ratingAfter: rating.rating, delta: delta, rankBefore: rankBefore,
                             rankAfter: rating.rank, unlocks: unlocks, newGhost: newGhost, note: note,
                             trophyBotID: trophyBotID, personalBests: matchBests)
        rankUpPending = result?.isRankUp ?? false
        lastBanter = match.reactionBanter()
        // N4/N5: XP, Terps and any wager are decided and booked before the result screen shows.
        RewardsHub.coordinator(for: model).matchFinished(match, matchID: matchID, endedAt: Date(), ratingBefore: before,
                                                         rankBefore: rankBefore, rankAfter: rating.rank,
                                                         roundTargetsF: roundTargetsF)
        if outcome == .win { FeedbackCenter.send(.matchWin) }
        activityMatchEnded(outcome)
        stage = .matchResult
    }

    /// Same opponent and mode again.
    func rematch() {
        guard let config = match?.config else { return }
        switch config.opponent {
        case .bot(let id): begin(mode: config.mode, botID: id)
        case .ghost: begin(mode: .ghost)
        }
    }

    /// The link stayed down past the grace period during a match with an open wager (§6.3): the app ends the
    /// match, the stake is returned and the rating is untouched. False when there is no open wager.
    private func abandonForLinkLoss() -> Bool {
        guard match != nil, stage != .matchResult,
              EconomyHub.store(for: model).openWager(matchID: matchID) != nil else { return false }
        RewardsHub.coordinator(for: model).matchAbandoned(matchID: matchID, reason: .linkLoss)
        abandonNote = "The connection to your device dropped, so the match ended. Your stake was returned and your rating didn't change."
        quit()
        return true
    }

    func dismissAbandonNote() { abandonNote = nil }

    /// Leave the match (no rating change). Bot's Rules keeps its restore offer in the lobby.
    func quit() {
        device.faceoffRoundActive = false
        if match != nil, stage != .matchResult {
            activityMatchEnded(nil)
            // N5: leaving a wagered match forfeits the stake (no-op without an open wager).
            RewardsHub.coordinator(for: model).matchAbandoned(matchID: matchID, reason: .quit)
        }
        cancelLoops()
        match = nil
        opponent = nil
        engine = nil
        loaded = nil
        stage = .lobby
    }

    private func cancelLoops() {
        loop?.cancel()
        loop = nil
        countdownTask?.cancel()
        countdownTask = nil
    }

    // MARK: Calibration (§7.1 step 4)

    func startCalibration() {
        cancelCalibrationLoop()
        calibration = DrawCalibration()
        calibrationResult = nil
        calibrationError = nil
        demoHolding = false
        demoAutoPullTask?.cancel()
        synth.reset()   // a pull left over from a Demo round must not leak into the rest stage
        let start = Date()
        calStart = start
        calLoop = Task { [weak self] in
            var reads = 0
            while !Task.isCancelled {
                guard let self, var cal = self.calibration else { return }
                let t = Date().timeIntervalSince(start)
                // Advance the clock even without a sample so a silent sensor still times out.
                cal.tick(time: t)
                let raw: Double?
                if self.device.isDemo {
                    raw = self.synth.sample(time: t, holding: self.demoHolding)
                } else {
                    raw = await self.device.readFaceoffDraw()
                }
                guard !Task.isCancelled, self.calibration != nil else { return }
                if let raw {
                    reads += 1
                    cal.ingest(time: t, raw: raw)
                } else if reads == 0, t > 8 {
                    self.calibrationError = "Terpy can't read the draw sensor. Check the connection and try again."
                    self.calibration = nil
                    FeedbackCenter.send(.error)
                    return
                }
                self.calibration = cal
                if cal.stage == .done, let r = cal.result {
                    self.peaks = r.peaks
                    self.archive.save(r.peaks, .peaks)
                    self.prefs.calibratedAt = Date()
                    self.calibrationResult = r
                    FeedbackCenter.send(.confirmed)
                    return
                }
                if cal.stage == .failed {
                    self.demoHolding = false
                    self.demoAutoPullTask?.cancel()
                    FeedbackCenter.send(.error)
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func stopCalibration() {
        cancelCalibrationLoop()
        demoAutoPullTask?.cancel()
        demoAutoPulling = false
        calibration = nil
        demoHolding = false
    }

    /// Demo only: takes the remaining calibration pulls for you (1.4 s hold, 1.2 s release each),
    /// so calibration can be checked without a press-and-hold gesture.
    func demoAutoPull() {
        guard device.isDemo, calibration?.stage == .pulls else { return }
        demoAutoPullTask?.cancel()
        demoAutoPulling = true
        demoAutoPullTask = Task { [weak self] in
            defer { self?.demoAutoPulling = false }
            while !Task.isCancelled {
                guard let self, let cal = self.calibration, cal.stage == .pulls else { return }
                self.demoHolding = true
                try? await Task.sleep(for: .milliseconds(1400))
                guard !Task.isCancelled else { return }
                self.demoHolding = false
                try? await Task.sleep(for: .milliseconds(1200))
            }
        }
    }

    private(set) var demoAutoPulling = false

    @ObservationIgnored private var demoAutoPullTask: Task<Void, Never>?

    /// Seconds left in the "don't draw" rest stage.
    func calibrationRestRemaining(at date: Date) -> Double {
        calibration?.restRemaining(at: date.timeIntervalSince(calStart)) ?? 0
    }

    @ObservationIgnored private var calStart = Date()
    @ObservationIgnored private var calLoop: Task<Void, Never>?
    private func cancelCalibrationLoop() { calLoop?.cancel(); calLoop = nil }

    // MARK: Personal bests (N3 §4.1)

    /// Fold one scored round into the persisted bests (quality-gated rounds only, in TerpyKit).
    private func trackPersonalBests(_ record: FaceoffRoundRecord, match: FaceoffMatch) {
        var botID: String?
        if case .bot(let id) = match.config.opponent { botID = id }
        // A Demo round never touches the saved bests: it folds into a throwaway in-memory copy.
        let demo = device.isDemo
        var bests = demo ? demoPersonalBests : personalBests
        let events = bests.update(round: record, mode: match.config.mode, botID: botID)
        if demo { demoPersonalBests = bests } else { personalBests = bests }
        lastRoundBests = events
        // Saved for every counted round: the clean-streak counter moves even without a new best.
        if record.playerCounted, !demo { archive.save(personalBests, .personalBests) }
        guard !events.isEmpty else { return }
        matchBestEvents += events
        matchBests = PersonalBests.collapse(matchBestEvents)
    }

    static func dayKey(_ date: Date = Date()) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// The app's single `FaceoffStore` (created on first use; the 1v1 tab and Settings share it).
@MainActor
enum FaceoffHub {
    private static var shared: FaceoffStore?
    /// The store if it has been created (doesn't create one; used by BackgroundServices for the rank).
    static var existing: FaceoffStore? { shared }

    static func store(for model: AppModel) -> FaceoffStore {
        if let shared { return shared }
        let s = FaceoffStore(model: model)
        shared = s
        return s
    }
}
