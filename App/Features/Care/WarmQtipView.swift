import SwiftUI
import TerpyKit

/// Warm Q-tip assist (§7.10). Terpy never starts heat here: the owner presses the device button or
/// uses the normal interlocked Hold-to-start (`HeatActionArea`, M4) on the lowest-temperature
/// profile. Terpy watches the cycle and prompts the moment to swab. Stop stays one tap away.
struct WarmQtipView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        let care = M8Hub.care(model)
        let dev = model.device
        TScreen(id: "care.qtip", title: "Warm Q-tip", subtitle: phaseText(care.qtipPhase), showsNavBar: true, mode: .laboratory) {
            TCard {
                ForEach(Array(care.qtipCues.enumerated()), id: \.offset) { _, cue in
                    cueView(cue)
                }
                if care.qtipCues.isEmpty {
                    Text("Have a cotton swab ready. Terpy watches your next cycle and tells you when to swab. It never starts heat on its own.")
                        .font(theme.type.callout).foregroundStyle(p.textPrimary)
                        .environment(\.screenMode, .ritual)
                }
            }
            .environment(\.screenMode, care.qtipCues.isEmpty ? .ritual : .laboratory)

            if dev.isConnected {
                TCard {
                    SettingsValueRow("Chamber", M8Format.temp(dev.heaterF, model.units))
                    SettingsValueRow("Active profile", dev.activeProfile.name + " · " + M8Format.temp(Double(dev.activeProfile.tempF), model.units))
                    if let lowest = dev.profiles.min(by: { $0.tempF < $1.tempF }), lowest.id != dev.activeProfileID {
                        SettingsNote("Tip: \(lowest.name) is your lowest profile (\(M8Format.temp(Double(lowest.tempF), model.units))). Select it on Home first.")
                    }
                }
            } else {
                TCard {
                    SettingsNote("Connect your device (or turn on Demo) to use the assist.")
                    TButton("Open Settings to connect", systemImage: "gearshape", fullWidth: true) { model.openSettings() }
                    if !model.demoMode {
                        TButton("Try Demo mode", systemImage: "play.circle", fullWidth: true) { model.setDemoMode(true) }
                    }
                }
            }

            if care.qtipActive {
                HeatActionArea()   // M4's interlocked Hold-to-start / Stop — the owner's own action
                if care.qtipPhase == .swabbing || care.qtipPhase == .waitingToSwab {
                    TButton("Done swabbing", systemImage: "checkmark.circle", kind: .primary, fullWidth: true) { care.qtipSwabDone() }
                }
                TButton("Cancel assist", systemImage: "xmark", fullWidth: true) { care.cancelQtip() }
            } else {
                TButton(care.qtipPhase == .idle ? "Begin" : "Run again", systemImage: "wand.and.sparkles", kind: .primary, fullWidth: true) {
                    care.beginQtip()
                }
                .disabled(!dev.isConnected)
            }
            SettingsNote("Swab timing is Terpy's own estimate, not Puffco's. Follow the cleaning steps in the Proxy manual.")
        }
        .onDisappear { if care.qtipPhase == .waitingForStart { care.cancelQtip() } }
    }

    @ViewBuilder
    private func cueView(_ cue: WarmQtipCue) -> some View {
        let p = theme.palette
        switch cue {
        case .instructions(let lines):
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                    Text("\(i + 1). \(line)").font(theme.type.callout).foregroundStyle(p.textPrimary)
                }
            }
        case .offerStart:
            SettingsNote("Start the cycle yourself: press the device button, or hold Start below.")
        case .offerStop:
            SettingsNote("Stop is below if you need it.")
        case .status(let s):
            Text(s).font(theme.type.headline).foregroundStyle(p.textPrimary)
        case .swabNow(let s):
            Label(s, systemImage: "hand.point.up.left.fill")
                .font(theme.type.headline).foregroundStyle(p.accentText)
        case .haptic:
            EmptyView()
        case .finished(let s):
            Label(s, systemImage: "checkmark.circle.fill")   // icon + text, not color alone
                .font(theme.type.callout).foregroundStyle(p.success)
        case .aborted(let s):
            Label(s, systemImage: "exclamationmark.triangle.fill")
                .font(theme.type.callout).foregroundStyle(p.danger)
        }
    }

    private func phaseText(_ phase: WarmQtipPlanner.Phase) -> String {
        switch phase {
        case .idle: "Ready when you are"
        case .waitingForStart: "Waiting for you to start a cycle"
        case .warming: "Warming"
        case .waitingToSwab, .swabbing: "Swab now"
        case .finished: "Done"
        case .aborted: "Stopped"
        case .cancelled: "Cancelled"
        }
    }
}
