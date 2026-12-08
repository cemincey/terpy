import SwiftUI
import TerpyKit

/// Settings → Device (§7.10). Shows only what the connected device answers: a row whose path
/// didn't read back is hidden, not disabled. Every write is read back before it shows as saved.
/// Power, pairing and restore actions each sit behind a confirm.
struct DeviceSettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var readout: DeviceSettingsReadout?
    @State private var loading = false
    @State private var message: String?
    @State private var errorText: String?
    @State private var nameDraft = ""
    @State private var confirm: Confirm?
    @State private var hasOriginals = false
    /// Which card the last write belongs to, so its result shows next to the control that caused it.
    @State private var resultSection: ResultSection?
    @State private var readFailed = false

    enum ResultSection { case lights, clock, name, odometer, pairing, power }

    enum Confirm: String, Identifiable {
        case sleep, powerOff, sweep, forgetPairings, restoreOriginals, resetTrip
        var id: String { rawValue }
        var title: String {
            switch self {
            case .sleep: "Put the device to sleep?"
            case .powerOff: "Power the device off?"
            case .sweep: "Show the battery LED sweep?"
            case .forgetPairings: "Forget all pairings on the device?"
            case .restoreOriginals: "Restore the original profiles?"
            case .resetTrip: "Reset the trip counter?"
            }
        }
        var message: String {
            switch self {
            case .sleep: "Any running cycle stops. Wake it with the device button."
            case .powerOff: "Any running cycle stops. Terpy disconnects until you turn it back on."
            case .sweep: "The device lights show its battery level. Nothing else changes."
            case .forgetPairings: "Every phone paired with this Puffco is forgotten, including this one. Afterwards: iOS Settings → Bluetooth → forget the Puffco, then tap Claim a device in Terpy's Settings."
            case .restoreOriginals: "Writes back the four slots exactly as Terpy first read them. Terpy saves a copy of the current slots first."
            case .resetTrip: "Sets the trip dabs and trip time to zero. Lifetime totals don't change."
            }
        }
        var button: String {
            switch self {
            case .sleep: "Sleep"
            case .powerOff: "Power off"
            case .sweep: "Show sweep"
            case .forgetPairings: "Forget pairings"
            case .restoreOriginals: "Restore"
            case .resetTrip: "Reset trip"
            }
        }
        var destructive: Bool { self == .forgetPairings || self == .powerOff || self == .restoreOriginals }
    }

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let settings = M8Hub.settings(model)
        TScreen(id: "settings.device", title: "Device settings", subtitle: dev.deviceName, showsNavBar: true, mode: .laboratory) {
            capsCard(settings)
            pearlsCard(settings)
            connectionNotesCard

            if dev.settingsSession == nil {
                TCard {
                    Text(dev.isDemo ? "The demo device is starting…" : "Connect your Puffco to change device settings.")
                        .font(theme.type.callout).foregroundStyle(p.textSecondary)
                    if !dev.isDemo {
                        SettingsValueRow("Status", dev.link.label)
                        OfflineActions()
                    } else {
                        TButton("Restart Demo", systemImage: "arrow.clockwise", fullWidth: true) { dev.retry() }
                    }
                }
            } else if loading && readout == nil {
                TCard { TLoader("Reading the device…", tinted: true) }
            } else if readout == nil {
                // The read finished without an answer: say so and offer the way forward, not a blank page.
                TCard {
                    Label("Couldn't read the device's settings", systemImage: "exclamationmark.triangle.fill")
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                    Text(readFailed ? "The device didn't answer. Keep it awake and close, then try again."
                                    : "Nothing has been read yet.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                    TButton("Retry", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { Task { await load() } }
                        .accessibilityIdentifier("deviceSettings.retry")
                    TButton("Reconnect", systemImage: "antenna.radiowaves.left.and.right", fullWidth: true) { dev.retry() }
                }
            }

            if let r = readout, dev.settingsSession != nil {
                deviceCards(r, settings)
            }
        }
        .task(id: dev.link.isConnected) { await load() }
        .refreshable { await load() }
        .confirmationDialog(confirm?.title ?? "", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
                            titleVisibility: .visible, presenting: confirm) { c in
            Button(c.button, role: c.destructive ? .destructive : nil) { Task { await run(c) } }
            Button("Cancel", role: .cancel) {}
        } message: { c in
            Text(c.message)
        }
    }

    // MARK: Cards

    /// Link and timing notes moved here from the Dab scroll in V2. Contextual strips on Dab still
    /// say when something is wrong; this is the stable explanation.
    private var connectionNotesCard: some View {
        let p = theme.palette
        let dev = model.device
        return VStack(alignment: .leading, spacing: theme.space.rowGap) {
            TSectionLabel(text: "Link & timing")
            TCard {
                SettingsValueRow("Connection", dev.link.label)
                if let detail = dev.link.detail {
                    Text(detail)
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("If the Puffco app is open, close it — only one app can hold the connection. Wake the device with a button press if Terpy can't find it.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(TimingDisagreement.explanation)
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let d = dev.deviceRemainingDifference {
                    Text("Right now the device says \(d)s left.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }
        }
    }

    private func capsCard(_ settings: SettingsStore) -> some View {
        let unit = model.units
        return VStack(alignment: .leading, spacing: theme.space.rowGap) {
            TSectionLabel(text: "Heat safety")
            TCard {
                TSlider("Warn above", value: Binding(get: { settings.warnAboveF },
                                                     set: { settings.setCaps(warn: $0, never: settings.neverExceedF) }),
                        in: SettingsStore.capRange, step: 5) { M8Format.temp($0, unit) }
                SettingsNote("Boost is refused when it would pass this. Default \(M8Format.temp(560, unit)).")
                TSlider("Never exceed", value: Binding(get: { settings.neverExceedF },
                                                       set: { settings.setCaps(warn: min(settings.warnAboveF, $0), never: $0) }),
                        in: SettingsStore.capRange, step: 5) { M8Format.temp($0, unit) }
                SettingsNote("Terpy's own ceiling; it can't be set above the device-safety floor (\(M8Format.temp(590, unit))).")
                SettingsValueRow("Hold to start", "Always on")
                SettingsNote("Heat starts only from a deliberate hold in Terpy or the device button. That isn't switchable.")
            }
        }
    }

    /// R13/R15: pearls, glass and cap change the air the draw sensor sees, not the heat. Calibrating
    /// here keeps a rattle from reading as an extra pull; temperature, time and every heat path are
    /// untouched.
    private func pearlsCard(_ settings: SettingsStore) -> some View {
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            TSectionLabel(text: "Chamber setup")
            TCard {
                Text("Terp pearls").font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
                TSegmented(TerpPearlSize.allCases, selection: Binding(get: { settings.terpPearls },
                                                                     set: { settings.terpPearls = $0 }),
                           groupLabel: "Terp pearl size") { $0.shortLabel }
                Text("Glass").font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
                TSegmented(ChamberGlass.allCases, selection: Binding(get: { settings.chamberGlass },
                                                                     set: { settings.chamberGlass = $0 }),
                           groupLabel: "Glass") { $0.shortLabel }
                Text("Cap").font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
                TSegmented(ChamberCap.allCases, selection: Binding(get: { settings.chamberCap },
                                                                   set: { settings.chamberCap = $0 }),
                           groupLabel: "Cap") { $0.shortLabel }
                SettingsNote("Millimetres for the pearl; pick what is actually in the chamber. Pearls, glass and cap all rattle or leak the draw reading, so Terpy widens its pull windows and slightly lowers the rise a pull needs. Heat, temperature and time are unchanged.")
            }
        }
    }

    @ViewBuilder
    private func deviceCards(_ r: DeviceSettingsReadout, _ settings: SettingsStore) -> some View {
        let p = theme.palette
        let dev = model.device
        if r.stealth != nil || r.chargeLimitPercent != nil || r.lowBatteryPercent != nil {
            TSectionLabel(text: "Lights & battery")
            TCard {
                if let stealth = r.stealth {
                    TToggle("Stealth (LEDs off while heating)", isOn: Binding(get: { stealth }, set: { v in
                        write(.lights) { try await dev.setDeviceStealth(v) } done: { "Stealth \(v ? "on" : "off")." }
                    }))
                }
                if let limit = r.chargeLimitPercent {
                    Text("Charge limit").font(theme.type.body).foregroundStyle(p.textPrimary)
                    TSegmented(ChargeLimitSetting.allCases, selection: Binding(
                        get: { chargeOption(limit) },
                        set: { v in write(.lights) { try await dev.setChargeLimit(v) } done: { "Charge limit \(v.rawValue) %." } }),
                        groupLabel: "Charge limit") { "\($0.rawValue) %" }
                    if (try? ChargeLimitSetting(percent: limit)) == nil {
                        SettingsNote("The device is set to \(Int(limit)) %, which Terpy doesn't offer. Pick one to change it.")
                    }
                    SettingsNote("Stopping at 80–90 % slows battery wear.")
                }
                if let low = r.lowBatteryPercent {
                    Text("Low-battery warning").font(theme.type.body).foregroundStyle(p.textPrimary)
                    TSegmented(LowBatteryWarningSetting.allCases, selection: Binding(
                        get: { (try? LowBatteryWarningSetting(percent: low)) ?? .fifteen },
                        set: { v in write(.lights) { try await dev.setLowBatteryWarning(v) } done: { "Low-battery warning at \(v.rawValue) %." } }),
                        groupLabel: "Low-battery warning") { "\($0.rawValue) %" }
                }
                resultNote(.lights)
            }
        }

        if let drift = r.clockDriftS {
            TSectionLabel(text: "Clock")
            TCard {
                TToggle("Sync clock on connect", isOn: Binding(get: { settings.autoClockSync }, set: { settings.autoClockSync = $0 }))
                SettingsValueRow("Device clock", abs(drift) < 60 ? "In sync (\(Int(drift)) s)" : "\(Int(abs(drift))) s \(drift < 0 ? "behind" : "ahead")")
                TButton("Sync now", systemImage: "clock.arrow.circlepath", fullWidth: true) {
                    write(.clock) { _ = try await dev.syncClockIfNeeded(force: true) } done: { "Clock set to the phone's time." }
                }
                resultNote(.clock)
                SettingsNote("Syncs when the device is off by 60 s or more. The fault log uses this clock.")
            }
        }

        if r.deviceName != nil {
            TSectionLabel(text: "Name")
            TCard {
                TextField("Device name", text: $nameDraft)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                    .padding(Space.m)
                    .frame(minHeight: 44)
                    .themedSurface(.control)
                let clean = DeviceNameRule.sanitize(nameDraft)
                SettingsNote("\(clean.utf8.count)/\(DeviceNameRule.maxBytes) bytes" + (DeviceNameRule.wouldChange(nameDraft) && !clean.isEmpty ? " · saved as \"\(clean)\"" : ""))
                TButton("Save name to device", systemImage: "checkmark", kind: .primary, fullWidth: true) {
                    let draft = nameDraft
                    write(.name) { let saved = try await dev.renameOnDevice(draft); nameDraft = saved } done: { "Name saved and verified." }
                }
                resultNote(.name)
            }
        }

        if r.hasOdometer || r.hasTrip {
            TSectionLabel(text: "Odometer")
            TCard {
                if let d = r.odometer.lifetimeDabs { SettingsValueRow("Lifetime dabs (device)", "\(d)") }
                SettingsValueRow("Dabs Terpy logged", "\(M8Hub.stats(model).countedTotal)")
                if let t = r.odometer.lifetimeHeatSeconds { SettingsValueRow("Lifetime heat time", M8Format.duration(Double(t))) }
                if r.hasTrip {
                    SettingsValueRow("Trip dabs", r.odometer.tripDabs.map(String.init) ?? "—")
                    SettingsValueRow("Trip heat time", r.odometer.tripHeatSeconds.map { M8Format.duration(Double($0)) } ?? "—")
                    TButton("Reset trip counter", systemImage: "arrow.counterclockwise", fullWidth: true) { confirm = .resetTrip }
                }
                resultNote(.odometer)
            }
        }

        if let faults = r.faults {
            TSectionLabel(text: "Fault log")
            TCard {
                if faults.isEmpty {
                    SettingsNote("No faults recorded.")
                }
                ForEach(Array(faults.enumerated()), id: \.offset) { _, f in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        AdaptiveRow {
                            Text(f.title).font(theme.type.body.weight(.semibold)).foregroundStyle(p.textPrimary)
                            Spacer()
                            if let sev = f.code?.severity { TBadge(sev.rawValue.capitalized, tone: tone(sev)) }
                        }
                        Text(f.clockLikelyUnset ? "Date unknown (device clock wasn't set)" : M8Format.date(f.date))
                            .font(theme.type.caption).foregroundStyle(p.textSecondary)
                        Text(f.fix).font(theme.type.callout).foregroundStyle(p.textPrimary)
                    }
                    .padding(.vertical, Space.xs)
                }
                SettingsNote("Fixes are Terpy's plain-English suggestions, not Puffco's wording. If a fault keeps coming back, contact Puffco support.")
            }
        }

        TSectionLabel(text: "Firmware")
        TCard {
            SettingsValueRow("Installed", dev.info?.firmware?.display ?? "Unknown")
            SettingsNote("Read-only. Terpy never flashes firmware; updates go through the official Puffco app.")
        }

        let running = dev.phase.isRunning
        TSectionLabel(text: "Pairing & recovery")
        TCard {
            if hasOriginals && !dev.isDemo {
                TButton("Restore original profiles", systemImage: "clock.arrow.2.circlepath", fullWidth: true) { confirm = .restoreOriginals }
                    .disabled(running)
                if running {
                    DisabledReason("A heat cycle is running. Stop it first, then you can restore the original profiles.")
                } else {
                    SettingsNote("Uses the backup Terpy made the first time it connected.")
                }
            }
            TButton("Forget all pairings", systemImage: "link.badge.plus", kind: .destructive, fullWidth: true) { confirm = .forgetPairings }
            resultNote(.pairing)
        }

        TSectionLabel(text: "Power")
        TCard {
            TButton("Sleep", systemImage: "moon.zzz", fullWidth: true) { confirm = .sleep }
                .disabled(running)
            TButton("Battery LED sweep", systemImage: "battery.75percent", fullWidth: true) { confirm = .sweep }
            TButton("Power off", systemImage: "power", kind: .destructive, fullWidth: true) { confirm = .powerOff }
                .disabled(running)
            if running {
                DisabledReason("A heat cycle is running. Stop it first, then you can sleep or power off the device.")
            }
            resultNote(.power)
        }
    }

    /// The result of the last write, shown inside the card whose control caused it.
    @ViewBuilder
    private func resultNote(_ section: ResultSection) -> some View {
        if resultSection == section {
            if let message {
                TNote(message, tone: .success) { self.message = nil }
            }
            if let errorText {
                TNote(errorText, tone: .error) { self.errorText = nil }
            }
        }
    }

    private func section(for c: Confirm) -> ResultSection {
        switch c {
        case .sleep, .powerOff, .sweep: .power
        case .forgetPairings, .restoreOriginals: .pairing
        case .resetTrip: .odometer
        }
    }

    private func chargeOption(_ limit: Double) -> ChargeLimitSetting {
        if let exact = try? ChargeLimitSetting(percent: limit) { return exact }
        let decoded = ChargeLimitSetting.decode(LE.f32(Float(limit)))
        return decoded?.nearest ?? .full
    }

    private func tone(_ s: FaultLogCode.Severity) -> TBadgeTone {
        switch s.rawValue {
        case "info": .neutral
        case "warning": .warning
        default: .danger
        }
    }

    // MARK: Actions

    private func load() async {
        let dev = model.device
        hasOriginals = dev.hasFirstConnectBackup
        guard dev.settingsSession != nil else { return }
        loading = true
        defer { loading = false }
        if let r = await dev.readDeviceSettings() {
            readout = r
            readFailed = false
            M8Hub.settings(model).lastReadout = r
            if nameDraft.isEmpty { nameDraft = r.deviceName ?? "" }
        } else {
            readFailed = true
        }
    }

    private func write(_ section: ResultSection, _ op: @escaping @MainActor () async throws -> Void,
                       done: @escaping @MainActor () -> String) {
        message = nil
        errorText = nil
        resultSection = section
        Task {
            do {
                try await op()
                message = done()
                await load()
            } catch {
                errorText = m8ErrorText(error)
                await load()
            }
        }
    }

    private func run(_ c: Confirm) async {
        let dev = model.device
        message = nil
        errorText = nil
        resultSection = section(for: c)
        do {
            switch c {
            case .sleep: try await dev.sendPowerCommand(.sleep); message = "Sleep sent."
            case .powerOff: try await dev.sendPowerCommand(.powerOff); message = "Power-off sent."
            case .sweep: try await dev.sendPowerCommand(.batterySweep); message = "Battery sweep sent."
            case .forgetPairings: try await dev.forgetDevicePairings(); message = "Pairings cleared on the device. Forget the Puffco in iOS Bluetooth settings, then claim it again."
            case .restoreOriginals: message = try await dev.restoreOriginalProfiles()
            case .resetTrip: try await dev.resetTripCounter(); message = "Trip counter reset."; await load()
            }
        } catch {
            errorText = m8ErrorText(error)
        }
    }
}
