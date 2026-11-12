import SwiftUI

/// Settings (§7.10): the index. Theme, units and Demo live here; everything else is one level
/// down (Stats, Device, Care, 1v1, Notifications, Background, Data & privacy, Advanced, About).
struct SettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var confirmRampReset = false
    @State private var rampResetDone = false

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
            TCard {
                ForEach(ThemeID.allCases) { id in
                    ThemeRow(id: id, selected: id == model.themeID) { model.setTheme(id) }
                }
                Text("Appearance")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                    .padding(.top, 4)
                if model.themeID.supportsLight {
                    TSegmented(AppearanceMode.allCases,
                               selection: Binding(get: { model.appearance }, set: { model.setAppearance($0) })) { $0.label }
                } else {
                    Text("Tagged is dark-only; your light/system choice returns when you switch themes.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }

            TSectionLabel(text: "Units & feel")
            TCard {
                Text("Temperature")
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                TSegmented(TempUnit.allCases,
                           selection: Binding(get: { model.units }, set: { model.setUnits($0) })) { $0.label }
                Text("Haptics")
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                TSegmented(HapticsLevel.allCases,
                           selection: Binding(get: { model.haptics }, set: { model.setHaptics($0) })) { $0.label }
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
                TButton("Show onboarding again", systemImage: "arrow.counterclockwise") {
                    model.restartOnboarding()
                }
            }
        }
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
                    if model.demoMode { model.connections.forget(claimed.id) } else { dev.forgetDevice() }
                }
            } else {
                Text("No device claimed yet. Claim your Puffco to control it; Terpy never connects to anything else.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                TButton("Claim a device", systemImage: "dot.radiowaves.left.and.right", kind: .primary, fullWidth: true) {
                    model.startClaiming()
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
            Spacer()
            Text(value).font(theme.type.numeralsSmall).foregroundStyle(theme.palette.textSecondary)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
}

/// One selectable theme with a palette preview.
struct ThemeRow: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    var id: ThemeID
    var selected: Bool
    var action: () -> Void

    var body: some View {
        let p = theme.palette
        let preview = Theme.make(id, ThemeContext(dark: id == .tagged ? true : theme.isDark))
        let stack = dynamicType.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                    : AnyLayout(HStackLayout(spacing: 12))
        Button(action: action) {
            HStack(spacing: 12) {
              stack {
                HStack(spacing: -6) {
                    ForEach(Array([preview.palette.background, preview.palette.accent, preview.palette.accent2]
                        .enumerated()), id: \.offset) { _, c in
                        Circle().fill(c).frame(width: 22, height: 22)
                            .overlay(Circle().stroke(p.textSecondary.opacity(0.5), lineWidth: 1))
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(id.displayName)
                        .font(theme.type.body.weight(.semibold))
                        .foregroundStyle(p.textPrimary)
                    Text(id.tagline)
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
              }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? p.accentText : p.textSecondary)
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("theme.\(id.rawValue)")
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
