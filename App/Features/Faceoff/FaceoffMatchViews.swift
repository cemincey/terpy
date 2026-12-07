import SwiftUI
import TerpyKit

// MARK: - Leaving a match

/// Every way out of a match asks first (v2 R1 A3): leaving forfeits an open wager and does not stop a
/// running heat cycle, so the dialog says both, and offers Stop. `settled` is true once the match is
/// over (the wager was already paid), so only the heating warning applies.
struct QuitMatchDialog: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    var store: FaceoffStore
    var settled = false

    private var heating: Bool { model.device.phase.isRunning }

    private var stake: Int {
        guard !settled, let wager = EconomyHub.store(for: model).openWager(matchID: store.matchID) else { return 0 }
        return wager.stake + (wager.prop?.stake ?? 0)
    }

    private var message: String {
        var parts: [String] = []
        if heating { parts.append("Your device may still be heating: leaving the match does not stop it.") }
        if stake > 0 { parts.append("Your \(stake)-Terp wager is forfeited.") }
        if parts.isEmpty { parts.append(settled ? "Back to the 1v1 lobby." : "No rating change.") }
        return parts.joined(separator: " ")
    }

    func body(content: Content) -> some View {
        content.confirmationDialog(settled ? "Leave the results?" : "Leave this match?",
                                   isPresented: $isPresented, titleVisibility: .visible) {
            if heating {
                Button("Stop heat and leave", role: .destructive) {
                    model.device.stopHeat(source: .faceoff)
                    store.quit()
                }
            }
            Button(heating ? "Leave, keep heating" : (settled ? "Leave" : "Leave match"), role: .destructive) {
                store.quit()
            }
            Button(settled ? "Stay" : "Keep playing", role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

extension View {
    func quitMatchDialog(isPresented: Binding<Bool>, store: FaceoffStore, settled: Bool = false) -> some View {
        modifier(QuitMatchDialog(isPresented: isPresented, store: store, settled: settled))
    }
}

// MARK: - Pre-round card (§7.8.2)

struct FaceoffPreRoundView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: FaceoffStore
    @State private var confirmLoad = false
    @State private var confirmQuit = false
    @State private var wagerDraft = WagerDraft()
    @State private var askAboutStake = false
    @State private var readyNote: String?

    var body: some View {
        if let match = store.match {
            content(match)
                .safeAreaInset(edge: .bottom, spacing: 0) { readyBar }
                .quitMatchDialog(isPresented: $confirmQuit, store: store)
        }
    }

    private var stakeDialogTitle: String {
        "Place your \(wagerDraft.stake)-Terp wager?"
    }

    private func content(_ match: FaceoffMatch) -> some View {
        let p = theme.palette
        let dev = model.device
        return TScreen(id: "faceoff.preround", title: "Round \(match.currentRound)",
                subtitle: "\(match.config.mode.title) · \(match.maxRounds == 1 ? "one round" : "best of \(match.maxRounds)")", mode: .laboratory) {
            scoreLine(match)

            TCard(sticker: true, stickerShadow: p.accent2) {
                HStack(spacing: Space.m) {
                    if let persona = match.persona {
                        PersonaEmblem(persona: persona, size: 60)
                    } else {
                        Image(systemName: "figure.walk.motion")
                            .font(.largeTitle.weight(theme.symbolWeight))
                            .foregroundStyle(p.accentText)
                            .frame(width: 60, height: 60)
                    }
                    VStack(alignment: .leading, spacing: theme.space.captionGap) {
                        Text(store.opponentName)
                            .font(theme.type.title)
                            .foregroundStyle(p.textPrimary)
                        Text(match.persona?.title ?? (store.ghost?.label ?? "Your best session"))
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                }
                if let line = match.rounds.isEmpty ? store.introLine : store.lastBanter {
                    Text("“\(line)”")
                        .font(theme.type.body.italic())
                        .foregroundStyle(p.textPrimary)
                }
                if match.persona != nil {
                    Text("\(match.config.difficulty.label) difficulty\(match.config.keepItClose ? " · keep it close" : "")")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)

            if match.persona != nil { rulesCard(match) }

            profileCard(dev)
            HeatLimitsInline()
            restoreCard()

            if let notice = store.wagerNotice {
                TNote(notice, tone: .warning) { store.wagerNotice = nil }
            }
            HouseWagerCard(store: store, draft: $wagerDraft)   // N5 §6.3: stake + prop bet (hidden for Ghost / Keep it close / House off)

            if !dev.isConnected {
                TCard {
                    Label("No device connected", systemImage: "antenna.radiowaves.left.and.right.slash")
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                    OfflineActions(message: "Connect your Proxy or turn on Demo mode to play a round.", allowClaim: false)
                }
            }

            TButton("Quit match", systemImage: "xmark", fullWidth: true) { confirmQuit = true }
                .accessibilityIdentifier("faceoff.quit")
        }
    }

    private func profileCard(_ dev: DeviceStore) -> some View {
        let p = theme.palette
        return TCard {
            Text("Your profile")
                .font(theme.type.caption.weight(.semibold))
                .foregroundStyle(p.textSecondary)
            let prof = dev.activeProfile
            if store.rules == .botsRules, let loaded = store.loaded {
                Text("\(loaded.preset.name) · \(Int(loaded.appliedTempF)) °F · \(Int(loaded.appliedSeconds)) s on profile \(loaded.slot + 1)")
                    .font(theme.type.body.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
                if abs(loaded.appliedTempF - loaded.preset.targetF) >= 1 {
                    Text("Requested \(Int(loaded.preset.targetF)) °F. Your never-exceed setting or the device capped it at \(Int(loaded.appliedTempF)) °F.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            } else {
                Text("\(prof.name) · \(prof.tempF) °F · \(prof.seconds) s")
                    .font(theme.type.body.weight(.semibold))
                    .foregroundStyle(p.textPrimary)
            }
            Text("When you're ready, Terpy counts down. Then you start the heat (device button or Start). The scored window opens when the chamber is up to temperature.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
        }
    }

    @ViewBuilder
    private func restoreCard() -> some View {
        let p = theme.palette
        if store.rules == .yourRules, let restore = store.restoreAvailable {
            TCard {
                Label("Profile \(restore.slot + 1) still has Bot's Rules settings", systemImage: "arrow.uturn.backward.circle")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Text("Put back \(restore.previousName): \(Int(restore.previousTempF)) °F, \(Int(restore.previousSeconds)) s. Your Rules heats this profile, so restore it or keep the bot's settings before starting.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                AdaptiveRow(spacing: Space.s) {
                    TButton(store.presetBusy ? "Restoring." : "Restore my profile", systemImage: "arrow.uturn.backward",
                            kind: .primary, fullWidth: true) { store.restoreProfile() }
                        .disabled(store.presetBusy)
                    TButton("Keep it", fullWidth: true) { store.dismissRestore() }
                        .disabled(store.presetBusy)
                }
                if let e = store.presetError {
                    TNote(e, tone: .error) { store.presetError = nil }
                }
            }
        }
    }

    /// Pinned: Ready is always on screen, with the reason when it's off.
    private var readyBar: some View {
        let dev = model.device
        let blocker = store.heatSetupBlocker
        return VStack(spacing: Space.s) {
            if let readyNote {
                TNote(readyNote, tone: .error) { self.readyNote = nil }
            }
            TButton("Ready", systemImage: "flag.checkered", kind: .primary, fullWidth: true) { readyTapped() }
                .disabled(!dev.isConnected || store.presetBusy || blocker != nil)
                .accessibilityIdentifier("faceoff.ready")
            if !dev.isConnected {
                DisabledReason("Connect your Proxy or use Demo mode to play a round.")
            } else if store.presetBusy {
                DisabledReason("Loading the profile. Ready unlocks when it's done.")
            } else if let blocker {
                DisabledReason(blocker)
                if store.rampArmedForRound {
                    TButton("Disarm the ramp", systemImage: "scissors", fullWidth: true) {
                        ProfilesHub.ramps(for: model).disarm()
                        FeedbackCenter.send(.confirmed)
                    }
                    .accessibilityHint("Removes the ramp from the active profile so the round holds its target")
                }
            }
        }
        .pinnedBar()
        .confirmationDialog(stakeDialogTitle, isPresented: $askAboutStake, titleVisibility: .visible) {
            Button("Place wager and start") { placeThenStart() }
            Button("Start without a wager") { store.startCountdown() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It isn't booked yet. Without placing it, this match runs with no wager and nothing is staked.")
        }
    }

    private func readyTapped() {
        readyNote = nil
        if HouseWagerCard.unplacedStake(wagerDraft, store: store, model: model) != nil {
            askAboutStake = true
        } else {
            store.startCountdown()
        }
    }

    private func placeThenStart() {
        if let refusal = HouseWagerCard.place(wagerDraft, store: store, model: model) {
            readyNote = "The wager wasn't placed: \(refusal) Nothing was charged and the match hasn't started."
        } else {
            store.startCountdown()
        }
    }

    private func scoreLine(_ match: FaceoffMatch) -> some View {
        let p = theme.palette
        return HStack {
            Text("You \(match.playerWins)")
            Spacer()
            Text("\(match.opponentWins) \(store.opponentName)")
                .lineLimit(1)
        }
        .font(theme.type.numerals)
        .foregroundStyle(p.textPrimary)
        .padding(.horizontal, Space.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Score: you \(match.playerWins), \(store.opponentName) \(match.opponentWins)")
    }

    private func rulesCard(_ match: FaceoffMatch) -> some View {
        let p = theme.palette
        return TCard {
            Text("Rules")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            TSegmented([FaceoffRules.yourRules, .botsRules], selection: Binding(
                get: { store.rules }, set: { store.setRules($0) }), groupLabel: "Rules") { $0 == .yourRules ? "Your Rules" : "Bot's Rules" }
                .disabled(!store.canChangeRules)
            if store.rules == .yourRules {
                Text("Play your own profile. A heat-difficulty factor evens out hot and gentle profiles, so technique decides it.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            } else if let preset = store.roundPreset {
                Text("\(store.opponentName) plays \(preset.name): \(Int(preset.targetF)) °F for \(Int(preset.durationS)) s.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
                if store.needsPresetLoad {
                    TButton(store.presetBusy ? "Loading…" : "Load \(preset.name) on profile \(model.device.activeProfileID + 1)…",
                            systemImage: "square.and.arrow.down", fullWidth: true) {
                        confirmLoad = true
                    }
                    .disabled(store.presetBusy || !model.device.canLoadFaceoffPreset)
                    if let blocker = model.device.faceoffPresetBlocker {
                        DisabledReason(blocker)
                    }
                    Text("Or skip it and play the bot's rules on your current profile (temperature adherence is then judged against it).")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                } else {
                    Label("Loaded on profile \(store.loaded.map { $0.slot + 1 } ?? 0)", systemImage: "checkmark.circle.fill")
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(p.success)
                }
            }
            if !store.canChangeRules, match.config.mode == .daily {
                Text("Today's challenge fixes the rules.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            if match.config.mode == .daily { DailyReplayNote() }
            if let e = store.presetError {
                TNote(e, tone: .error) { store.presetError = nil }
            }
        }
        .confirmationDialog(confirmTitle, isPresented: $confirmLoad, titleVisibility: .visible) {
            Button("Load preset") { store.confirmPresetLoad() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    private var confirmTitle: String { "Change profile \(model.device.activeProfileID + 1)?" }

    private var confirmMessage: String {
        let prof = model.device.activeProfile
        guard let preset = store.roundPreset else { return "" }
        return "\(prof.name): \(prof.tempF) °F, \(prof.seconds) s → \(preset.name): \(Int(preset.targetF)) °F, \(Int(preset.durationS)) s. Terpy doesn't start heat; you can restore your settings after the match."
    }
}

// MARK: - 3-2-1

struct FaceoffCountdownView: View {
    @Environment(\.theme) private var theme
    var store: FaceoffStore
    var value: Int

    var body: some View {
        let p = theme.palette
        VStack(spacing: Space.xl) {
            Spacer()
            Text("\(value)")
                .font(theme.surface == .plate ? theme.type.numeralsHero : theme.type.celebration)
                .scaleEffect(theme.featureMoves ? 2.4 : 1)
                .foregroundStyle(p.accentText)
                .contentTransition(theme.motion.stepped == nil && !theme.reduceMotion ? .numericText(countsDown: true) : .identity)
                .id(value)
                .transition(theme.featureTransition(.scale.combined(with: .opacity)))
                .accessibilityLabel("\(value)")
            Text("Get ready. You start the heat when it hits go.")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
                .multilineTextAlignment(.center)
            Spacer()
            // Back to the pre-round card: nothing is forfeited and the match stays open.
            TButton("Back", systemImage: "chevron.left") { store.cancelCountdown() }
                .accessibilityLabel("Cancel the countdown and go back")
                .accessibilityIdentifier("faceoff.countdown.back")
                .padding(.bottom, Space.xl)
        }
        .padding(.horizontal, theme.space.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        // N3 §4.3: one tick per number, and one spoken number for VoiceOver.
        .onAppear {
            MomentFeedback.countdownTick()
            AccessibilityNotification.Announcement("Get ready. \(value)").post()
        }
        .onChange(of: value) { _, now in
            MomentFeedback.countdownTick()
            AccessibilityNotification.Announcement("\(now)").post()
        }
    }
}

// MARK: - Live split screen

struct FaceoffLiveView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: FaceoffStore
    @State private var confirmQuit = false

    var body: some View {
        let p = theme.palette
        let live = store.live
        let dev = model.device
        ScrollView {
            VStack(spacing: theme.space.rowGap) {
                // Quit and End round live at the top of the page, a whole screen away from Stop.
                roundActions(live)
                botHalf
                Rectangle().fill(p.stroke).frame(height: max(theme.shape.hairline, 1))
                    .accessibilityHidden(true)
                youHalf(live)
            }
            .padding(.horizontal, theme.space.margin)
            .padding(.vertical, Space.m)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) { controls(live, dev) }
        .quitMatchDialog(isPresented: $confirmQuit, store: store)
        // N3: say the phase out loud when it changes (VoiceOver otherwise misses "Window open").
        .onChange(of: live.phase) { _, phase in
            AccessibilityNotification.Announcement(Self.spoken(phase, capped: live.cappedWindow)).post()
        }
        .onChange(of: live.linkNote) { _, note in
            if let note { AccessibilityNotification.Announcement(note).post() }
        }
    }

    private func roundActions(_ live: FaceoffStore.LiveState) -> some View {
        AdaptiveRow(spacing: Space.s) {
            TButton("End round", systemImage: "flag.fill", kind: .chip, fullWidth: true) { store.endRoundNow() }
                .disabled(live.phase == .waitingForHeat)
                .accessibilityHint(live.phase == .waitingForHeat ? "Available once the heat has started." : "Scores the round now.")
                .accessibilityIdentifier("faceoff.endRound")
            TButton("Quit", systemImage: "xmark", kind: .chip, fullWidth: true) { confirmQuit = true }
                .accessibilityIdentifier("faceoff.quit")
        }
    }

    private var botHalf: some View {
        let p = theme.palette
        return TCard(stickerShadow: p.accent2) {
            HStack(spacing: Space.m) {
                if let persona = store.match?.persona {
                    PersonaEmblem(persona: persona, size: 40)
                } else {
                    Image(systemName: "figure.walk.motion").font(theme.type.title).foregroundStyle(p.accentText)
                }
                Text(store.opponentName)
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Spacer()
                Text(store.live.windowOpenedAt == nil ? "Waiting for your window" : "Live")
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(p.textSecondary)
            }
            if store.opponent?.bot != nil {
                TimelineView(.animation(minimumInterval: theme.motion.stepped == nil ? MotionCadence.frame : 0.12)) { ctx in
                    let level = store.botLevel(at: ctx.date)
                    VStack(alignment: .leading, spacing: Space.s) {
                        RipMeter(level: level, warnAt: store.scoring.pullWarnThreshold, label: "\(store.opponentName)'s draw")
                        TempCurve(points: botPoints(ctx.date), ghost: store.botCurve(),
                                  target: store.opponent?.bot?.script.targetTempF, color: p.accent2,
                                  timeSpan: max(store.opponent?.bot?.script.windowSeconds ?? 40, 10))
                    }
                }
            } else if let opp = store.opponent {
                Text("Ghost round to beat: \(Int(opp.breakdown.total.rounded()))")
                    .font(theme.type.numerals)
                    .foregroundStyle(p.textPrimary)
            }
        }
    }

    private func botPoints(_ date: Date) -> [CGPoint] {
        guard let script = store.opponent?.bot?.script, let open = store.live.windowOpenedDate else { return [] }
        let now = min(date.timeIntervalSince(open), script.windowSeconds)
        guard now > 0 else { return [] }
        let n = max(2, Int(now * 4))
        return (0...n).map { i in
            let t = now * Double(i) / Double(n)
            return CGPoint(x: t, y: script.tempF(at: t))
        }
    }

    private func youHalf(_ live: FaceoffStore.LiveState) -> some View {
        let p = theme.palette
        return TCard {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Text("You")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Spacer(minLength: 0)
                Text(phaseLabel(live))
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(p.textSecondary)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(live.tempF > 0 ? "\(Int(live.tempF.rounded()))°" : "—")
                    .font(theme.type.numeralsHero)
                    .foregroundStyle(p.textPrimary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityLabel(chamberSpoken(live))
                Text("/ \(Int(live.targetF)) °F")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(1)
                    .accessibilityHidden(true)
                Spacer()
                Text(Self.clock(live.roundClock))
                    .font(theme.type.numerals)
                    .foregroundStyle(p.textPrimary)
                    .monospacedDigit()
                    .accessibilityLabel("Round clock \(Int(live.roundClock)) seconds")
            }
            RipMeter(level: live.level, warnAt: store.scoring.pullWarnThreshold, label: "Rip Meter",
                     noReading: live.drawMissing)
            TempCurve(points: live.curve, target: live.targetF, color: p.accent)
            HStack {
                Text("Pulls \(live.pulls)")
                if live.hitSeconds > 0 {
                    Text(String(format: "Hit %.1f s", live.hitSeconds))
                }
                Spacer()
                if live.hardPullWarnings > 0 {
                    Label("\(live.hardPullWarnings) too hard", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(p.warning)
                }
            }
            .font(theme.type.caption.weight(.semibold))
            .foregroundStyle(p.textSecondary)
            if let note = live.linkNote {
                TNote(note, tone: .warning)
            }
        }
    }

    /// Pinned at the bottom. Stop keeps this slot and stays one tap; Start is hold-to-start (Q2), so a
    /// double-tap can never become Start-then-Stop in the same spot.
    @ViewBuilder
    private func controls(_ live: FaceoffStore.LiveState, _ dev: DeviceStore) -> some View {
        let showsDraw = dev.isDemo && live.phase != .waitingForHeat
        let showsStart = !dev.phase.isRunning && live.phase == .waitingForHeat
        if showsDraw || dev.phase.isRunning || showsStart || dev.actionError != nil {
            VStack(spacing: Space.s) {
                if let e = dev.actionError {
                    TNote(e, tone: .error) { dev.actionError = nil }
                }
                if showsDraw {
                    HoldToDraw(holding: Binding(get: { store.demoHolding }, set: { store.demoHolding = $0 }))
                }
                if dev.phase.isRunning {
                    // Stop is always one tap away (§12.1).
                    TButton("Stop", systemImage: "stop.fill", kind: .destructive, fullWidth: true) { dev.stopHeat(source: .faceoff) }
                        .accessibilityLabel("Stop heat")
                        .accessibilityIdentifier("faceoff.stop")
                } else if showsStart {
                    HoldToStartButton(blockedReason: model.screenshotMode ? nil : dev.heat.startBlockReason) { dev.startHeat() }
                        .accessibilityIdentifier("faceoff.startHeat")
                    Text("Or press the device button. Terpy never starts heat on its own.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .multilineTextAlignment(.center)
                }
            }
            .pinnedBar()
        }
    }

    private func chamberSpoken(_ live: FaceoffStore.LiveState) -> String {
        let target = Int(live.targetF)
        guard live.tempF > 0 else { return "Chamber temperature not available, target \(target) degrees Fahrenheit" }
        let now = Int(live.tempF.rounded())
        return "Chamber \(now) degrees, target \(target) degrees Fahrenheit"
    }

    private func phaseLabel(_ live: FaceoffStore.LiveState) -> String {
        switch live.phase {
        case .waitingForHeat: "Start the heat"
        case .preheating: "Preheating · window opens at temp"
        case .live: live.cappedWindow ? "Window open (preheat cap)" : "Window open"
        case .paused: "Paused by the device"
        case .cycleEnded: "Cycle ended"
        case .finished: "Scoring…"
        }
    }

    /// What VoiceOver says when the phase changes.
    private static func spoken(_ phase: FaceoffRoundPhase, capped: Bool) -> String {
        switch phase {
        case .waitingForHeat: "Start the heat when you're ready."
        case .preheating: "Preheating. The window opens at temperature."
        case .live: capped ? "Window open, at the preheat cap." : "Window open."
        case .paused: "Paused by the device."
        case .cycleEnded: "Cycle ended."
        case .finished: "Scoring."
        }
    }

    static func clock(_ s: Double) -> String {
        let t = max(0, Int(s))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Demo mode only: press and hold to simulate a draw (the virtual device has no airflow sensor).
private struct HoldToDraw: View {
    @Environment(\.theme) private var theme
    @Binding var holding: Bool

    var body: some View {
        let p = theme.palette
        Text(holding ? "Drawing…" : "Hold to draw (Demo)")
            .font(theme.type.label)
            .foregroundStyle(holding ? p.onAccent : p.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 56)
            .themedSurface(.control, state: holding ? .pressed : .raised, fill: holding ? p.accent : nil)
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 60, maximumDistance: 40, perform: {},
                                onPressingChanged: { holding = $0 })
            .accessibilityElement()
            .accessibilityLabel("Hold to draw, Demo")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { holding.toggle() }
            .accessibilityIdentifier("faceoff.holdToDraw")
    }
}

// MARK: - Round result

struct FaceoffRoundResultView: View {
    @Environment(\.theme) private var theme
    var store: FaceoffStore
    @State private var confirmQuit = false

    var body: some View {
        let p = theme.palette
        if let rec = store.lastRecord, let match = store.match {
            // While the reveal plays, the header doesn't give the result away.
            let revealing = store.revealPending
            TScreen(id: "faceoff.roundresult", title: revealing ? "Round \(rec.round)" : headline(rec),
                    subtitle: revealing ? "\(match.config.mode.title) vs \(store.opponentName)"
                        : "Round \(rec.round) · You \(match.playerWins) – \(match.opponentWins) \(store.opponentName)", mode: .ritual) {
                // N3: count-up, component bars, the bot's score, then the winner stamp (and the
                // theme's round-sized celebration on a win). Tap to skip.
                ScoreReveal(record: rec, weights: store.scoring.weights, opponentName: store.opponentName,
                            animate: store.revealPending) { store.markRevealDone() }

                if !store.revealPending {
                    PersonalBestCallout(events: store.lastRoundBests, opponentName: store.opponentName)
                }

                if let line = store.lastBanter {
                    TCard {
                        Text("“\(line)”")
                            .font(theme.type.body.italic())
                            .foregroundStyle(p.textPrimary)
                        Text("— \(store.opponentName)")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                }

                TCard {
                    BreakdownTable(player: rec.player, opponent: rec.opponent, opponentLabel: store.opponentName,
                                   weights: store.scoring.weights)
                    if match.config.mode == .steadyHand || match.config.mode == .precision {
                        Text("\(match.config.mode.title) scores: you \(BreakdownTable.fmt(rec.playerScore)), \(store.opponentName) \(BreakdownTable.fmt(rec.opponentScore)).")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                }

                if !rec.botEvents.isEmpty {
                    TSectionLabel(text: "\(store.opponentName)'s round")
                    FlowBadges(labels: rec.botEvents.map(\.label))
                }

                if let r = store.lastReport {
                    TCard {
                        Text("\(r.pulls.count) pulls · \(r.puffCount) puffs · \(r.hardPulls.count) too hard")
                            .font(theme.type.callout)
                            .foregroundStyle(p.textPrimary)
                        if !r.gate.counted {
                            Label("This round didn't count toward rating (a cycle needs at least 20 s and 450 °F).",
                                  systemImage: "info.circle")
                                .font(theme.type.caption)
                                .foregroundStyle(p.warning)
                        }
                        if rec.retaken {
                            Text("\(store.opponentName) used Back Again and retook the round.")
                                .font(theme.type.caption)
                                .foregroundStyle(p.textSecondary)
                        }
                    }
                }

                if !match.isFinished {
                    TButton("Quit match", systemImage: "xmark", fullWidth: true) { confirmQuit = true }
                        .accessibilityIdentifier("faceoff.quit")
                }
            }
            // The next step stays on screen however long the breakdown is; Stop is the cover's strip.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                TButton(match.isFinished ? "Match result" : "Next round", systemImage: "arrow.right", kind: .primary, fullWidth: true) {
                    store.continueAfterRound()
                }
                .accessibilityIdentifier("faceoff.next")
                .pinnedBar()
            }
            .quitMatchDialog(isPresented: $confirmQuit, store: store)
        }
    }

    private func headline(_ rec: FaceoffRoundRecord) -> String {
        switch rec.winner {
        case .player: "You take it"
        case .opponent: "\(store.opponentName) takes it"
        case .draw: "Dead even"
        }
    }

}

/// Wrapping row of small badges.
struct FlowBadges: View {
    var labels: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s) { ForEach(labels, id: \.self) { TBadge($0, tone: .neutral) } }
            VStack(alignment: .leading, spacing: Space.s) { ForEach(labels, id: \.self) { TBadge($0, tone: .neutral) } }
        }
    }
}

// MARK: - Match result

struct FaceoffMatchResultView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: FaceoffStore
    @State private var showRoster = false
    @State private var celebrated = false
    @State private var confirmLeave = false

    /// The rank-up takeover is on screen (it waits while a cycle runs; see `FaceoffMatchFlow`).
    private var takeoverShowing: Bool { store.rankUpPending && !model.device.phase.isRunning }

    var body: some View {
        let p = theme.palette
        if let result = store.result, let match = store.match {
            TScreen(id: "faceoff.matchresult", title: title(result.outcome),
                    subtitle: "\(match.config.mode.title) vs \(store.opponentName) · \(match.playerWins)–\(match.opponentWins)", mode: .ritual) {
                TCard(sticker: true, stickerShadow: p.accent2) {
                    Text("Terp Rating")
                        .font(theme.type.caption.weight(.semibold))
                        .foregroundStyle(p.textSecondary)
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(Int(result.ratingAfter.rounded()))")
                            .font(theme.surface == .plate ? theme.type.numeralsHero : theme.type.celebration)
                            .foregroundStyle(p.accentText)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                        Text(result.rated ? String(format: "%+.0f", result.delta) : "unrated")
                            .font(theme.type.numerals)
                            .foregroundStyle(theme.surface == .plate ? p.textPrimary : (result.delta >= 0 ? p.success : p.danger))
                    }
                    if result.rankAfter != result.rankBefore {
                        TBadge("\(result.rankBefore.displayName) → \(result.rankAfter.displayName)", systemImage: "rosette", tone: .accent)
                    } else {
                        TBadge(result.rankAfter.displayName, systemImage: "rosette", tone: .accent)
                    }
                    if let note = result.note {
                        Text(note).font(theme.type.caption).foregroundStyle(p.textSecondary)
                    }
                }
                .overlay {
                    // N3: the match-sized celebration, after any rank-up takeover is dismissed.
                    // An overlay, so it never shifts the layout or takes a touch.
                    if result.outcome == .win && !takeoverShowing {
                        CelebrationBurst(importance: .match).frame(height: 240)
                    }
                }

                HouseWagerSettlementLine(store: store)   // N5: the wager as settled (before this screen showed)

                // N3: trophy reveal on a first win over this bot.
                if let id = result.trophyBotID, let persona = store.roster.persona(id: id) {
                    TrophyReveal(persona: persona, botName: store.name(persona),
                                 unlocked: trophyRows(result.unlocks))
                }

                // N3: a win that opened new opponents.
                let opened: [BotPersona] = result.openedOpponentIDs.compactMap { store.roster.persona(id: $0) }
                if !opened.isEmpty {
                    LadderTierCallout(opened: opened, names: opened.map { store.name($0) }) { showRoster = true }
                }

                PersonalBestCallout(events: result.personalBests, opponentName: store.opponentName)

                if let line = store.lastBanter {
                    TCard {
                        Text("“\(line)”").font(theme.type.body.italic()).foregroundStyle(p.textPrimary)
                        Text("— \(store.opponentName)").font(theme.type.caption).foregroundStyle(p.textSecondary)
                    }
                }

                if !result.unlocks.isEmpty || result.newGhost {
                    TSectionLabel(text: "Unlocked")
                    TCard {
                        ForEach(Array(result.unlocks.enumerated()), id: \.offset) { _, item in
                            unlockRow(item)
                        }
                        if result.newGhost {
                            Label("New ghost: your best session to race", systemImage: "figure.walk.motion")
                                .font(theme.type.callout)
                                .foregroundStyle(p.textPrimary)
                                .frame(minHeight: 44, alignment: .leading)
                        }
                    }
                }

                TSectionLabel(text: "Rounds")
                TCard {
                    ForEach(match.rounds, id: \.round) { r in
                        HStack {
                            Text("Round \(r.round)").font(theme.type.callout).foregroundStyle(p.textPrimary)
                            Spacer()
                            Text("\(BreakdownTable.fmt(r.playerScore)) – \(BreakdownTable.fmt(r.opponentScore))")
                                .font(theme.type.numeralsSmall).foregroundStyle(p.textPrimary)
                            Image(systemName: r.winner == .player ? "checkmark.circle.fill" : r.winner == .draw ? "equal.circle" : "xmark.circle")
                                .foregroundStyle(r.winner == .player ? p.success : p.textSecondary)
                                .accessibilityLabel(r.winner == .player ? "won" : r.winner == .draw ? "drawn" : "lost")
                        }
                    }
                }

                // N4: XP per source, level-ups, stickers, quests and the daily-limit line.
                RewardsResultSection(matchID: store.matchID, outcome: result.outcome,
                                     isGhost: match.config.mode == .ghost)

                if let restore = store.restoreAvailable {
                    TCard {
                        Text("Put profile \(restore.slot + 1) back to \(restore.previousName) (\(Int(restore.previousTempF)) °F, \(Int(restore.previousSeconds)) s)?")
                            .font(theme.type.callout)
                            .foregroundStyle(p.textPrimary)
                        TButton(store.presetBusy ? "Restoring…" : "Restore my profile", systemImage: "arrow.uturn.backward", fullWidth: true) {
                            store.restoreProfile()
                        }
                        .disabled(store.presetBusy)
                        if let e = store.presetError { Label(e, systemImage: "exclamationmark.triangle.fill").font(theme.type.caption).foregroundStyle(p.danger) }
                    }
                }

                HouseDoubleOrNothingButton(store: store)   // N5: quiet second option after a wagered win
            }
            // Rematch and Done stay on screen under the long result; Stop is the cover's strip.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                AdaptiveRow(spacing: Space.s) {
                    TButton("Done", systemImage: "checkmark", fullWidth: true) { leave() }
                        .accessibilityIdentifier("faceoff.done")
                    TButton("Rematch", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { store.rematch() }
                        .accessibilityIdentifier("faceoff.rematch")
                }
                .pinnedBar()
            }
            .quitMatchDialog(isPresented: $confirmLeave, store: store, settled: true)
            .task(id: takeoverShowing) {
                // Match win sound + Full haptic once, after any rank-up takeover.
                guard !takeoverShowing, !celebrated, result.outcome == .win else { return }
                celebrated = true
                MomentFeedback.matchWin()
            }
            .sheet(isPresented: $showRoster) {
                NavigationStack {
                    FaceoffRosterView(store: store, mode: .ladder)
                        // Stop must stay reachable while the device may still be heating (§12.1).
                        .safeAreaInset(edge: .bottom, spacing: 0) { CycleStrip() }
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                Button("Done") { showRoster = false }
                                    .foregroundStyle(theme.palette.accentText)
                                    .accessibilityIdentifier("faceoff.roster.done")
                            }
                        }
                }
                .environment(\.theme, theme)
                .environment(model)
                .preferredColorScheme(theme.colorScheme)
            }
        }
    }

    /// Done: leave at once when the device is idle; ask first when it may still be heating.
    private func leave() {
        if model.device.phase.isRunning { confirmLeave = true } else { store.quit() }
    }

    private static func isOpponent(_ item: FaceoffUnlockItem) -> Bool {
        if case .opponent = item { return true }
        return false
    }

    /// The trophy card's unlock lines (new opponents get their own callout).
    private func trophyRows(_ unlocks: [FaceoffUnlockItem]) -> [(label: String, symbol: String)] {
        var rows: [(label: String, symbol: String)] = []
        for item in unlocks where !Self.isOpponent(item) {
            rows.append((label: unlockLabel(item), symbol: item.symbol))
        }
        return rows
    }

    /// N3 §4.1: an unlock row goes to where the reward is used. New opponents open the Ladder
    /// roster; looks, accent colours and app icons are applied in a later update, so those rows
    /// keep their "arrives in an update" text and do nothing when tapped.
    @ViewBuilder
    private func unlockRow(_ item: FaceoffUnlockItem) -> some View {
        let p = theme.palette
        if Self.isOpponent(item) {
            Button { showRoster = true } label: {
                HStack(spacing: Space.s) {
                    Label(unlockLabel(item), systemImage: item.symbol)
                        .font(theme.type.callout)
                        .foregroundStyle(p.textPrimary)
                    Spacer(minLength: Space.xs)
                    Image(systemName: "chevron.right")
                        .font(theme.type.caption.weight(.bold))
                        .foregroundStyle(p.textSecondary)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(TTapStyle())
            .accessibilityHint("Opens the Ladder roster")
        } else {
            Label(unlockLabel(item), systemImage: item.symbol)
                .font(theme.type.callout)
                .foregroundStyle(p.textPrimary)
                .frame(minHeight: 44, alignment: .leading)
        }
    }

    private func title(_ o: MatchOutcome) -> String {
        switch o {
        case .win: "You win"
        case .loss: "\(store.opponentName) wins"
        case .draw: "Drawn match"
        }
    }

    private func unlockLabel(_ item: FaceoffUnlockItem) -> String {
        if case .opponent(let id) = item, let p = store.roster.persona(id: id) {
            return "New opponent: \(store.name(p))"
        }
        return item.label
    }
}
