import SwiftUI
import TerpyKit

/// Dab Prep: the quiet state. Slim status, the hero dial, the four slots as chips, the active
/// slot's temperature and time as steppers (R16: changed in place, no review sheet), one
/// full-width action, three look dots and one last-session line.
struct DabPrepView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    /// The slot whose editor is open (any slot, selected or not); nil = closed.
    @State private var editSlot: Int?
    @State private var showTimers = false

    var body: some View {
        let dev = model.device
        let recap = dev.heat.recap
        TScreen(id: "home", mode: .ritual) {
            StatusRail()

            if let recap, !dev.phase.isRunning {
                CycleRecapSlot(live: recap, running: false, useCelsius: model.units == .celsius) {
                    dev.heat.dismissRecap()
                }
                LastSessionLine()
            } else {
                // One tight group so the whole Prep console fits a 6.1-inch screen at default type.
                VStack(alignment: .leading, spacing: Space.m) {
                    heroDial(dev)
                    DabProfileChips(onEdit: { editSlot = $0 })
                    DabDirectControls()
                    DabContextStrip()
                    RampHintLine()
                    primaryActions
                    PrepLookDots()
                    if let due = M8Hub.care(model).dueSummary {
                        DabCareLine(text: due)
                    }
                    if dev.heat.reloadEnabled || dev.heat.multiDab.cycles > 0 {
                        timersRow
                    }
                    LastSessionLine()
                }
            }
        }
        .tSheet(isPresented: Binding(get: { editSlot != nil }, set: { if !$0 { editSlot = nil } }),
                title: "Edit \(dev.profiles.first { $0.id == editSlot }?.name ?? dev.activeProfile.name)", scrolls: true) {
            SlotDirectEditView(slot: editSlot ?? dev.activeProfileID) { editSlot = nil }
        }
        .tSheet(isPresented: $showTimers, title: "Timers & reload", scrolls: true) {
            HeatTimersCard()
        }
    }

    /// R16: 270 pt (was 300) so the chips and steppers fit above Start on a 6.1-inch screen.
    static let dialDiameter: CGFloat = 270

    /// The one hero on the screen: the dial. Long-press still opens the profile editor.
    @ViewBuilder private func heroDial(_ dev: DeviceStore) -> some View {
        let adjust: ((Double) -> Void)? = dev.canEditProfiles ? { dev.setActiveProfileTemp($0) } : nil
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
            diameter: Self.dialDiameter,
            onAdjust: adjust,
            onLongPress: { editSlot = dev.activeProfileID }
        )
        // R15: the session's halo sits behind the dial and answers heat and pulls.
        .background {
            SessionAura(mood: SessionMood.read(phase: model.deviceAvailable ? dev.phase : .idle,
                                               draw: dev.heat.drawLevel,
                                               drawing: dev.heat.isDrawing),
                        draw: dev.heat.drawLevel,
                        diameter: Self.dialDiameter,
                        animated: !model.screenshotMode)
        }
        // N3 Ready moment: the ring blooms once. Ring only (the readout stays clear), no touches.
        .overlay {
            ReadyBloom(moment: model.deviceAvailable ? dev.heat.readyMoment : nil, diameter: Self.dialDiameter,
                       fraction: Self.heatFraction(heaterF: dev.heaterF, targetF: dev.targetF),
                       tint: dev.activeProfile.color)
        }
        .environment(\.theme, theme.cappingDynamicType(at: .xLarge))
        .frame(maxWidth: .infinity)
    }

    /// Same heat fraction TDial draws (room temperature → target), for the bloom's head.
    static func heatFraction(heaterF: Double, targetF: Double) -> Double {
        let ambientF = 72.0
        return Swift.min(Swift.max((heaterF - ambientF) / Swift.max(targetF - ambientF, 1), 0), 1)
    }

    @ViewBuilder private var primaryActions: some View {
        let dev = model.device
        // Action errors show in the shell (above the tab bar) on every tab; they no longer push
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
            // Hold-to-start when idle (interlock reason shown).
            HeatActionArea(startTitle: "Hold to dab")
        }
    }

    /// Timers are a single contextual row, only while one is armed.
    private var timersRow: some View {
        Button { showTimers = true } label: {
            HStack(spacing: Space.s) {
                Image(systemName: "timer")
                    .foregroundStyle(theme.palette.accentText)
                    .accessibilityHidden(true)
                Text("Timers & reload")
                    .font(theme.type.callout.weight(.semibold))
                    .foregroundStyle(theme.palette.textPrimary)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(theme.palette.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(TTapStyle())
        .accessibilityIdentifier("home.timers")
    }
}

/// Three one-tap looks, right where the dab starts. Dots, not chips in a card.
struct PrepLookDots: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let dev = model.device
        let store = dev.lighting
        let looks = Array(LightingLook.builtIns.prefix(3))
        VStack(alignment: .leading, spacing: Space.s) {
            SectionLabel(text: "Look")
            HStack(spacing: Space.xl) {
                ForEach(looks, id: \.id) { look in
                    let selected = store.lookID == look.id
                    Button { store.selectLook(look) } label: {
                        VStack(spacing: Space.xs) {
                            Circle()
                                .fill(look.colors.first?.color ?? p.accent)
                                .frame(width: 30, height: 30)
                                .overlay {
                                    Circle().stroke(selected ? p.accentText : p.stroke, lineWidth: selected ? 2 : 1)
                                }
                                .overlay {
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(theme.type.caption.weight(.bold))
                                            .foregroundStyle(p.textPrimary)
                                    }
                                }
                            Text(look.name)
                                .font(theme.type.caption)
                                .foregroundStyle(selected ? p.accentText : p.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(TTapStyle())
                    .disabled(dev.phase.isRunning || !store.canWrite)
                    .accessibilityLabel("\(look.name) look")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            if !store.canWrite && !model.deviceAvailable {
                Text("Connect your device to change its light.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
        }
    }
}

/// The one line of history Prep keeps: last cycle summary, opening the Stats tab.
struct LastSessionLine: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let last = model.device.sessions.recent.first
        Button { model.selectedTab = .stats } label: {
            HStack(spacing: Space.s) {
                Image(systemName: "chart.bar.xaxis")
                    .foregroundStyle(p.accentText)
                    .accessibilityHidden(true)
                Text(Self.line(last))
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(TTapStyle())
        .accessibilityHint("Opens Stats")
        .accessibilityIdentifier("home.lastSession")
    }

    static func line(_ cycle: RecordedCycle?) -> String {
        guard let cycle else { return "No cycles yet · Stats" }
        var parts = ["Last: \(cycle.drawCount) \(cycle.drawCount == 1 ? "pull" : "pulls")",
                     "\(Int(cycle.durationS.rounded())) s"]
        if let score = cycle.ripScore { parts.append("score \(Int(score.rounded()))") }
        return parts.joined(separator: " · ")
    }
}

/// Contextual Care row: appears only while a cleaning or part check is due.
struct DabCareLine: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        let p = theme.palette
        NavigationLink { CareView() } label: {
            HStack(spacing: Space.s) {
                Image(systemName: "sparkles")
                    .foregroundStyle(p.warning)
                    .accessibilityHidden(true)
                Text("Care · \(text)")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(TTapStyle())
        .accessibilityHint("Opens Care")
        .accessibilityIdentifier("home.care")
    }
}
