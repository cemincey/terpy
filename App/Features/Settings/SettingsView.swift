import SwiftUI

/// Settings (§7.10): the index. Theme, units and Demo live here; everything else is one level
/// down (Stats, Device, Care, 1v1, Notifications, Background, Data & privacy, Advanced, About).
struct SettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var confirmRampReset = false
    @State private var rampResetDone = false
    @State private var matchIcon = AlternateIcons.shared.matchIconToTheme
    @State private var confirmForget = false
    @State private var confirmOnboarding = false

    var body: some View {
        let p = theme.palette
        let settings = M8Hub.settings(model)
        TScreen(id: "settings", title: "Settings") {
            TSectionLabel(text: "Your data")
            TCard {
                SettingsLinkRow(title: "Stats & history", detail: "Sessions, charts, export", systemImage: "chart.bar.xaxis",
                                accessibilityID: "settings.stats") { StatsView() }
                SettingsLinkRow(title: "Care & maintenance", detail: "Cleaning, parts, battery, help", systemImage: "sparkles",
                                accessibilityID: "settings.care") { CareView() }
            }

            TSectionLabel(text: "Theme")
            ThemePickerGrid(selection: model.themeID) { model.setTheme($0) }
            TCard {
                Text("Appearance")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                if model.themeID.supportsLight {
                    TSegmented(AppearanceMode.allCases,
                               selection: Binding(get: { model.appearance }, set: { model.setAppearance($0) }),
                               groupLabel: "Appearance") { $0.label }
                } else {
                    Text("\(model.themeID.displayName) is dark-only; your light/system choice returns when you switch themes.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
                TToggle("Match icon to theme",
                        isOn: Binding(get: { matchIcon }, set: { setMatchIcon($0) }),
                        accessibilityID: "toggle.matchIcon")
                Text("iOS shows an alert each time the app icon changes, so this is off by default. Sage and Grandaddy Purp have their own icons; the other themes use the Terpy T. An icon you choose under App icon wins over this switch.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                // §5.4: pick any icon you own, and browse the rest of the Collection.
                SettingsLinkRow(title: "App icon", detail: AlternateIcons.shared.current?.displayName ?? "Terpy T",
                                systemImage: "app.badge", accessibilityID: "settings.appIcon") { CollectionAppIconPicker() }
                SettingsLinkRow(title: "Collection", detail: "Accents, dial skins, win effects, looks",
                                systemImage: "square.grid.2x2", accessibilityID: "settings.collection") { CollectionView() }
                if let err = AlternateIcons.shared.lastError {
                    TNote(err, tone: .error)
                }
            }
            .onChange(of: model.themeID) { _, newID in
                guard matchIcon else { return }
                Task { await AlternateIcons.shared.applyForTheme(iconName: ThemeCatalog.appIconName(newID)) }
            }

            TSectionLabel(text: "Units & feel")
            TCard {
                Text("Temperature")
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                TSegmented(TempUnit.allCases,
                           selection: Binding(get: { model.units }, set: { model.setUnits($0) }),
                           groupLabel: "Temperature unit") { $0.label }
                Text("Haptics")
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                TSegmented(HapticsLevel.allCases,
                           selection: Binding(get: { model.haptics }, set: { model.setHaptics($0) }),
                           groupLabel: "Haptics") { $0.label }
                TToggle("Sound effects", isOn: Binding(get: { model.soundEffects },
                                                       set: { model.setSoundEffects($0) }),
                        accessibilityID: "toggle.sound")
                Text("Short, quiet sounds for Ready, results and wins. They follow the silent switch and never interrupt your music.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                TToggle("Reduce motion", isOn: Binding(get: { model.reduceMotionOverride },
                                                       set: { model.setReduceMotion($0) }))
                TToggle("Reduce transparency", isOn: Binding(get: { model.reduceTransparencyOverride },
                                                             set: { model.setReduceTransparency($0) }))
            }

            TSectionLabel(text: "Demo")
            TCard {
                TToggle("Demo mode", isOn: Binding(get: { model.demoMode }, set: { model.setDemoMode($0) }),
                        accessibilityID: "toggle.demo")
                Text("Shows a simulated Proxy so you can try every screen without a device. Nothing is sent over Bluetooth.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }

            TSectionLabel(text: "Device")
            deviceCard

            TSectionLabel(text: "1v1")
            TCard {
                SettingsLinkRow(title: "Roster", detail: "Rename bots, parody aliases", systemImage: "person.2",
                                accessibilityID: "settings.roster") {
                    FaceoffRosterSettingsView(store: FaceoffHub.store(for: model))
                }
                HouseSettingsToggle()   // N5 §6.7: The House master switch
            }

            TSectionLabel(text: "App")
            TCard {
                SettingsLinkRow(title: "Notifications", detail: "Choose each kind", systemImage: "bell.badge",
                                accessibilityID: "settings.notifications") { NotificationSettingsView() }
                SettingsLinkRow(title: "Data & privacy", detail: "Backup, restore, export, reset", systemImage: "externaldrive",
                                accessibilityID: "settings.data") { DataPrivacyView() }
                // M5 ramp governor memory (per device). Doesn't touch profiles, slots or the device.
                TButton(rampResetDone ? "Ramp learning reset" : "Reset ramp learning",
                        systemImage: rampResetDone ? "checkmark" : "arrow.uturn.backward") {
                    confirmRampReset = true
                }
                .disabled(rampResetDone)
                .accessibilityHint("Forgets how ramps have been adjusting to this device. Profiles stay as they are.")
                .accessibilityIdentifier("settings.resetRampLearning")
                .confirmationDialog("Reset ramp learning?", isPresented: $confirmRampReset, titleVisibility: .visible) {
                    Button("Reset", role: .destructive) {
                        ProfilesHub.ramps(for: model).resetMemory()
                        rampResetDone = true
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Ramps start learning this device's response again from the next cycle. Profiles and slots aren't changed.")
                }
            }

            BackgroundSettingsSection()   // M9: signing expiry, Lock Screen activity, widgets, background log

            TSectionLabel(text: "Advanced")
            TCard {
                TToggle("Show advanced", isOn: Binding(get: { settings.advancedEnabled }, set: { settings.advancedEnabled = $0 }),
                        accessibilityID: "toggle.advanced")
                if settings.advancedEnabled {
                    SettingsLinkRow(title: "Advanced console", detail: "Path browser, read/watch, raw frames",
                                    systemImage: "terminal", accessibilityID: "settings.advanced") { AdvancedView() }
                    SettingsLinkRow(title: "Diagnostics", detail: "RSSI, MTU, events, frame log", systemImage: "waveform.path.ecg",
                                    accessibilityID: "settings.diagnostics") { DiagnosticsView() }
                }
            }

            TSectionLabel(text: "About")
            TCard {
                row("Version", Self.version)
                SettingsLinkRow(title: "About Terpy", detail: "Signing, licenses, disclaimers", systemImage: "info.circle",
                                accessibilityID: "settings.about") { AboutView() }
                onboardingAgain
            }
        }
    }

    /// Re-entering onboarding replaces the whole app with the welcome flow, so it asks first and waits
    /// for any running cycle to end (the cycle strip's Stop would be gone with the tab bar).
    @ViewBuilder private var onboardingAgain: some View {
        let running = model.device.phase.isRunning
        TButton("Show onboarding again", systemImage: "arrow.counterclockwise") { confirmOnboarding = true }
            .disabled(running)
            .accessibilityIdentifier("settings.showOnboarding")
            .confirmationDialog("Show onboarding again?", isPresented: $confirmOnboarding, titleVisibility: .visible) {
                Button("Show onboarding") { OnboardingEntry.restart(model) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Takes you back through the welcome steps. Nothing is deleted.")
            }
        if running { DisabledReason("A heat cycle is running. Stop it first, then you can restart onboarding.") }
    }

    @ViewBuilder private var deviceCard: some View {
        let p = theme.palette
        let dev = model.device
        TCard {
            if let claimed = model.connections.primary {
                row("Name", claimed.nickname)
                row("Status", model.demoMode ? "Demo mode on" : dev.link.label)
                if let fw = dev.info?.firmware { row("Firmware", fw.display) }
                if let c = dev.info?.chamber { row("Chamber", c.label) }
                if let note = dev.backupNote {
                    Text(note).font(theme.type.caption).foregroundStyle(p.textSecondary)
                }
            }
            if model.connections.primary != nil || model.demoMode {
                SettingsLinkRow(title: "Device settings", detail: "Caps, battery, name, faults, power",
                                systemImage: "slider.horizontal.3", accessibilityID: "settings.device") { DeviceSettingsView() }
            }
            if let claimed = model.connections.primary {
                if !model.demoMode {
                    TButton("Reconnect", systemImage: "arrow.clockwise", fullWidth: true) { dev.retry() }
                }
                TButton("Forget this device", systemImage: "trash", kind: .destructive, fullWidth: true) {
                    confirmForget = true
                }
                .accessibilityIdentifier("settings.forgetDevice")
                .confirmationDialog("Forget \(claimed.nickname)?", isPresented: $confirmForget, titleVisibility: .visible) {
                    Button("Forget device", role: .destructive) {
                        if model.demoMode { model.connections.forget(claimed.id) } else { dev.forgetDevice() }
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Terpy disconnects from it and stops controlling it until you claim a device again.\(dev.phase.isRunning ? " Your device is heating right now: Stop it first, because forgetting does not stop a running cycle." : "")")
                }
            } else {
                Text("No device claimed yet. Claim your Puffco to control it; Terpy never connects to anything else.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                TButton("Claim a device", systemImage: "dot.radiowaves.left.and.right", kind: .primary, fullWidth: true) {
                    OnboardingEntry.claim(model)
                }
                .disabled(dev.phase.isRunning)
                if dev.phase.isRunning { DisabledReason("A heat cycle is running. Stop it first, then you can claim a device.") }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        AdaptiveRow {
            Text(title).font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
            Spacer()
            Text(value).font(theme.type.numeralsSmall).foregroundStyle(theme.palette.textSecondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private func setMatchIcon(_ on: Bool) {
        matchIcon = on
        AlternateIcons.shared.matchIconToTheme = on
        guard on else { return }   // turning it off leaves the current icon alone (no extra iOS alert)
        let name = ThemeCatalog.appIconName(model.themeID)
        Task { await AlternateIcons.shared.applyForTheme(iconName: name) }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
}

struct LicensesView: View {
    @Environment(\.theme) private var theme

    var body: some View {
        TScreen(id: "licenses", title: "Font licenses", subtitle: "SIL Open Font License 1.1", showsNavBar: true) {
            ForEach(TerpyFonts.licenses, id: \.file) { item in
                TCard {
                    Text(item.family)
                        .font(theme.type.headline)
                        .foregroundStyle(theme.palette.textPrimary)
                    Text(TerpyFonts.licenseText(item.file))
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .textSelection(.enabled)
                }
            }
        }
    }
}
