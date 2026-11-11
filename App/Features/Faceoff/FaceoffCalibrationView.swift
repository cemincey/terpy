import SwiftUI
import TerpyKit

/// Draw-sensor calibration (§7.1 step 4, §7.8.3): rest a few seconds, then three normal pulls
/// with the device idle. No heat is needed or started. Seeds the normalizer's peak history so
/// the first faceoff already reads your pulls at the right scale. Also sets the pull-warn level.
struct FaceoffCalibrationView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var store: FaceoffStore

    var body: some View {
        let p = theme.palette
        let dev = model.device
        TScreen(id: "faceoff.calibration", title: "Calibrate", subtitle: "Tune draw detection to your device", showsNavBar: true) {
            TCard {
                Text("How it works")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Text("1. Keep the device idle and don't draw for 4 seconds.\n2. Take three normal pulls, the way you usually draw. No heat needed; Terpy won't start it.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
            }

            if let cal = store.calibration {
                TCard(sticker: true, stickerShadow: p.accent2) {
                    switch cal.stage {
                    case .rest:
                        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                            Text("Don't draw… \(Int(store.calibrationRestRemaining(at: ctx.date).rounded(.up)))")
                                .font(theme.type.title)
                                .foregroundStyle(p.textPrimary)
                        }
                    case .pulls:
                        Text("Pull \(min(cal.peaks.count + 1, cal.config.pullsNeeded)) of \(cal.config.pullsNeeded)")
                            .font(theme.type.title)
                            .foregroundStyle(p.textPrimary)
                        RipMeter(level: cal.liveLevel, warnAt: 2, label: "Draw")
                        if dev.isDemo {
                            DemoHold(store: store)
                        }
                    case .done:
                        Label("Calibrated", systemImage: "checkmark.seal.fill")
                            .font(theme.type.title)
                            .foregroundStyle(p.success)
                    case .failed:
                        Label("Didn't catch three pulls", systemImage: "exclamationmark.triangle.fill")
                            .font(theme.type.headline)
                            .foregroundStyle(p.warning)
                        Text("Try again with steady pulls of a second or more.")
                            .font(theme.type.callout)
                            .foregroundStyle(p.textSecondary)
                    }
                    if cal.stage == .rest || cal.stage == .pulls {
                        TButton("Cancel", systemImage: "xmark") { store.stopCalibration() }
                    }
                }
            }

            if let r = store.calibrationResult, store.calibration?.stage == .done {
                TCard {
                    Text("Resting level \(String(format: "%.3f", r.baseline)) · span \(String(format: "%.3f", r.span))")
                        .font(theme.type.numeralsSmall)
                        .foregroundStyle(p.textPrimary)
                    Text("Saved. Faceoffs now read your pulls at this scale and keep adapting as you play.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }
            if let e = store.calibrationError {
                Text(e).font(theme.type.callout).foregroundStyle(p.danger)
            }

            if store.calibration == nil || store.calibration?.stage == .done || store.calibration?.stage == .failed {
                TButton(store.prefs.calibratedAt == nil ? "Start calibration" : "Calibrate again",
                        systemImage: "dial.medium.fill", kind: .primary, fullWidth: true) {
                    store.startCalibration()
                }
                .disabled(!dev.isConnected || dev.phase.isRunning)
                .accessibilityIdentifier("faceoff.calibrate")
                if !dev.isConnected {
                    Text("Connect your Proxy (or turn on Demo mode) first.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                } else if dev.phase.isRunning {
                    Text("Wait for the heat cycle to finish.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
            }

            TSectionLabel(text: "Pull-warn level")
            TCard {
                TSegmented([0.85, 0.75, 0.6], selection: Binding(
                    get: { store.prefs.pullWarn }, set: { store.prefs.pullWarn = $0 })) { v in
                    v >= 0.85 ? "Easy" : v >= 0.75 ? "Normal" : "Strict"
                }
                Text("A pull above this level for more than 0.6 s buzzes a warning and costs Faceoff points. Easy fits most people.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
        }
        .onDisappear {
            if let s = store.calibration?.stage, s == .rest || s == .pulls { store.stopCalibration() }
        }
    }
}

private struct DemoHold: View {
    @Environment(\.theme) private var theme
    var store: FaceoffStore

    var body: some View {
        let p = theme.palette
        Text(store.demoHolding ? "Drawing…" : "Hold to draw (Demo)")
            .font(theme.type.label)
            .foregroundStyle(store.demoHolding ? p.onAccent : p.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 56)
            .themedSurface(.control, state: store.demoHolding ? .pressed : .raised, fill: store.demoHolding ? p.accent : nil)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in if !store.demoHolding { store.demoHolding = true } }
                .onEnded { _ in store.demoHolding = false })
            .accessibilityElement()
            .accessibilityLabel("Hold to draw, Demo")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { store.demoHolding.toggle() }
    }
}
