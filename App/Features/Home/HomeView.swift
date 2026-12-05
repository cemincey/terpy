import SwiftUI
import TerpyKit

/// Home dashboard: status rail, hero heat dial, primary action, the live instrument, the session,
/// the recorded cycles and (behind one tap) timers. R10 folded the old Live tab in here.
struct HomeView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State var editProfile = false

    var body: some View {
        let dev = model.device
        // The dial adjusts the target only where a profile edit can be written (Demo today). Elsewhere
        // it says nothing it can't do; "Edit <profile>" below opens the real, reviewed editor.
        let adjust: ((Double) -> Void)? = dev.canEditProfiles ? { dev.setActiveProfileTemp($0) } : nil
        TScreen(id: "home", mode: .ritual) {
            StatusRail()

            TDial(
                heaterF: model.deviceAvailable ? dev.heaterF : 0,
                targetF: dev.targetF,
                phase: model.deviceAvailable ? dev.phase : .idle,
                progress: dev.progress,
                timeRemaining: dev.timeRemaining,
                boostCount: dev.boostCount,
                profileColor: dev.activeProfile.color,
                useCelsius: model.units == .celsius,
                heaterKnown: model.deviceAvailable,
                animated: !model.screenshotMode,
                diameter: 280,
                onAdjust: adjust,
                onLongPress: { editProfile = true }
            )
            // N3 Ready moment: the ring blooms once. Ring only (the readout stays clear), no touches.
            .overlay {
                ReadyBloom(moment: model.deviceAvailable ? dev.heat.readyMoment : nil, diameter: 280,
                           fraction: Self.heatFraction(heaterF: dev.heaterF, targetF: dev.targetF),
                           tint: dev.activeProfile.color)
            }
            .environment(\.theme, theme.cappingDynamicType(at: .xLarge))
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.xs)

            // The profile and the way into its editor sit together, above the action (R8).
            DabHeader { editProfile = true }

            primaryActions

            // R8: the preheat window is the one time the owner is definitely looking at the app.
            LiveBriefing()

            // R9: the live graph and draw meter belong on the dab surface, not one tab away.
            LiveTelemetryCard()

            // R8: a multi-dab sitting is the real unit of use, not one cycle.
            SessionCard()

            // N3 cycle recap: inline under the controls (never over the dial or Stop).
            CycleRecapSlot(live: dev.heat.recap, running: dev.phase.isRunning,
                           useCelsius: model.units == .celsius) { dev.heat.dismissRecap() }

            // R9: the look question waits until the owner has actually dabbed once.
            ThemeInviteCard()

            VStack(alignment: .leading, spacing: Space.s) {
                TSectionLabel(text: "Quick presets")
                ScrollView(.horizontal) {
                    HStack(spacing: Space.m) {
                        ForEach(dev.orderedProfiles) { profile in
                            TButton(profile.name, kind: .chip, isSelected: profile.id == dev.activeProfileID) {
                                dev.selectProfile(profile.id)
                            }
                            .disabled(dev.phase.isRunning || !model.deviceAvailable)
                        }
                    }
                    .padding(.vertical, Space.s)
                    .padding(.horizontal, Space.xs)
                    .padding(.trailing, Space.s)
                }
                .scrollIndicators(.hidden)
                if dev.phase.isRunning {
                    Text("Stop the cycle to switch presets.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                } else if !model.deviceAvailable {
                    Text("Connect your device or turn on Demo to switch presets.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }

            LookChips()

            NavigationLink {
                ProfilesView()
            } label: {
                ProfilesEntryCard()
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("profilesEntry")

            // One line when a ramp is armed or running; it opens the Ramp tab (v2 R2).
            RampHintLine()

            // R10: the whole Live surface, below the dab itself.
            DabDetailSection()

            // N1 U4: Care gets a Home entry, shown only when something is due.
            if let due = M8Hub.care(model).dueSummary {
                NavigationLink {
                    CareView()
                } label: {
                    CareDueRow(text: due)
                }
                .buttonStyle(TTapStyle())
                .accessibilityIdentifier("careDue")
                NavigationLink {
                    WarmQtipView()
                } label: {
                    WarmQtipRow()
                }
                .buttonStyle(TTapStyle())
                .accessibilityIdentifier("warmQtip")
            }

            // N3 §4.4: the Today card opens the real Stats screen.
            NavigationLink {
                StatsView()
            } label: {
                TodayCard()
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("todayCard")
            HouseEntryLink(accessibilityID: "home.house")   // N5: one small House row under Today
        }
        .animation(theme.spring, value: dev.heat.recap)
        .tSheet(isPresented: $editProfile, title: "Edit \(dev.activeProfile.name)", scrolls: true) {
            SlotQuickEditView { editProfile = false }
        }
        .slotReviewSheet(ProfilesHub.flow(for: model))
        .task { ProfilesHub.start(model) }
    }

    /// Same heat fraction TDial draws (room temperature → target), for the bloom's head.
    static func heatFraction(heaterF: Double, targetF: Double) -> Double {
        let ambientF = 72.0
        return Swift.min(Swift.max((heaterF - ambientF) / Swift.max(targetF - ambientF, 1), 0), 1)
    }

    @ViewBuilder private var primaryActions: some View {
        let dev = model.device
        // Action errors now show in the shell (above the tab bar) on every tab; they no longer push
        // Start/Stop down the page.
        if !model.deviceAvailable {
            TCard {
                if case .device(_) = dev.source {
                    HStack(spacing: Space.m) {
                        if dev.link.detail == nil && dev.link != .none { TLoader(tinted: true) }
                        Text(dev.link.label)
                            .font(theme.type.headline)
                            .foregroundStyle(theme.palette.textPrimary)
                    }
                    Text(dev.link.detail ?? "Wake your \(dev.deviceName) with a button press; Terpy connects when it's in range.")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
                    if case .failed = dev.link {
                        Text("If the Puffco app is open, close it — only one app can hold the connection.")
                            .font(theme.type.caption)
                            .foregroundStyle(theme.palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if dev.link != .keyMissing {
                        TButton("Retry now", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
                    }
                    TButton("Use Demo mode", systemImage: "play.circle", fullWidth: true) { model.setDemoMode(true) }
                } else if model.demoMode {
                    Text(dev.link.label)
                        .font(theme.type.headline)
                        .foregroundStyle(theme.palette.textPrimary)
                    if let d = dev.link.detail {
                        Text(d).font(theme.type.callout).foregroundStyle(theme.palette.textSecondary)
                        TButton("Restart Demo", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
                    }
                } else {
                    Text("No device connected")
                        .font(theme.type.headline)
                        .foregroundStyle(theme.palette.textPrimary)
                    Text("Claim your Puffco from the Device card in Settings, or try everything in Demo mode.")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
                    TButton("Open Settings", systemImage: "gearshape", fullWidth: true) { model.openSettings() }
                    TButton("Turn on Demo mode", systemImage: "play.circle", kind: .primary, fullWidth: true) {
                        model.setDemoMode(true)
                    }
                }
            }
        } else {
            // Hold-to-start when idle (interlock reason shown), Stop + Boost while running (§7.3).
            HeatActionArea(startTitle: "Hold to dab")
        }
    }
}

/// Slim status rail: device name, connection, battery + charging, current profile.
struct StatusRail: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let ax = dynamicType.isAccessibilitySize
        let row = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
                     : AnyLayout(HStackLayout(alignment: .center, spacing: Space.m))
        let badges = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                        : AnyLayout(HStackLayout(spacing: Space.xs))
        VStack(alignment: .leading, spacing: Space.m) {
            row {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(model.deviceAvailable ? dev.deviceName : "Terpy")
                        .font(theme.type.title)
                        .foregroundStyle(p.textPrimary)
                    badges {
                        if model.deviceAvailable {
                            TBadge("Connected", systemImage: "dot.radiowaves.left.and.right", tone: .success)
                        } else if dev.link == .keyMissing {
                            TBadge("Unlock key missing", systemImage: "key.fill", tone: .warning)
                        } else {
                            TBadge(dev.link == .none ? "Not connected" : dev.link.label,
                                   systemImage: "antenna.radiowaves.left.and.right.slash", tone: .neutral)
                        }
                        if model.demoMode { TBadge("Demo", systemImage: "play.circle.fill", tone: .accent) }
                    }
                }
                if !ax { Spacer(minLength: Space.s) }
                HStack(spacing: Space.s) {
                    if model.deviceAvailable {
                        BatteryPill(level: dev.battery, charging: dev.isCharging, dabsLeft: dev.dabsLeftEstimate)
                    }
                    SettingsGearButton()
                }
            }
        }
    }
}

struct BatteryPill: View {
    @Environment(\.theme) private var theme
    var level: Double
    var charging: Bool
    /// R8: "~9 dabs" from the owner's own battery-per-cycle history; nil when unknown.
    var dabsLeft: Int? = nil

    var body: some View {
        let p = theme.palette
        let pct = Int((level * 100).rounded())
        let symbol = charging ? "battery.100percent.bolt"
            : (level > 0.6 ? "battery.75percent" : (level > 0.3 ? "battery.50percent" : "battery.25percent"))
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
                .font(theme.type.body.weight(theme.symbolWeight))
                .foregroundStyle(level < 0.2 ? (theme.surface == .plate ? p.warning : p.danger) : p.textPrimary)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(pct)%")
                    .font(theme.type.numeralsSmall)
                    .foregroundStyle(p.textPrimary)
                if let dabsLeft, !charging {
                    Text("~\(dabsLeft) dabs")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }
        }
        .fixedSize()
        .padding(.horizontal, Space.m)
        .frame(minHeight: 40)
        .themedSurface(.capsule, stickerShadow: p.accent2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(pct) percent\(charging ? ", charging" : "")\(dabsLeft.map { ", enough for about \($0) more dabs" } ?? "")")
    }
}

/// Today card (N3 §4.4): today's counted sessions, the Daily Challenge state and one "next up"
/// line (a due care item now; the next weekly quest once Progression lands). Opens Stats.
/// No totals beyond today's counted sessions, and nothing here asks for more use.
struct TodayCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    /// N4 hooks: nil until the Progression store lands (then: the Daily streak, the next quest).
    var dailyStreak: Int? = nil
    var nextQuest: String? = nil

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let ax = dynamicType.isAccessibilitySize
        let faceoff = FaceoffHub.store(for: model)
        let daily = faceoff.todayChallenge
        let progression = ProgressionHub.store(for: model)
        let dailyDone: Bool = progression.isDailyCompletedToday
            || faceoff.history.contains { $0.mode == .daily && Calendar.current.isDateInToday($0.date) }
        let streakNow: Int? = dailyStreak ?? (progression.streakStatus.current > 0 ? progression.streakStatus.current : nil)
        let questLine: String? = nextQuest ?? progression.nextQuestTitle
        let botName: String = faceoff.roster.persona(id: daily.botID).map { faceoff.name($0) } ?? "Today's bot"
        let next: String? = M8Hub.care(model).dueSummary ?? questLine
        TCard(compact: true) {
            HStack(spacing: 0) {
                Text("Today")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(p.textSecondary)
            }
            row(icon: "checkmark.circle", value: "\(dev.todayDabs)", label: "Counted sessions", ax: ax)
            row(icon: dailyDone ? "checkmark.seal.fill" : "calendar",
                value: dailyDone ? "Done" : "Open",
                label: dailyDone ? "Daily Challenge" + (streakNow.map { " · \($0)-day streak" } ?? "")
                                 : "Daily Challenge vs \(botName)",
                ax: ax)
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Image(systemName: next == nil ? "sparkles" : "arrow.forward.circle.fill")
                    .foregroundStyle(next == nil ? p.textSecondary : p.warning)
                    .accessibilityHidden(true)
                Text(next.map { "Next up: \($0)" } ?? "Next up: nothing due")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens stats")
    }

    private func row(icon: String, value: String, label: String, ax: Bool) -> some View {
        let p = theme.palette
        let layout = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
        return layout {
            HStack(spacing: Space.s) {
                Image(systemName: icon)
                    .foregroundStyle(p.accentText)
                    .accessibilityHidden(true)
                Text(label)
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !ax { Spacer(minLength: Space.s) }
            Text(value)
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)
        }
    }
}

/// Home's way into the library, presets and device slots (§7.6).
struct ProfilesEntryCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let store = ProfilesHub.store(for: model)
        TCard(compact: true) {
            HStack(spacing: 0) {
                Text("Profiles").font(theme.type.headline).foregroundStyle(p.textPrimary)
                Spacer()
                Image(systemName: "chevron.right").font(theme.type.caption.weight(.bold)).foregroundStyle(p.textSecondary)
            }
            Text(Self.line(count: store.profiles.count))
                .font(theme.type.callout)
                .foregroundStyle(p.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens your profile library")
    }

    static func line(count: Int) -> String {
        return "\(count) in your library · presets · device slots"
    }
}

/// Home's Care row (N1 U4): appears only while a cleaning or a part check is due.
struct CareDueRow: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        let p = theme.palette
        TCard(compact: true) {
            HStack(spacing: Space.m) {
                Image(systemName: "sparkles")
                    .font(theme.type.body.weight(.semibold))
                    .foregroundStyle(p.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Care").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Text(text).font(theme.type.callout).foregroundStyle(p.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(theme.type.caption.weight(.bold)).foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens Care")
    }
}

// MARK: - R8: one action, the preheat window, the sitting, and a look

/// Profile + its editor in one place, directly above the action. The old full-width "Edit" row
/// pushed Start down a line; the pencil is 44 pt and the dial long-press still works.
struct DabHeader: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var onEdit: () -> Void

    var body: some View {
        let p = theme.palette
        let dev = model.device
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(dev.activeProfile.name)
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Text("\(CycleRecapCard.temp(Double(dev.activeProfile.tempF), celsius: model.units == .celsius)) · \(dev.activeProfile.seconds) s")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
            Spacer(minLength: 0)
            Button(action: onEdit) {
                Image(systemName: "slider.horizontal.3")
                    .font(theme.type.body.weight(.semibold))
                    .foregroundStyle(p.accentText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TTapStyle())
            .accessibilityLabel("Edit \(dev.activeProfile.name)")
            .accessibilityIdentifier("home.editProfile")
        }
    }
}

/// While a cycle runs: what it is holding at, a calm heat-up estimate from the owner's own
/// cycles, and one line from the last recap. Never over the Stop control.
struct LiveBriefing: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        if dev.phase.isRunning, dev.phase != .cooldown, model.deviceAvailable {
            let celsius = model.units == .celsius
            let target = dev.targetF
            let typical = HeatUpEstimate.typicalReadySeconds(targetF: Double(dev.activeProfile.tempF),
                                                             cycles: dev.sessions.recent)
            let elapsed = dev.heat.cycle?.elapsedS ?? 0
            let eta: Int? = {
                guard dev.phase == .preheat, let typical else { return nil }
                return max(0, Int((typical - elapsed).rounded()))
            }()
            TCard(compact: true) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text(eta.map { $0 > 0 ? "Ready in ~\($0) s" : "Ready" } ?? "Heating")
                        .font(theme.type.headline)
                        .foregroundStyle(theme.palette.textPrimary)
                    Spacer(minLength: 0)
                    Text("\(CycleRecapCard.temp(target, celsius: celsius)) · \(dev.timeRemaining) s")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
                }
                if let advice = dev.heat.recap?.advice {
                    Text(AdviceText.tip(advice))
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if dev.phase == .preheat {
                    Text("Wait for Ready, then draw — early pulls run cooler.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// One sitting, not one cycle: cycles so far and the reload countdown between dabs.
struct SessionCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let heat = model.device.heat
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let now = HeatStore.timerNow(ctx.date)
            if heat.multiDab.isActive(at: now) && (heat.multiDab.cycles >= 2 || heat.reload.isRunning(at: now)) {
                TCard(compact: true) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Text("Session")
                            .font(theme.type.headline)
                            .foregroundStyle(theme.palette.textPrimary)
                        Spacer(minLength: 0)
                        Text("\(heat.multiDab.cycles) \(heat.multiDab.cycles == 1 ? "cycle" : "cycles")")
                            .font(theme.type.callout)
                            .foregroundStyle(theme.palette.textSecondary)
                    }
                    if let left = heat.reload.remaining(at: now) {
                        Text("Next dab in \(CycleRecap.clock(Double(left)))")
                            .font(theme.type.callout)
                            .foregroundStyle(theme.palette.textSecondary)
                    }
                    Button("End session") { heat.endMultiDabSession() }
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(theme.palette.accentText)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("home.endSession")
                }
                .accessibilityElement(children: .contain)
            }
        }
    }
}

/// Three one-tap looks, right where the dab starts. Lighting is the only change the owner can
/// see on the physical device, so it belongs on Home, not three disclosures deep.
struct LookChips: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        let store = dev.lighting
        let looks = Array(LightingLook.builtIns.prefix(3))
        VStack(alignment: .leading, spacing: Space.s) {
            TSectionLabel(text: "Look")
            HStack(spacing: Space.s) {
                ForEach(looks, id: \.id) { look in
                    TButton(look.name, kind: .chip, isSelected: store.lookID == look.id) {
                        store.selectLook(look)
                    }
                    .disabled(dev.phase.isRunning || !store.canWrite)
                }
            }
            if dev.phase.isRunning {
                Text("Looks unlock when the cycle ends.")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            } else if !store.canWrite {
                Text("Connect your device to change its light.")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
    }
}

/// Care due + the one action that fixes it: a 20 s warm q-tip cycle on the lowest temperature.
struct WarmQtipRow: View {
    @Environment(\.theme) private var theme

    var body: some View {
        let p = theme.palette
        TCard(compact: true) {
            HStack(spacing: Space.m) {
                Image(systemName: "drop.fill")
                    .font(theme.type.body.weight(.semibold))
                    .foregroundStyle(p.accentText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Warm q-tip").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Text("20 s at the device minimum. Not counted in stats.").font(theme.type.callout).foregroundStyle(p.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(theme.type.caption.weight(.bold)).foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the warm q-tip cycle")
    }
}

// MARK: - R9: the live instrument on the dab surface, and the one-time look question

/// While a cycle runs, the graph and draw meter sit under the briefing so the owner never has to
/// change tabs to see what the chamber is doing. Same components the Live tab uses.
struct LiveTelemetryCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        if dev.phase.isRunning, model.deviceAvailable {
            let heat = dev.heat
            TCard {
                HeatGraph(points: heat.livePoints.isEmpty ? (heat.lastFinished?.points ?? []) : heat.livePoints,
                          targetF: heat.liveTargetF ?? dev.targetF,
                          useCelsius: model.units == .celsius,
                          color: dev.activeProfile.color)
                DrawMeter(level: heat.drawLevel, puffs: heat.liveDrawCount, seconds: heat.drawSeconds,
                          noReading: dev.drawReadingMissing, flat: dev.drawHealthFlat,
                          paused: heat.drawSensorPaused)
            }
            .accessibilityIdentifier("home.liveTelemetry")
        }
    }
}

/// The theme question used to be step two of onboarding, before the owner had seen a cycle. R9
/// moves it here: after the first recorded dab, once, with "keep this one" as a real answer.
struct ThemeInviteCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var browse = false

    var body: some View {
        if !model.themePicked, !model.screenshotMode, !model.device.sessions.recent.isEmpty {
            let p = theme.palette
            TCard(role: .hero) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: "paintpalette")
                        .foregroundStyle(p.accentText)
                        .accessibilityHidden(true)
                    Text("Choose a look")
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                }
                Text("You have dabbed once. Terpy has nine themes now — three of them change the instrument, not just the colour.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                AdaptiveRow {
                    TButton("Browse themes", kind: .primary, fullWidth: true) { browse = true }
                    TButton("Keep this one", fullWidth: true) { model.markThemePicked() }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("home.themeInvite")
            .tSheet(isPresented: $browse, title: "Theme", scrolls: true) {
                ThemePickerGrid(selection: model.themeID) { id in
                    model.setTheme(id)
                    browse = false
                }
                .environment(\.screenMode, .ritual)
            }
        }
    }
}

// MARK: - R10: the folded Live surface

/// Everything that used to require the Live tab: device-button acknowledgement, a dropped link,
/// a timing disagreement, the demo controls, reload/session timers and the recorded cycles. It sits
/// below the dab controls so the owner never has to change tabs to understand a cycle.
struct DabDetailSection: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var showTimers = false

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let heat = dev.heat
        let celsius = model.units == .celsius
        let deviceButton = heat.cycle?.source == .deviceButton

        if dev.linkLostWhileHeating || dev.deviceRemainingDifference != nil || deviceButton || heat.pendingIntent != nil {
            TCard(compact: true) {
                if heat.pendingIntent != nil {
                    HStack(spacing: Space.s) {
                        TLoader(small: true)
                        Text("Sending to the device…").font(theme.type.callout).foregroundStyle(p.textPrimary)
                    }
                }
                if deviceButton {
                    TBadge("Device button", systemImage: "hand.point.up.left.fill", tone: .neutral)
                }
                if dev.linkLostWhileHeating {
                    Label("Link lost, device may still be heating", systemImage: "antenna.radiowaves.left.and.right.slash")
                        .font(theme.type.caption)
                        .foregroundStyle(p.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let d = dev.deviceRemainingDifference {
                    Text("Device says \(d)s left. \(TimingDisagreement.explanation)")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }

        if dev.isDemo && !model.screenshotMode && model.deviceAvailable {
            TCard {
                Text("Demo device").font(theme.type.headline).foregroundStyle(p.textPrimary)
                Text("Try the virtual Proxy's own controls: a device-button cycle is recorded like any other.")
                    .font(theme.type.callout).foregroundStyle(p.textSecondary)
                AdaptiveRow {
                    TButton("Device button", systemImage: "hand.point.up.left.fill", fullWidth: true) { dev.demoPressDeviceButton() }
                    TButton("Take a draw", systemImage: "wind", fullWidth: true) { dev.demoTakeDraw() }
                        .disabled(!dev.phase.isRunning)
                }
            }
        }

        DisclosureGroup(isExpanded: $showTimers) {
            HeatTimersCard()
                .padding(.top, Space.xs)
        } label: {
            HStack(spacing: Space.s) {
                Image(systemName: "timer").foregroundStyle(p.accentText).accessibilityHidden(true)
                Text("Timers & reload").font(theme.type.callout.weight(.semibold)).foregroundStyle(p.textPrimary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .tint(p.accentText)
        .accessibilityIdentifier("home.timers")

        TSectionLabel(text: "Recent cycles")
        TCard {
            let recent = Array(dev.sessions.recent.prefix(6))
            if recent.isEmpty {
                Text("Every cycle lands here, whether it starts in Terpy or on the device. Cycles under 20 s or 450 °F are logged but not counted.")
                    .font(theme.type.callout).foregroundStyle(p.textSecondary)
            } else {
                ForEach(recent) { c in CycleRow(cycle: c, useCelsius: celsius) }
            }
            if let err = dev.sessions.lastError { TNote(err, tone: .warning) }
        }
        .environment(\.screenMode, dev.sessions.recent.isEmpty ? .ritual : .laboratory)
    }
}
