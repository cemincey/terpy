import SwiftUI

/// Home dashboard (§7.2): status rail, hero heat dial, primary action, quick presets, Today strip.
struct HomeView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State var showProfiles = false
    @State var editProfile = false

    var body: some View {
        let demo = model.demo
        TScreen(id: "home") {
            StatusRail(showProfiles: $showProfiles)

            TDial(
                heaterF: model.deviceAvailable ? demo.heaterF : 0,
                targetF: demo.targetF,
                phase: model.deviceAvailable ? demo.phase : .idle,
                progress: demo.progress,
                timeRemaining: demo.timeRemaining,
                boostCount: demo.boostCount,
                profileColor: demo.activeProfile.color,
                useCelsius: model.units == .celsius,
                animated: !model.screenshotMode,
                diameter: 280,
                onAdjust: { demo.targetF = $0 },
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
                        ForEach(demo.profiles) { profile in
                            TButton(profile.name, kind: .chip, isSelected: profile.id == demo.activeProfileID) {
                                demo.selectProfile(profile.id)
                            }
                        }
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 2)
                    .padding(.trailing, 8)
                }
                .scrollIndicators(.hidden)
                if demo.phase.isRunning {
                    Text("Stop the cycle to switch presets.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }

            NavigationLink {
                StatsPlaceholderView()
            } label: {
                TodayStrip()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("todayStrip")
        }
        .tSheet(isPresented: $showProfiles, title: "Profiles") {
            ProfilePicker { showProfiles = false }
        }
        .tSheet(isPresented: $editProfile, title: "Edit \(demo.activeProfile.name)") {
            ProfileEditor()
        }
    }

    @ViewBuilder private var primaryActions: some View {
        let demo = model.demo
        if !model.deviceAvailable {
            TCard {
                Text("No device connected")
                    .font(theme.type.headline)
                    .foregroundStyle(theme.palette.textPrimary)
                Text("Bluetooth pairing arrives next. Until then, Demo mode shows the full dashboard.")
                    .font(theme.type.callout)
                    .foregroundStyle(theme.palette.textSecondary)
                TButton("Turn on Demo mode", systemImage: "play.circle", kind: .primary, fullWidth: true) {
                    model.setDemoMode(true)
                }
            }
        } else if demo.phase.isRunning && demo.phase != .cooldown {
            let layout = dynamicType.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12))
                                                         : AnyLayout(HStackLayout(spacing: 12))
            layout {
                TButton("Stop", systemImage: "stop.fill", kind: .destructive, fullWidth: true) {
                    demo.stopHeat()
                }
                .accessibilityIdentifier("action.stop")
                TButton("Boost", systemImage: "bolt.fill", kind: .secondary, fullWidth: dynamicType.isAccessibilitySize) {
                    demo.boost()
                }
            }
        } else {
            TButton("Start heat", systemImage: "flame.fill", kind: .primary, fullWidth: true) {
                Haptics.tick(theme)
                demo.startHeat()
            }
            .disabled(demo.phase == .cooldown)
            .accessibilityIdentifier("action.start")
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
        let demo = model.demo
        let ax = dynamicType.isAccessibilitySize
        let row = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                     : AnyLayout(HStackLayout(alignment: .center, spacing: 10))
        let badges = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                        : AnyLayout(HStackLayout(spacing: 6))
        VStack(alignment: .leading, spacing: 10) {
            row {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.deviceAvailable ? demo.deviceName : "Terpy")
                        .font(theme.type.title)
                        .foregroundStyle(p.textPrimary)
                    badges {
                        if model.deviceAvailable {
                            TBadge("Connected", systemImage: "dot.radiowaves.left.and.right", tone: .success)
                        } else {
                            TBadge("Not connected", systemImage: "antenna.radiowaves.left.and.right.slash", tone: .neutral)
                        }
                        if model.demoMode { TBadge("Demo", systemImage: "play.circle.fill", tone: .accent) }
                    }
                }
                if !ax { Spacer(minLength: 8) }
                if model.deviceAvailable {
                    BatteryPill(level: demo.battery, charging: demo.isCharging)
                }
            }
            Button {
                showProfiles = true
            } label: {
                HStack(spacing: 8) {
                    Circle().fill(demo.activeProfile.color).frame(width: 12, height: 12)
                        .overlay(Circle().stroke(p.stroke, lineWidth: 1))
                    if !ax {
                        Text("Profile")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                    Text(demo.activeProfile.name)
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
            .accessibilityLabel("Current profile \(demo.activeProfile.name). Double tap to switch.")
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
        let demo = model.demo
        TCard(padding: 14) {
            HStack(spacing: 0) {
                Text("Today")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(p.textSecondary)
            }
            HStack(alignment: .top, spacing: 0) {
                stat("\(demo.todayDabs)", "Dabs")
                divider
                stat("\(demo.bestRipScore)", "Best Rip Score")
                divider
                stat("\(demo.faceoffWins)–\(demo.faceoffLosses)", "Faceoffs")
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

    var body: some View {
        let demo = model.demo
        VStack(spacing: 12) {
            ForEach(demo.profiles) { profile in
                let selected = profile.id == demo.activeProfileID
                Button {
                    demo.selectProfile(profile.id)
                    onPick()
                } label: {
                    HStack(spacing: 12) {
                        Circle().fill(profile.color).frame(width: 18, height: 18)
                        Text(profile.name)
                            .font(theme.type.headline)
                            .foregroundStyle(theme.palette.textPrimary)
                        Spacer()
                        Text("\(profile.tempF)° · \(profile.seconds)s")
                            .font(theme.type.numeralsSmall)
                            .foregroundStyle(theme.palette.textSecondary)
                        if selected {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.palette.accentText)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 52)
                    .themedSurface(.control, state: selected ? .selected : .raised)
                }
                .buttonStyle(.plain)
                .disabled(demo.phase.isRunning)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if demo.phase.isRunning {
                Text("Stop the current cycle to switch profiles.")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
    }
}

struct ProfileEditor: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let demo = model.demo
        VStack(spacing: 20) {
            TSlider("Temperature", value: Binding(get: { demo.targetF }, set: { demo.targetF = $0 }),
                    in: DemoDeviceSource.tempRangeF, step: 5) { "\(Int($0))°F" }
            TSlider("Time", value: Binding(
                get: { Double(demo.activeProfile.seconds) },
                set: { v in
                    if let i = demo.profiles.firstIndex(where: { $0.id == demo.activeProfileID }) {
                        demo.profiles[i].seconds = Int(v)
                    }
                }), in: 15...120, step: 5) { "\(Int($0)) s" }
        }
    }
}

struct StatsPlaceholderView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        TScreen(id: "stats", title: "Stats", subtitle: "Session history and charts arrive in M8.", showsNavBar: true) {
            TCard {
                TGauge(value: 0.6, label: "Dabs this week", valueText: "12", style: .bar)
                TGauge(value: 0.87, label: "Best Rip Score", valueText: "87", style: .bar)
            }
        }
    }
}
