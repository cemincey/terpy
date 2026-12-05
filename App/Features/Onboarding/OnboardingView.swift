import SwiftUI
import TerpyKit
import UIKit

/// Set by the in-app doors into onboarding (Settings → Claim a device / Show onboarding again, the
/// "Connect a Puffco" button) just before they open it, so the flow offers a way back out. A first launch
/// never sets it. Cancelling changes nothing: the owner returns to the app as it was.
@MainActor
enum OnboardingEntry {
    static var fromApp = false

    static func claim(_ model: AppModel) {
        fromApp = true
        model.startClaiming()
    }

    static func restart(_ model: AppModel) {
        fromApp = true
        model.restartOnboarding()
    }
}

/// Onboarding (§7.1), R10: welcome → claim → first dab. Claim combines the Bluetooth explainer
/// (permission prompt), scan, connection, device info and naming. First dab is a local scripted
/// walkthrough; the theme question moved to Home after the first saved cycle (R9).
/// Screenshot mode keeps the sample scan list so shots stay deterministic; the legacy steps
/// (theme, bluetooth, scan, connect) remain for deep links and the harness.
struct OnboardingView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Group {
                switch model.onboardingStep {
                case .welcome: WelcomeStep()
                case .claim: ClaimStep()
                case .firstDab: FirstDabStep()
                case .theme: ThemeStep()
                case .bluetooth: BluetoothStep()
                case .scan: ScanStep()
                case .connect: ConnectStep()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background { ThemedBackdrop(animated: !model.screenshotMode).ignoresSafeArea() }
        .environment(\.screenMode, .ritual)
        .onAppear { model.screenMode = .ritual }
        .onChange(of: theme.surface == .plate, initial: true) { _, plate in
            SoundService.dryMechanical = plate
            MomentFeedback.instrumentFeedback = plate
        }
        .onDisappear { OnboardingEntry.fromApp = false }
    }

    /// Cancel from an in-app door: stop scanning and return to the app unchanged.
    private func cancel() {
        OnboardingEntry.fromApp = false
        model.connections.stopScan()
        model.finishOnboarding(demo: model.onboardingUsesDemo || model.demoMode)
    }

    private var topBar: some View {
        let steps = OnboardingStep.allCases
        let index = steps.firstIndex(of: model.onboardingStep) ?? 0
        return HStack {
            Button {
                // Back from Connect cleans up exactly like "Back to scan": the claim is dropped.
                if model.onboardingStep == .connect { model.device.forgetDevice() }
                // R10: leaving Claim after a claim also drops it, so the next visit scans cleanly.
                if model.onboardingStep == .claim, model.device.link != .none {
                    model.device.forgetDevice()
                    model.connections.startScan()
                }
                withAnimation(theme.spring) { model.onboardingStep = steps[max(index - 1, 0)] }
            } label: {
                Image(systemName: "chevron.left")
                    .font(theme.type.body.weight(.bold))
                    .foregroundStyle(theme.palette.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(TTapStyle())
            .opacity(index == 0 ? 0 : 1)
            .disabled(index == 0)
            .accessibilityLabel("Back")
            Spacer()
            HStack(spacing: Space.xs) {
                ForEach(0..<steps.count, id: \.self) { i in
                    theme.featureCapsule
                        .fill(i == index ? theme.palette.accentText : theme.palette.track)
                        .frame(width: i == index ? 22 : 8, height: 8)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(index + 1) of \(steps.count)")
            Spacer()
            if OnboardingEntry.fromApp {
                Button("Cancel") { cancel() }
                    .font(theme.type.callout.weight(.semibold))
                    .foregroundStyle(theme.palette.accentText)
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(TTapStyle())
                    .accessibilityHint("Leaves onboarding and goes back to the app. Nothing changes.")
                    .accessibilityIdentifier("onboarding.cancel")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal, Space.m)
    }
}

/// Shared layout for an onboarding step: content on top, actions pinned at the bottom.
private struct StepLayout<Content: View, Actions: View>: View {
    @Environment(\.theme) private var theme
    var id: String
    @ViewBuilder var content: () -> Content
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l, content: content)
                    .padding(.horizontal, theme.space.margin)
                    .padding(.top, Space.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: Space.m, content: actions)
                .padding(.horizontal, theme.space.margin)
                .padding(.top, Space.m)
                .padding(.bottom, Space.m)
        }
        .accessibilityIdentifier("screen.\(id)")
    }
}

private struct WelcomeStep: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        StepLayout(id: "welcome") {
            Spacer(minLength: 40)
            Group {
                if theme.plate != nil { AlchemyArtView() } else { TerpyMark(size: 132) }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.xl)
            TScreenHeader(title: "Terpy", subtitle: theme.plate != nil ? "Prima materia. Begin the Work." : nil)
            Text("Full, local control of your own Puffco. No account, no cloud, no feed.")
                .font(theme.type.title)
                .foregroundStyle(p.textPrimary)
            VStack(alignment: .leading, spacing: Space.m) {
                bullet("flame.fill", "Heat, presets and live temperature")
                bullet("lightbulb.max.fill", "Lighting for every heat phase")
                bullet("trophy.fill", "1v1 technique faceoffs against local bots")
            }
            .padding(.top, Space.xs)
        } actions: {
            TButton("Get started", kind: .primary, fullWidth: true) {
                withAnimation(theme.spring) { model.onboardingStep = .claim }
            }
            .accessibilityIdentifier("onboarding.start")
            TButton("Try Demo mode", systemImage: "play.circle", fullWidth: true) {
                model.useDemoForOnboarding()
            }
        }
    }

    private func bullet(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol)
                .font(theme.type.body.weight(theme.symbolWeight))
                .foregroundStyle(theme.palette.accentText)
                .frame(width: 28)
            Text(text)
                .font(theme.type.body)
                .foregroundStyle(theme.palette.textPrimary)
        }
    }
}

/// Procedural app mark (no stock art): a ring that fills with the heat gradient.
struct TerpyMark: View {
    @Environment(\.theme) private var theme
    var size: CGFloat

    var body: some View {
        let p = theme.palette
        Group {
            if theme.plate != nil {
                AlchemyArtView(.sigil)
            } else {
                legacyMark(p)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func legacyMark(_ p: ThemePalette) -> some View {
        ZStack {
            Circle()
                .fill(p.surface)
                .themedSurface(.circle)
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(theme.heatShapeStyle(startDegrees: 0, endDegrees: 360),
                        style: StrokeStyle(lineWidth: size * 0.11, lineCap: .round))
                .rotationEffect(.degrees(126))
                .padding(size * 0.16)
            Image(systemName: "drop.fill")
                .font(.system(size: size * 0.26, weight: .semibold))
                .foregroundStyle(p.accentText)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - R10: claim in one screen, then a scripted first dab

/// Bluetooth explainer, permission, scan and connect in one place. The only screen that claims a
/// device, so it keeps the permission explanation next to the prompt. Nothing here starts heat.
@MainActor
private struct ClaimStep: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    private var bt: ConnectionManager { model.connections }
    private var dev: DeviceStore { model.device }

    /// A claim is in progress or done: show the connection card even while the link is still
    /// connecting (its `detail` is nil then), never the scan list again.
    private var hasClaimedDevice: Bool {
        if case .device = dev.source { return true }
        return false
    }

    var body: some View {
        let p = theme.palette
        let claimed = hasClaimedDevice || dev.link.isConnected || dev.link.detail != nil
        StepLayout(id: "claim") {
            TScreenHeader(title: claimed ? (dev.link.isConnected ? "Connected" : "Connecting") : "Your Puffco, claimed by you",
                          subtitle: claimed ? "Only Terpy uses this name; nothing is written to the device."
                                            : "Terpy only ever connects to the device you claim.")
            if claimed {
                connectionCard
                if dev.link.isConnected {
                    nameField
                    if let info = dev.info {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            fact("Model", dev.model)
                            fact("Firmware", info.firmware?.display ?? "unknown")
                            if let c = info.chamber { fact("Chamber", c.label) }
                        }
                        .padding(.top, Space.xs)
                    }
                    if let note = dev.backupNote {
                        Label(note, systemImage: "externaldrive.fill")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                }
            } else {
                TCard {
                    Label("Terpy uses Bluetooth only to talk to the Puffco you claim.", systemImage: "dot.radiowaves.left.and.right")
                    Label("Everything stays on this phone.", systemImage: "lock.fill")
                    Label("Heat never starts without your tap.", systemImage: "hand.tap.fill")
                }
                .font(theme.type.callout)
                .foregroundStyle(p.textPrimary)

                scanSection
            }
        } actions: {
            if dev.link.isConnected {
                TButton("Continue", systemImage: "checkmark", kind: .primary, fullWidth: true) {
                    nameFocused = false
                    dev.rename(name)
                    model.continueAfterClaim()
                }
                .accessibilityIdentifier("onboarding.claimContinue")
            } else if dev.link.detail != nil {
                TButton("Retry", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
                TButton("Scan again", fullWidth: true) {
                    dev.forgetDevice()
                    bt.startScan()
                }
            } else if !hasClaimedDevice, !model.screenshotMode {
                TButton("Scan for my Puffco", systemImage: "dot.radiowaves.left.and.right", kind: .primary, fullWidth: true) {
                    bt.startScan()
                }
                .accessibilityIdentifier("onboarding.claimScan")
            }
            TButton("Use Demo mode instead", systemImage: "play.circle", fullWidth: true) {
                bt.stopScan()
                model.useDemoForOnboarding()
            }
            .accessibilityIdentifier("onboarding.claimDemo")
        }
        .onAppear {
            if !model.screenshotMode, !hasClaimedDevice, dev.link.detail == nil { bt.startScan() }
            if dev.link.isConnected, name.isEmpty { name = dev.deviceName }
        }
        .onDisappear { bt.stopScan() }
        .onChange(of: dev.link.isConnected) { _, connected in
            if connected, name.isEmpty { name = dev.deviceName }
        }
    }

    private var scanSection: some View {
        let p = theme.palette
        return VStack(alignment: .leading, spacing: Space.m) {
            if let problem = bt.bluetooth.problem, !model.screenshotMode {
                TCard {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textPrimary)
                    AdaptiveRow(spacing: Space.s) {
                        TButton("Try again", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { bt.startScan() }
                        TButton("Open Settings", systemImage: "gearshape", fullWidth: true) { openSystemSettings() }
                    }
                }
            } else if bt.discovered.isEmpty {
                HStack(spacing: Space.m) {
                    if model.screenshotMode {
                        Image(systemName: "flame.circle.fill").foregroundStyle(p.accentText)
                    } else {
                        TLoader(tinted: true)
                    }
                    Text("Scanning for Puffco devices… Wake yours with a button press.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                }
            }
            if model.screenshotMode {
                foundRow(name: "Proxy", model: "Puffco Proxy", rssi: -48, untested: false) {}
                foundRow(name: "Peak Pro", model: "Puffco Peak Pro", rssi: -71, untested: true) {}
            } else {
                ForEach(bt.discovered) { found in
                    foundRow(name: found.name, model: found.model, rssi: found.rssi, untested: !found.tested) {
                        model.claimAndConnect(found)
                    }
                    .accessibilityHint("Claims this device and connects to it.")
                }
                if bt.discovered.isEmpty && bt.bluetooth.isReady {
                    Text("Nothing yet. Keep the device close and awake; Terpy keeps looking.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }
        }
    }

    private var connectionCard: some View {
        let p = theme.palette
        return TCard {
            HStack(spacing: Space.m) {
                if dev.link.isConnected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(p.accentText)
                } else if dev.link.detail == nil {
                    TLoader(tinted: true)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(p.danger)
                }
                Text(dev.link.label)
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
            }
            if let detail = dev.link.detail {
                Text(detail)
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
            }
        }
    }

    private var nameField: some View {
        TextField("Device name", text: $name)
            .font(theme.type.body)
            .foregroundStyle(theme.palette.textPrimary)
            .textInputAutocapitalization(.words)
            .submitLabel(.done)
            .focused($nameFocused)
            .onSubmit { nameFocused = false }
            .padding(.horizontal, Space.l)
            .frame(minHeight: 52)
            .themedSurface(.control)
            .accessibilityLabel("Device name")
    }

    private func foundRow(name: String, model: String, rssi: Int, untested: Bool,
                         action: @escaping () -> Void) -> some View {
        let p = theme.palette
        return Button(action: action) {
            HStack(spacing: Space.m) {
                Image(systemName: "flame.circle.fill")
                    .font(.system(size: 30, weight: theme.symbolWeight))
                    .foregroundStyle(p.accentText)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(name)
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                    Text(model)
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                    if untested {
                        TBadge("Untested on hardware", systemImage: "exclamationmark.triangle.fill", tone: .warning)
                    }
                }
                Spacer()
                SignalBars(rssi: rssi)
            }
            .padding(Space.l)
            .themedSurface(.card, stickerShadow: p.accent2)
        }
        .buttonStyle(TTapStyle())
        .accessibilityElement(children: .combine)
    }

    private func fact(_ k: String, _ v: String) -> some View {
        AdaptiveRow {
            Text(k).font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
            Spacer()
            Text(v).font(theme.type.caption.weight(.semibold)).foregroundStyle(theme.palette.textPrimary)
        }
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// The R10 first run: a 15-second, fully local walkthrough of hold → Ready → draw → recap. It never
/// touches DeviceStore, never writes a heat request and uses no BLE. Finishing it only sets the
/// device source the owner chose on the previous screen.
@MainActor
private struct FirstDabStep: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    private enum Beat { case hold, preheat, ready, draw, recap }
    @State private var beat: Beat = .hold
    @State private var tempF = 72.0
    @State private var ring = 0.0
    @State private var meter = 0.0
    @State private var puffs = 0
    @State private var runID = 0

    var body: some View {
        let p = theme.palette
        StepLayout(id: "firstDab") {
            TScreenHeader(title: "Your first dab",
                          subtitle: "A short demo. Nothing is heated and no device is touched.")
            demoDial
            VStack(alignment: .leading, spacing: Space.s) {
                Text(title).font(theme.type.title).foregroundStyle(p.textPrimary)
                Text(copy).font(theme.type.body).foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if beat == .recap {
                TCard(role: .hero) {
                    Text("Cycle saved").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Text("42 s · \(tempText) · steady draw").font(theme.type.callout).foregroundStyle(p.textSecondary)
                    Text("Every cycle ends with this recap, right under Stop.")
                        .font(theme.type.caption).foregroundStyle(p.textSecondary)
                }
            } else {
                TMeter(fraction: meter, height: 10, fill: p.accentText)
                    .accessibilityHidden(true)
                Text("No heat is used here. On your device the same steps take about a minute.")
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
            }
        } actions: {
            TButton(beat == .recap ? "Start my first dab" : "Skip to my first dab",
                    systemImage: "flame.fill", kind: .primary, fullWidth: true) {
                model.finishFirstDab()
            }
            .accessibilityIdentifier("onboarding.firstDab")
            if beat == .recap {
                TButton("Replay the demo", systemImage: "arrow.counterclockwise", fullWidth: true) {
                    runID += 1
                }
            }
        }
        .task(id: runID) {
            if model.screenshotMode { beat = .hold; return }
            await run()
        }
    }

    private var demoDial: some View {
        let p = theme.palette
        return ZStack {
            Circle().stroke(p.track, lineWidth: 16)
            Circle()
                .trim(from: 0, to: max(0.001, min(ring, 1)))
                .stroke(theme.heatShapeStyle(startDegrees: 0, endDegrees: 360),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: Space.xs) {
                Text(tempText).font(theme.type.numerals).foregroundStyle(p.textPrimary)
                Text(beatLabel).font(theme.type.caption.weight(.semibold)).foregroundStyle(p.textSecondary)
                if beat == .draw {
                    Text("\(puffs) \(puffs == 1 ? "pull" : "pulls")")
                        .font(theme.type.caption).foregroundStyle(p.accentText)
                }
            }
        }
        .frame(width: 220, height: 220)
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.s)
        .accessibilityHidden(true)
    }

    private var tempText: String {
        model.units == .celsius ? "\(Int(((tempF - 32) * 5 / 9).rounded()))°C" : "\(Int(tempF.rounded()))°F"
    }

    private var beatLabel: String {
        switch beat {
        case .hold: "Hold"
        case .preheat: "Preheating"
        case .ready: "Ready"
        case .draw: "Drawing"
        case .recap: "Cooling"
        }
    }

    private var title: String {
        switch beat {
        case .hold: "Press and hold"
        case .preheat: "Terpy heats to your preset"
        case .ready: "Ready"
        case .draw: "Take your draw"
        case .recap: "That is one cycle"
        }
    }

    private var copy: String {
        switch beat {
        case .hold: "A quick tap does nothing. Hold the button until the ring fills, and the device starts."
        case .preheat: "The dial fills as the chamber climbs. You can see the same graph on Dab while it runs."
        case .ready: "The ring blooms once. Draw when you are ready — the cycle timer is already running."
        case .draw: "Pull steadily. The meter on Dab follows your draw and counts each pull."
        case .recap: "Stop whenever you like; Stop stays one tap away. The recap shows the cycle, and the theme invitation waits until you have really dabbed once."
        }
    }

    private func run() async {
        beat = .hold
        tempF = 72
        ring = 0
        meter = 0
        puffs = 0
        let began = Date()
        while !Task.isCancelled {
            let t = Date().timeIntervalSince(began)
            if t < 1.2 {
                beat = .hold
                meter = min(t / 1.2, 1)
                ring = 0
                tempF = 72
            } else if t < 3.8 {
                beat = .preheat
                let f = min(max((t - 1.2) / 2.6, 0), 1)
                ring = f
                meter = 0
                tempF = 72 + (512 - 72) * f
            } else if t < 4.7 {
                beat = .ready
                ring = 1
                meter = 0
                tempF = 512
            } else if t < 6.8 {
                beat = .draw
                let f = min(max((t - 4.7) / 2.1, 0), 1)
                ring = 1
                meter = f < 0.15 ? f / 0.15 : (f > 0.85 ? (1 - f) / 0.15 : 1)
                tempF = 512 - 8 * f
                if f > 0.5 { puffs = 1 }
                if f > 0.8 { puffs = 2 }
            } else {
                beat = .recap
                ring = 0
                meter = 0
                tempF = 498
                return
            }
            do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
        }
    }
}

private struct ThemeStep: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        StepLayout(id: "themes") {
            TScreenHeader(title: "Pick a look", subtitle: "You can change it any time in Settings.")
            ThemePickerGrid(selection: model.themeID) { model.setTheme($0) }
        } actions: {
            TButton("Continue", kind: .primary, fullWidth: true) {
                withAnimation(theme.spring) { model.onboardingStep = .bluetooth }
            }
            .accessibilityIdentifier("onboarding.themeContinue")
        }
    }
}

// The theme tiles (ThemePickerGrid / ThemePreviewTile) live in App/Components/ThemePicker.swift,
// shared with Settings → Theme.

private struct BluetoothStep: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        StepLayout(id: "bluetooth") {
            Spacer(minLength: 40)
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 64, weight: theme.symbolWeight))
                .foregroundStyle(p.accentText)
                .frame(width: 132, height: 132)
                .themedSurface(.circle)
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.l)
                .accessibilityHidden(true)
            TScreenHeader(title: "Bluetooth", subtitle: nil)
            Text("Terpy uses Bluetooth only to talk to the Puffco you claim; nothing else nearby can be controlled.")
                .font(theme.type.title)
                .foregroundStyle(p.textPrimary)
            TCard {
                Label("Everything stays on this phone.", systemImage: "lock.fill")
                Label("Heat never starts without your tap.", systemImage: "hand.tap.fill")
            }
            .font(theme.type.callout)
            .foregroundStyle(p.textPrimary)
        } actions: {
            TButton("Continue", kind: .primary, fullWidth: true) {
                // Creating the Bluetooth manager shows iOS's permission prompt (once).
                if !model.screenshotMode { model.connections.activate() }
                withAnimation(theme.spring) { model.onboardingStep = .scan }
            }
            TButton("Not now, use Demo mode", fullWidth: true) {
                model.useDemoForOnboarding()
            }
        }
    }
}

private struct ScanStep: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    struct Sample: Identifiable {
        var id: String { name }
        var name: String
        var model: String
        var rssi: Int
        var untested: Bool
    }

    /// Screenshot mode only (no Bluetooth in the simulator).
    static let samples = [
        Sample(name: "Proxy", model: "Puffco Proxy", rssi: -48, untested: false),
        Sample(name: "Peak Pro", model: "Puffco Peak Pro", rssi: -71, untested: true),
    ]

    var body: some View {
        let p = theme.palette
        let bt = model.connections
        StepLayout(id: "scan") {
            TScreenHeader(title: "Nearby devices", subtitle: "Tap your Puffco to claim it. Terpy only ever connects to the device you claim.")
            if let problem = bt.bluetooth.problem, !model.screenshotMode {
                TCard {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textPrimary)
                    AdaptiveRow(spacing: Space.s) {
                        TButton("Try again", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) {
                            model.connections.activate()
                            model.connections.startScan()
                        }
                        .accessibilityIdentifier("onboarding.scanRetry")
                        TButton("Open Settings", systemImage: "gearshape", fullWidth: true) { openSystemSettings() }
                            .accessibilityHint("Opens iOS Settings for Terpy, where Bluetooth can be allowed.")
                    }
                }
            } else {
                HStack(spacing: Space.m) {
                    TLoader(tinted: true)
                    Text("Scanning for Puffco devices… Wake yours with a button press.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                }
            }
            if model.screenshotMode {
                ForEach(Self.samples) { sample in
                    row(name: sample.name, model: sample.model, rssi: sample.rssi, untested: sample.untested) {
                        model.finishOnboarding(demo: true)
                    }
                }
            } else {
                ForEach(bt.discovered) { found in
                    row(name: found.name, model: found.model, rssi: found.rssi, untested: !found.tested) {
                        model.claimAndConnect(found)
                    }
                    .accessibilityHint("Claims this device and connects to it.")
                }
                if bt.discovered.isEmpty && bt.bluetooth.isReady {
                    Text("Nothing yet. Keep the device close and awake; Terpy keeps looking.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }
        } actions: {
            TButton("Use Demo mode instead", systemImage: "play.circle", fullWidth: true) {
                model.connections.stopScan()
                model.useDemoForOnboarding()
            }
            .accessibilityIdentifier("onboarding.demo")
        }
        .onAppear { if !model.screenshotMode { model.connections.startScan() } }
        .onDisappear { model.connections.stopScan() }
    }

    private func row(name: String, model: String, rssi: Int, untested: Bool, action: @escaping () -> Void) -> some View {
        let p = theme.palette
        return Button(action: action) {
            HStack(spacing: Space.m) {
                Image(systemName: "flame.circle.fill")
                    .font(.system(size: 30, weight: theme.symbolWeight))
                    .foregroundStyle(p.accentText)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(name)
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                    Text(model)
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                    if untested {
                        TBadge("Untested on hardware", systemImage: "exclamationmark.triangle.fill", tone: .warning)
                    }
                }
                Spacer()
                SignalBars(rssi: rssi)
            }
            .padding(Space.l)
            .themedSurface(.card, stickerShadow: p.accent2)
        }
        .buttonStyle(TTapStyle())
        .accessibilityElement(children: .combine)
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}

/// Connect + unlock → device info → name it. The first-connect backup runs before this screen
/// says "Connected" (DeviceStore), and Terpy writes nothing to the device here.
private struct ConnectStep: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var showCalibration = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        let p = theme.palette
        let dev = model.device
        StepLayout(id: "connect") {
            TScreenHeader(title: dev.link.isConnected ? "Name your device" : "Connecting",
                          subtitle: dev.link.isConnected ? "Only Terpy uses this name; nothing is written to the device." : nil)
            TCard {
                HStack(spacing: Space.m) {
                    if dev.link.isConnected {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(p.accentText)
                    } else if dev.link.detail == nil {
                        TLoader(tinted: true)
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(p.danger)
                    }
                    Text(dev.link.label)
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                }
                if let detail = dev.link.detail {
                    Text(detail)
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                }
                if let info = dev.info {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        fact("Model", dev.model)
                        fact("Firmware", info.firmware?.display ?? "unknown")
                        if let c = info.chamber { fact("Chamber", c.label) }
                    }
                    .padding(.top, Space.xs)
                }
                if let note = dev.backupNote {
                    Label(note, systemImage: "externaldrive.fill")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }
            if dev.link.isConnected {
                TextField("Device name", text: $name)
                    .font(theme.type.body)
                    .foregroundStyle(p.textPrimary)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .focused($nameFocused)
                    .onSubmit { nameFocused = false }
                    .padding(.horizontal, Space.l)
                    .frame(minHeight: 52)
                    .themedSurface(.control)
                    .accessibilityLabel("Device name")
                // §7.1 step 4 (optional): calibrate the draw sensor for Faceoffs. No heat is used.
                TButton("Calibrate draw sensor (optional)", systemImage: "waveform.path.ecg", fullWidth: true) {
                    showCalibration = true
                }
                .accessibilityHint("Opens the Faceoff calibration. Takes about 30 seconds; no heat is used.")
                .accessibilityIdentifier("onboarding.calibrate")
            }
        } actions: {
            if dev.link.isConnected {
                TButton("Finish", systemImage: "checkmark", kind: .primary, fullWidth: true) {
                    nameFocused = false
                    dev.rename(name)
                    model.continueAfterClaim()
                }
            } else if dev.link.detail != nil {
                TButton("Retry", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
                TButton("Back to scan", fullWidth: true) {
                    dev.forgetDevice()
                    withAnimation(theme.spring) { model.onboardingStep = .scan }
                }
            }
            TButton("Use Demo mode instead", fullWidth: true) {
                dev.forgetDevice()
                model.useDemoForOnboarding()
            }
        }
        .onChange(of: dev.link.isConnected) { _, connected in
            if connected, name.isEmpty { name = dev.deviceName }
        }
        .onAppear { if dev.link.isConnected, name.isEmpty { name = dev.deviceName } }
        .sheet(isPresented: $showCalibration) {
            NavigationStack {
                FaceoffCalibrationView(store: FaceoffHub.store(for: model))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showCalibration = false }
                        }
                    }
            }
        }
    }

    private func fact(_ k: String, _ v: String) -> some View {
        AdaptiveRow {
            Text(k).font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
            Spacer()
            Text(v).font(theme.type.caption.weight(.semibold)).foregroundStyle(theme.palette.textPrimary)
        }
    }
}

/// Signal strength as bars + dBm text (never bars alone).
struct SignalBars: View {
    @Environment(\.theme) private var theme
    var rssi: Int

    var body: some View {
        let bars = rssi > -55 ? 4 : (rssi > -65 ? 3 : (rssi > -75 ? 2 : 1))
        VStack(alignment: .trailing, spacing: Space.xs) {
            HStack(alignment: .bottom, spacing: Space.xs) {
                ForEach(0..<4, id: \.self) { i in
                    RoundedRectangle(cornerRadius: theme.featureRadius(1.5))
                        .fill(i < bars ? theme.palette.textPrimary : theme.palette.track)
                        .frame(width: 5, height: CGFloat(6 + i * 4))
                }
            }
            Text("\(rssi) dBm")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Signal \(bars) of 4, \(rssi) dBm")
    }
}
