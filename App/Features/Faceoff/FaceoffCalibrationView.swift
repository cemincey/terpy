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
        TScreen(id: "faceoff.calibration", title: "Calibrate", subtitle: "Tune draw detection to your device", showsNavBar: true, mode: .laboratory) {
            TCard {
                Text("How it works")
                    .font(theme.type.headline)
                    .foregroundStyle(p.textPrimary)
                Text("1. Keep the device idle and don't draw for 4 seconds.\n2. Take three normal pulls, the way you usually draw. No heat needed; Terpy won't start it.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textPrimary)
            }

            if let cal = store.calibration, cal.stage == .rest || cal.stage == .pulls {
                TCard(sticker: true, stickerShadow: p.accent2) {
                    stepRow(1, "Rest", done: cal.stage != .rest, current: cal.stage == .rest)
                    stepRow(2, "Three normal pulls (\(cal.peaks.count)/\(cal.config.pullsNeeded))",
                            done: false, current: cal.stage == .pulls)
                    TProgress(fraction: cal.progress)
                        .accessibilityLabel("Calibration progress")
                        .accessibilityValue("\(Int((cal.progress * 100).rounded())) percent")
                    if cal.stage == .rest {
                        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                            Text("Don't draw… \(Int(store.calibrationRestRemaining(at: ctx.date).rounded(.up))) s")
                                .font(theme.type.title)
                                .foregroundStyle(p.textPrimary)
                        }
                    } else {
                        Text(cal.isPulling ? "Pulling…" : "Pull \(min(cal.peaks.count + 1, cal.config.pullsNeeded)) of \(cal.config.pullsNeeded)")
                            .font(theme.type.title)
                            .foregroundStyle(p.textPrimary)
                        RipMeter(level: cal.liveLevel, warnAt: 2, label: "Draw")
                        Text("Pull for a second or more, then let go fully so the meter drops back.")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                        if dev.isDemo {
                            DemoHold(store: store)
                            TButton(store.demoAutoPulling ? "Pulling for you…" : "Do the pulls for me (Demo)",
                                    systemImage: "wand.and.stars", fullWidth: true) { store.demoAutoPull() }
                                .disabled(store.demoAutoPulling)
                                .accessibilityIdentifier("faceoff.calibrate.autoPull")
                        }
                    }
                    TButton("Cancel", systemImage: "xmark") { store.stopCalibration() }
                }
            }

            if let r = store.calibrationResult, store.calibration?.stage == .done {
                TCard(sticker: true, stickerShadow: p.accent2) {
                    Label("Calibrated", systemImage: "checkmark.seal.fill")
                        .font(theme.type.title)
                        .foregroundStyle(p.success)
                    HStack(alignment: .top, spacing: 0) {
                        resultStat(String(format: "%.3f", r.baseline), "Resting level")
                        resultStat(String(format: "%.3f", r.span), "Span")
                        resultStat("\(r.peaks.count)", "Pulls")
                    }
                    Text("Saved. Faceoffs now read your pulls at this scale and keep adapting as you play.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
                .accessibilityIdentifier("faceoff.calibrate.result")
            }
            if let cal = store.calibration, cal.stage == .failed {
                TCard {
                    Label("Calibration didn't finish", systemImage: "exclamationmark.triangle.fill")
                        .font(theme.type.headline)
                        .foregroundStyle(p.warning)
                    Text((cal.failure ?? .timedOut).message + " Caught \(cal.peaks.count) of \(cal.config.pullsNeeded).")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let e = store.calibrationError {
                Label(e, systemImage: "exclamationmark.triangle.fill").font(theme.type.callout).foregroundStyle(p.danger)
            }

            if store.calibration == nil || store.calibration?.stage == .done || store.calibration?.stage == .failed {
                let retry = store.calibration?.stage == .failed || store.calibrationError != nil
                TButton(retry ? "Try again" : (store.prefs.calibratedAt == nil ? "Start calibration" : "Calibrate again"),
                        systemImage: retry ? "arrow.clockwise" : "dial.medium.fill", kind: .primary, fullWidth: true) {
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

    private func stepRow(_ n: Int, _ text: String, done: Bool, current: Bool) -> some View {
        let p = theme.palette
        let symbol = done ? "checkmark.circle.fill" : (current ? "\(n).circle.fill" : "\(n).circle")
        let tint = done ? p.success : (current ? p.accentText : p.textSecondary)
        return Label {
            Text(text)
                .font(current ? theme.type.callout.weight(.semibold) : theme.type.callout)
                .foregroundStyle(current || done ? p.textPrimary : p.textSecondary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "done" : (current ? "now" : "next"))
    }

    private func resultStat(_ value: String, _ label: String) -> some View {
        VStack(spacing: Space.xs) {
            Text(value)
                .font(theme.type.numeralsSmall)
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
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
            // onPressingChanged always reports the release, including when the surrounding
            // ScrollView takes the touch over. The old DragGesture lost its onEnded then, leaving
            // the demo "pull" held forever, so no pull ever ended.
            .onLongPressGesture(minimumDuration: 60, maximumDistance: 40, perform: {},
                                onPressingChanged: { store.demoHolding = $0 })
            .accessibilityElement()
            .accessibilityLabel("Hold to draw, Demo")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { store.demoHolding.toggle() }
    }
}
