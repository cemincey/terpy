import SwiftUI
import TerpyKit

/// Home dashboard (§7.2): status rail, hero heat dial, primary action, quick presets, Today strip.
struct HomeView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State var showProfiles = false
    @State var editProfile = false
    @State var showLibrary = false

    var body: some View {
        let dev = model.device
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
                onAdjust: { dev.setActiveProfileTemp($0) },
                onLongPress: { editProfile = true }
            )
            .environment(\.theme, theme.cappingDynamicType(at: .xLarge))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)

            primaryActions

            VStack(alignment: .leading, spacing: 8) {
                TSectionLabel(text: "Quick presets")
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(dev.profiles) { profile in
                            TButton(profile.name, kind: .chip, isSelected: profile.id == dev.activeProfileID) {
                                dev.selectProfile(profile.id)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 2)
                    .padding(.trailing, 8)
                }
                .scrollIndicators(.hidden)
                if dev.phase.isRunning {
                    Text("Stop the cycle to switch presets.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }

            NavigationLink {
                ProfilesView()
            } label: {
                ProfilesEntryCard()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("profilesEntry")

            // N1 U4: Care gets a Home entry, shown only when something is due.
            if let due = M8Hub.care(model).dueSummary {
                NavigationLink {
                    CareView()
                } label: {
                    CareDueRow(text: due)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("careDue")
            }

            // N1 U1: the strip opens the real Stats screen.
            NavigationLink {
                StatsView()
            } label: {
                TodayStrip()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("todayStrip")
        }
        .heatToasts(model)
        .tSheet(isPresented: $showProfiles, title: "Profiles") {
            ProfilePicker(onPick: { showProfiles = false },
                          onOpenLibrary: { showProfiles = false; showLibrary = true })
        }
        .tSheet(isPresented: $editProfile, title: "Edit \(dev.activeProfile.name)") {
            SlotQuickEditView { editProfile = false }
        }
        .navigationDestination(isPresented: $showLibrary) { ProfilesView() }
        .slotReviewSheet(ProfilesHub.flow(for: model))
        .task { ProfilesHub.start(model) }
    }

    @ViewBuilder private var primaryActions: some View {
        let dev = model.device
        if let err = dev.actionError {
            TCard {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(theme.type.callout)
                    .foregroundStyle(theme.palette.textPrimary)
                TButton("Dismiss", fullWidth: true) { dev.actionError = nil }
            }
        }
        if !model.deviceAvailable {
            TCard {
                if case .device(_) = dev.source {
                    HStack(spacing: 10) {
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
        let row = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                     : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        let badges = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(spacing: 6))
        VStack(alignment: .leading, spacing: 10) {
            row {
                VStack(alignment: .leading, spacing: 4) {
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
                HStack(spacing: 8) {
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
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .themedSurface(.control, stickerShadow: p.accent2)
            }
            .buttonStyle(.plain)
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
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.body.weight(theme.symbolWeight))
                .foregroundStyle(level < 0.2 ? p.danger : p.textPrimary)
            Text("\(pct)%")
                .font(theme.type.numeralsSmall)
                .foregroundStyle(p.textPrimary)
        }
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .themedSurface(.capsule, stickerShadow: p.accent2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(pct) percent\(charging ? ", charging" : "")")
    }
}

/// "Today" strip: dabs, best Rip Score, faceoff record. Opens Stats.
struct TodayStrip: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let dev = model.device
        TCard(padding: 14) {
            HStack(spacing: 0) {
                Text("Stats")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(p.textSecondary)
            }
            HStack(alignment: .top, spacing: 0) {
                // N1 U2: label what each number is (only the first is today's).
                stat("\(dev.todayDabs)", "Dabs today")
                divider
                stat("\(dev.bestRipScore)", "Best Rip Score")
                divider
                stat("\(dev.faceoffWins)–\(dev.faceoffLosses)", "Faceoffs W–L")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens stats")
    }

    private var divider: some View {
        Rectangle().fill(theme.palette.track).frame(width: 1, height: 36)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(theme.type.numerals)
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)   // three columns: shrink big numerals rather than clip
            Text(label)
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ProfilePicker: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var onPick: () -> Void
    var onOpenLibrary: () -> Void = {}

    var body: some View {
        let dev = model.device
        VStack(spacing: 12) {
            ForEach(dev.profiles) { profile in
                let selected = profile.id == dev.activeProfileID
                Button {
                    dev.selectProfile(profile.id)
                    onPick()
                } label: {
                    HStack(spacing: 12) {
                        Circle().fill(profile.color).frame(width: 18, height: 18)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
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
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .themedSurface(.control, state: selected ? .selected : .raised)
                }
                .buttonStyle(.plain)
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
        TCard(padding: 14) {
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
        TCard(padding: 14) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(p.warning)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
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
