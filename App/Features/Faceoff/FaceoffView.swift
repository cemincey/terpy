import SwiftUI
import TerpyKit

/// 1v1 Faceoffs (§7.8). The tab root shows the lobby; an active match takes over the tab
/// (pre-round → 3-2-1 → live → round result → match result). The match lives in `FaceoffStore`,
/// so switching tabs mid-round keeps it. This is the one screen where Tagged's decoration is
/// allowed to be loud (celebration score, sticker, drip divider, spray burst).
struct FaceoffView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let store = FaceoffHub.store(for: model)
        FaceoffLobbyView(store: store)
            .onAppear { store.syncHomeStats() }
            // The cover is only dismissed by the store leaving the match (every in-app exit asks first, see
            // `QuitMatchDialog`); the setter is a safety net, not a user path.
            .fullScreenCover(isPresented: Binding(get: { store.stage != .lobby }, set: { if !$0 { store.quit() } })) {
                FaceoffMatchFlow(store: store)
                    .environment(\.theme, theme)
                    .environment(model)
                    .environment(\.tabBarClearance, 0)   // no tab bar under the cover, so no blank bottom margin
                    .preferredColorScheme(theme.colorScheme)
            }
    }
}

/// The active match, full screen (the tab bar is hidden; Stop stays on the live screen).
struct FaceoffMatchFlow: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: FaceoffStore

    /// N3 rank-up takeover: on the match result, and only while no heat cycle runs, so it can
    /// never sit over Stop. If a cycle is still running it waits (the result screen keeps Stop
    /// and the rank badge) and appears once the device is idle.
    private var showRankUp: Bool {
        store.stage == .matchResult && store.rankUpPending && !model.device.phase.isRunning
    }

    var body: some View {
        ZStack {
            ThemedBackdrop(animated: false).ignoresSafeArea()
            switch store.stage {
            case .lobby: Color.clear
            case .preRound: FaceoffPreRoundView(store: store)
            case .countdown(let n): FaceoffCountdownView(store: store, value: n)
            case .live: FaceoffLiveView(store: store)
            case .roundResult: FaceoffRoundResultView(store: store)
            case .matchResult: FaceoffMatchResultView(store: store)
            }
            if showRankUp, let result = store.result {
                RankUpTakeover(from: result.rankBefore, to: result.rankAfter) { store.acknowledgeRankUp() }
                    .transition(theme.revealTransition)
                    .zIndex(1)
            }
        }
        // The shell's cycle strip is hidden behind the cover, so the cover carries its own. The live
        // round pins Stop in its own controls, so the strip waits for the other stages.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if store.stage != .live {
                CycleStrip()
                    .padding(.bottom, model.device.phase.isRunning ? Space.s : 0)
            }
        }
        .animation(theme.motion.crossfade, value: store.stage)
        .animation(theme.motion.crossfade, value: showRankUp)
        .animation(theme.spring, value: model.device.phase.isRunning)
    }
}

// MARK: - Lobby

struct FaceoffLobbyView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: FaceoffStore

    var body: some View {
        let p = theme.palette
        TScreen(id: "faceoff", title: "1v1", subtitle: "Technique faceoffs against local parody bots", showsGear: true, mode: .laboratory) {
            HouseEntryLink(accessibilityID: "faceoff.house")   // N5: the House (hidden while its switch is off)
            if !store.prefs.disclaimerSeen {
                disclaimerCard
            } else {
                if let note = store.abandonNote {
                    TCard {
                        Label("Match ended", systemImage: "antenna.radiowaves.left.and.right.slash")
                            .font(theme.type.headline)
                            .foregroundStyle(p.textPrimary)
                        Text(note)
                            .font(theme.type.callout)
                            .foregroundStyle(p.textSecondary)
                        TButton("OK") { store.dismissAbandonNote() }
                    }
                }
                ratingCard
                ProgressionLevelCard()
                ProgressionStreakCard()

                if let restore = store.restoreAvailable {
                    TCard {
                        Label("Bot's Rules changed profile \(restore.slot + 1)", systemImage: "arrow.uturn.backward.circle")
                            .font(theme.type.headline)
                            .foregroundStyle(p.textPrimary)
                        Text("Put back \(restore.previousName): \(Int(restore.previousTempF)) °F, \(Int(restore.previousSeconds)) s.")
                            .font(theme.type.callout)
                            .foregroundStyle(p.textSecondary)
                        AdaptiveRow(spacing: Space.s) {
                            TButton("Restore", systemImage: "arrow.uturn.backward", kind: .primary, fullWidth: true) { store.restoreProfile() }
                                .disabled(store.presetBusy)
                            TButton("Keep it", fullWidth: true) { store.dismissRestore() }
                        }
                        if let e = store.presetError {
                            TNote(e, tone: .error) { store.presetError = nil }
                        }
                    }
                }

                if !model.device.isConnected {
                    TCard {
                        Label("No device connected", systemImage: "antenna.radiowaves.left.and.right.slash")
                            .font(theme.type.headline)
                            .foregroundStyle(p.textPrimary)
                        OfflineActions(message: "You can browse the roster now. Rounds need your Proxy, or Demo mode.")
                    }
                }

                if theme.decorated { DripDivider() }

                TSectionLabel(text: "Modes")
                VStack(spacing: Space.m) {
                    ForEach(FaceoffMode.allCases, id: \.self) { mode in
                        modeRow(mode)
                    }
                }

                TSectionLabel(text: "Match settings")
                TCard {
                    Text("Bot difficulty")
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(p.textPrimary)
                    TSegmented(BotDifficulty.allCases, selection: Binding(
                        get: { store.prefs.difficulty }, set: { store.prefs.difficulty = $0 })) { $0.label }
                    TToggle("Keep it close", isOn: Binding(
                        get: { store.prefs.keepItClose }, set: { store.prefs.keepItClose = $0 }),
                            accessibilityID: "faceoff.keepItClose")
                    Text("Nudges the bot toward your level. Off by default.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                    TToggle("Endurance rules (best of 5)", isOn: Binding(
                        get: { store.prefs.enduranceRules }, set: { store.prefs.enduranceRules = $0 }),
                            accessibilityID: "faceoff.endurance")
                }

                TSectionLabel(text: "More")
                VStack(spacing: Space.m) {
                    ProgressionLobbyEntries()
                    NavigationLink { FaceoffTrophyShelfView(store: store) } label: {
                        FaceoffRow(title: "Trophy shelf", subtitle: "\(store.progress.trophies.count) bots beaten",
                                   systemImage: "trophy.fill") { chevron }
                    }
                    .buttonStyle(TTapStyle())
                    NavigationLink { FaceoffCalibrationView(store: store) } label: {
                        FaceoffRow(title: "Calibrate draw sensor",
                                   subtitle: store.prefs.calibratedAt.map { "Last tuned \($0.formatted(date: .abbreviated, time: .omitted))" }
                                       ?? "Tunes draw detection to your device",
                                   systemImage: "dial.medium.fill") { chevron }
                    }
                    .buttonStyle(TTapStyle())
                    NavigationLink { FaceoffRosterSettingsView(store: store) } label: {
                        FaceoffRow(title: "Roster names", subtitle: "Rename bots · parody aliases",
                                   systemImage: "character.cursor.ibeam") { chevron }
                    }
                    .buttonStyle(TTapStyle())
                }

                scoringCard
            }
        }
    }

    private var chevron: some View { RowChevron() }

    private var disclaimerCard: some View {
        let p = theme.palette
        return TCard(sticker: true, stickerShadow: p.accent2) {
            Label("Before you play", systemImage: "theatermasks.fill")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            Text(store.disclaimer)
                .font(theme.type.body)
                .foregroundStyle(p.textPrimary)
            Text("Bots score technique only (timing, steadiness, hitting your profile's temperature), never how much you use. They never start heat; you start every round.")
                .font(theme.type.callout)
                .foregroundStyle(p.textSecondary)
            TButton("Got it", systemImage: "checkmark", kind: .primary, fullWidth: true) {
                store.prefs.disclaimerSeen = true
            }
            .accessibilityIdentifier("faceoff.disclaimer.ok")
        }
    }

    private var ratingCard: some View {
        let p = theme.palette
        let wins = store.history.filter { $0.outcome == .win }.count
        let losses = store.history.filter { $0.outcome == .loss }.count
        return TCard(sticker: true, stickerShadow: p.accent2) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Terp Rating")
                        .font(theme.type.caption.weight(.semibold))
                        .foregroundStyle(p.textSecondary)
                    Text("\(Int(store.rating.rating.rounded()))")
                        .font(theme.surface == .plate ? theme.type.numeralsHero : theme.type.celebration)
                        .foregroundStyle(p.accentText)
                        .monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: Space.s) {
                    TBadge(store.rating.rank.displayName, systemImage: "rosette", tone: .accent)
                    Text("\(wins)–\(losses) record")
                        .font(theme.type.numeralsSmall)
                        .foregroundStyle(p.textPrimary)
                    Text("Best round \(store.bestRoundScore)")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func modeRow(_ mode: FaceoffMode) -> some View {
        let p = theme.palette
        switch mode {
        case .daily:
            let daily = store.todayChallenge
            let bot = store.roster.persona(id: daily.botID)
            let done: DailyCompletion? = ProgressionHub.store(for: model).dailyCompletionToday
            let botLabel: String = bot.map { store.name($0) } ?? daily.botID
            let variantLabel: String = daily.variant == .bestOfThree ? "best of 3" : daily.variant.mode.title
            let openSubtitle: String = "\(botLabel) · \(variantLabel) · \(daily.difficulty.label)"
            Button { store.begin(mode: .daily) } label: {
                FaceoffRow(title: mode.title,
                           subtitle: done.map { DailyDoneText.subtitle($0) } ?? openSubtitle,
                           systemImage: mode.symbol) {
                    if done != nil {
                        TBadge("Done", systemImage: "checkmark.seal.fill", tone: .success)
                    } else if let bot { PersonaEmblem(persona: bot, size: 34) }
                }
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("faceoff.mode.daily")
        case .ghost:
            Button { store.begin(mode: .ghost) } label: {
                FaceoffRow(title: mode.title,
                           subtitle: store.ghost.map { "\($0.label) · \(Int(FaceoffStats.mean($0.breakdowns.map(\.total)).rounded())) avg" }
                               ?? "Finish a counted best of 3 to set your ghost",
                           systemImage: mode.symbol) {
                    if store.ghost == nil { TBadge("Locked", systemImage: "lock.fill") }
                }
            }
            .buttonStyle(TTapStyle())
            .disabled(store.ghost == nil)
            .accessibilityIdentifier("faceoff.mode.ghost")
        default:
            NavigationLink { FaceoffRosterView(store: store, mode: mode) } label: {
                FaceoffRow(title: mode.title, subtitle: mode.blurb, systemImage: mode.symbol) {
                    RowChevron()
                }
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("faceoff.mode.\(mode.rawValue)")
        }
    }

    private var scoringCard: some View {
        let p = theme.palette
        let w = store.scoring.weights
        return TCard {
            Text("How you're scored")
                .font(theme.type.headline)
                .foregroundStyle(p.textPrimary)
            ForEach([("Timing", w.timing), ("Smoothness", w.smoothness), ("Consistency", w.consistency),
                     ("Temperature adherence", w.temperatureAdherence), ("Efficiency", w.efficiency)], id: \.0) { item in
                HStack(spacing: Space.m) {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(p.accentText)
                    Text(item.0).font(theme.type.callout).foregroundStyle(p.textPrimary)
                    Spacer()
                    Text("\(Int(item.1))").font(theme.type.numeralsSmall).foregroundStyle(p.textSecondary)
                }
            }
            Text("Pulling harder never scores: a pull past your warn level for over 0.6 s costs points. Technique only, never how much you use.")
                .font(theme.type.caption)
                .foregroundStyle(p.textSecondary)
        }
    }
}
