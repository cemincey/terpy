import SwiftUI
import TerpyKit

/// Home dashboard (§7.2): status rail, hero heat dial, primary action, quick presets, Today card.
struct HomeView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State var showProfiles = false
    @State var editProfile = false
    @State var showLibrary = false

    var body: some View {
        let dev = model.device
        // The dial adjusts the target only where a profile edit can be written (Demo today). Elsewhere
        // it says nothing it can't do; "Edit <profile>" below opens the real, reviewed editor.
        let adjust: ((Double) -> Void)? = dev.canEditProfiles ? { dev.setActiveProfileTemp($0) } : nil
        TScreen(id: "home") {
            StatusRail(showProfiles: $showProfiles)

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

            // The visible way in to the editor (hold-the-dial still works too).
            Button { editProfile = true } label: {
                Label("Edit \(dev.activeProfile.name)", systemImage: "slider.horizontal.3")
                    .font(theme.type.callout.weight(.semibold))
                    .foregroundStyle(theme.palette.accentText)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("home.editProfile")

            primaryActions

            // N3 cycle recap: inline under the controls (never over the dial or Stop).
            if let recap = dev.heat.recap, !dev.phase.isRunning {
                CycleRecapCard(recap: recap, useCelsius: model.units == .celsius) { dev.heat.dismissRecap() }
                    .transition(theme.reduceMotion ? AnyTransition.opacity
                                                   : AnyTransition.move(edge: .top).combined(with: .opacity))
            }

            VStack(alignment: .leading, spacing: Space.s) {
                TSectionLabel(text: "Quick presets")
                ScrollView(.horizontal) {
                    HStack(spacing: Space.m) {
                        ForEach(dev.profiles) { profile in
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

            NavigationLink {
                ProfilesView()
            } label: {
                ProfilesEntryCard()
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("profilesEntry")

            // N1 U4: Care gets a Home entry, shown only when something is due.
            if let due = M8Hub.care(model).dueSummary {
                NavigationLink {
                    CareView()
                } label: {
                    CareDueRow(text: due)
                }
                .buttonStyle(TTapStyle())
                .accessibilityIdentifier("careDue")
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
        .tSheet(isPresented: $showProfiles, title: "Profiles", scrolls: true) {
            ProfilePicker(onPick: { showProfiles = false },
                          onOpenLibrary: { showProfiles = false; showLibrary = true })
        }
        .tSheet(isPresented: $editProfile, title: "Edit \(dev.activeProfile.name)", scrolls: true) {
            SlotQuickEditView { editProfile = false }
        }
        .navigationDestination(isPresented: $showLibrary) { ProfilesView() }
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
                        if dev.link.detail == nil && dev.link != .none { ProgressView().tint(theme.palette.accentText) }
                        Text(dev.link.label)
                            .font(theme.type.headline)
                            .foregroundStyle(theme.palette.textPrimary)
                    }
                    Text(dev.link.detail ?? "Wake your \(dev.deviceName) with a button press; Terpy connects when it's in range.")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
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
                    Text("Claim your Puffco in Settings → Device, or try everything in Demo mode.")
                        .font(theme.type.callout)
                        .foregroundStyle(theme.palette.textSecondary)
                    TButton("Turn on Demo mode", systemImage: "play.circle", kind: .primary, fullWidth: true) {
                        model.setDemoMode(true)
                    }
                }
            }
        } else {
            // Hold-to-start when idle (interlock reason shown), Stop + Boost while running (§7.3).
            HeatActionArea()
        }
    }
}

/// Slim status rail: device name, connection, battery + charging, current profile.
struct StatusRail: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Binding var showProfiles: Bool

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
                if !ax { Spacer(minLength: 8) }
                if model.deviceAvailable {
                    BatteryPill(level: dev.battery, charging: dev.isCharging)
                }
            }
            Button {
                showProfiles = true
            } label: {
                HStack(spacing: Space.s) {
                    Circle().fill(dev.activeProfile.color).frame(width: 12, height: 12)
                        .overlay(Circle().stroke(p.stroke, lineWidth: 1))
                    if !ax {
                        Text("Profile")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                    Text(dev.activeProfile.name)
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(p.textPrimary)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(p.textSecondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Space.m)
                .frame(minHeight: 44)
                .themedSurface(.control, stickerShadow: p.accent2)
            }
            .buttonStyle(TTapStyle())
            .accessibilityLabel("Current profile \(dev.activeProfile.name). Double tap to switch.")
            .accessibilityIdentifier("profileChip")
        }
    }
}

struct BatteryPill: View {
    @Environment(\.theme) private var theme
    var level: Double
    var charging: Bool

    var body: some View {
        let p = theme.palette
        let pct = Int((level * 100).rounded())
        let symbol = charging ? "battery.100percent.bolt"
            : (level > 0.6 ? "battery.75percent" : (level > 0.3 ? "battery.50percent" : "battery.25percent"))
        HStack(spacing: Space.xs) {
            Image(systemName: symbol)
                .font(.body.weight(theme.symbolWeight))
                .foregroundStyle(level < 0.2 ? p.danger : p.textPrimary)
            Text("\(pct)%")
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textPrimary)
        }
        .fixedSize()
        .padding(.horizontal, Space.m)
        .frame(minHeight: 40)
        .themedSurface(.capsule, stickerShadow: p.accent2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(pct) percent\(charging ? ", charging" : "")")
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
                    .font(.footnote.weight(.bold))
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
            if !ax { Spacer(minLength: 8) }
            Text(value)
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textPrimary)
                .lineLimit(1)
        }
    }
}

struct ProfilePicker: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var onPick: () -> Void
    var onOpenLibrary: () -> Void = {}

    var body: some View {
        let dev = model.device
        VStack(spacing: Space.m) {
            ForEach(dev.profiles) { profile in
                let selected = profile.id == dev.activeProfileID
                Button {
                    dev.selectProfile(profile.id)
                    onPick()
                } label: {
                    HStack(spacing: Space.m) {
                        Circle().fill(profile.color).frame(width: 18, height: 18)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(profile.name)
                                .font(theme.type.headline)
                                .foregroundStyle(theme.palette.textPrimary)
                            if let bound = ProfilesHub.store(for: model).boundProfile(slot: profile.id), bound.isTerpyEnhanced {
                                Label(bound.ramp != nil ? "Ramp runs with this slot" : "Terpy-enhanced", systemImage: "sparkles")
                                    .font(theme.type.caption)
                                    .foregroundStyle(theme.palette.accentText)
                            }
                        }
                        Spacer()
                        Text("\(profile.tempF)° · \(profile.seconds)s")
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(theme.palette.textSecondary)
                        if selected {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.palette.accentText)
                                .accessibilityHidden(true)   // conveyed by the .isSelected trait
                        }
                    }
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: 52)
                    .themedSurface(.control, state: selected ? .selected : .raised)
                }
                .buttonStyle(TTapStyle())
                .disabled(dev.phase.isRunning || !model.deviceAvailable)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if dev.phase.isRunning {
                Text("Stop the current cycle to switch profiles.")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
            TButton("Open profile library", systemImage: "books.vertical", fullWidth: true) { onOpenLibrary() }
                .accessibilityIdentifier("openLibrary")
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
        let next = ProfilesHub.ramps(for: model).nextRamp
        TCard(compact: true) {
            HStack(spacing: 0) {
                Text("Profiles").font(theme.type.headline).foregroundStyle(p.textPrimary)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(p.textSecondary)
            }
            Text(Self.line(next: next, count: store.profiles.count))
                .font(theme.type.callout)
                .foregroundStyle(p.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens your profile library")
    }

    static func line(next: Profile?, count: Int) -> String {
        if let next { return "Next cycle ramps with " + next.name + "." }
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
                    .font(.body.weight(.semibold))
                    .foregroundStyle(p.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Care").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Text(text).font(theme.type.callout).foregroundStyle(p.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens Care")
    }
}
