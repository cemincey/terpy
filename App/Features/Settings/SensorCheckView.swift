import SwiftUI
import TerpyKit

/// Settings → Advanced → Diagnostics → Sensor check (N1 §2.1). Live raw bytes of the draw sensor
/// `/p/app/led/dif` (hex), the decoded value, the detected format, this screen's normalizer
/// (baseline / span / level), updates per second, and a clear "no reading" state with the last
/// error. Optional: a WATCH on the same path, to see whether the device pushes values that direct
/// reads don't return (candidate B). Take a screenshot during a pull and send it with the export.
struct SensorCheckView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var snap: DeviceStore.SensorSnapshot?
    @State private var normalizer = DrawNormalizer(config: .live)
    @State private var level = 0.0
    @State private var span = 0.0
    @State private var readsPerSecond = 0.0
    @State private var watchesPerSecond = 0.0
    @State private var lastCounts: (reads: Int, watches: Int, at: Date)?
    @State private var lastNormalizedAt: Double?
    @State private var watchOn = false
    @State private var watchError: String?

    var body: some View {
        let p = theme.palette
        TScreen(id: "sensorCheck", title: "Sensor check", subtitle: "Draw sensor, live", showsNavBar: true, mode: .laboratory) {
            TCard {
                Text("Take a few pulls while this screen is open. If the number below never moves, take a screenshot and send it with the diagnostics export.")
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            TSectionLabel(text: "Direct reads (what the meters use)")
            TCard {
                if let snap {
                    if let r = snap.reading, r.value != nil, r.error == nil {
                        row("Raw (hex)", r.raw.map(Hex.string) ?? "—")
                        row("Decoded", r.value.map { String(format: "%.4f", $0) } ?? "—")
                        row("Format", formatLabel(snap.format ?? r.format))
                        row("Age", age(r.at))
                    } else {
                        noReading(snap)
                    }
                    row("Reads", "\(snap.readCount) ok · \(snap.readFailures) failed")
                    row("Updates / s", String(format: "%.1f", readsPerSecond))
                } else {
                    Label("Not connected. Connect your Proxy (or turn on Demo mode) to see the sensor.",
                          systemImage: "antenna.radiowaves.left.and.right.slash")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                    if !model.demoMode {
                        TButton("Reconnect", systemImage: "arrow.clockwise", fullWidth: true) { model.device.retry() }
                    }
                }
            }

            TSectionLabel(text: "Heat meter (what Dab shows)")
            TCard {
                if let snap {
                    row("Detector", snap.mode == .direct01 ? "Proxy 0-1 (direct)" : "Adaptive")
                    if snap.mode == .direct01 {
                        row("React to inhale", snap.alpha.map { $0 > 0 ? "on" : "off" } ?? "unknown")
                        if snap.paused {
                            TNote("React to inhale is off, so the reading is frozen. Turn it on in Studio \u{2192} Light \u{2192} Motion.",
                                  tone: .info)
                        }
                    }
                    row("Level", "\(Int((snap.meterLevel * 100).rounded())) %")
                    row("Hit", snap.drawing ? String(format: "%.1f s", snap.meterSeconds) : "\u{2014}")
                    row("Last hit", snap.lastPullS > 0 ? String(format: "%.2f s", snap.lastPullS) : "\u{2014}")
                    row("Puffs", "\(snap.puffs)")
                    if snap.discardedPulls > 0 {
                        row("Discarded", "\(snap.discardedPulls) (sensor stayed pinned)")
                    }
                } else {
                    Text("Connect a device to see which detector the meter is using.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                }
            }

            TSectionLabel(text: "Cycle capture (last \(DrawSignalMonitor.capacity) reads)")
            TCard {
                if let snap, snap.cycleSamples > 0 {
                    row("Samples", "\(snap.cycleSamples)")
                    if let r = snap.cycleRange {
                        row("Min / max", String(format: "%.4f / %.4f", r.min, r.max))
                    }
                    row("Signal", snap.mode == .direct01 ? "direct 0-1" : (snap.cycleFlat ? "flat: not responding" : "moves"))
                    Text(snap.cycleCSV)
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .lineLimit(6)
                        .textSelection(.enabled)
                } else {
                    Text("Starts when a cycle starts. Raw samples appear here so a missed pull can be checked afterwards.")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            TSectionLabel(text: "Normalizer (this screen)")
            TCard {
                row("Baseline", normalizer.baseline.map { String(format: "%.4f", $0) } ?? "—")
                row("Span", String(format: "%.4f", span))
                row("Level", "\(Int((level * 100).rounded())) %")
                RipMeter(level: level, warnAt: 2, label: "Level")
            }

            TSectionLabel(text: "Watch (pushed by the device)")
            TCard {
                TToggle("Watch led/dif while this screen is open",
                        isOn: Binding(get: { watchOn }, set: { on in Task { await setWatch(on) } }),
                        accessibilityID: "sensor.watch")
                if let watchError {
                    TNote(watchError, tone: .error)
                }
                if watchOn {
                    if let bytes = snap?.watchBytes {
                        row("Raw (hex)", Hex.string(bytes))
                        let d = model.device.decodeDrawPreview(bytes, known: snap?.format)
                        row("Decoded", d.map { String(format: "%.4f", $0.value) } ?? "can't decode \(bytes.count) byte(s)")
                        row("Pushes", "\(snap?.watchCount ?? 0) · \(String(format: "%.1f", watchesPerSecond))/s")
                    } else {
                        Text("No pushes yet.").font(theme.type.caption).foregroundStyle(p.textSecondary)
                    }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        .onDisappear {
            if watchOn { Task { _ = await model.device.setDrawWatch(false) } }
        }
    }

    // MARK: Pieces

    private func row(_ label: String, _ value: String) -> some View {
        SettingsValueRow(label, value, monospaced: true)
    }

    @ViewBuilder private func noReading(_ snap: DeviceStore.SensorSnapshot) -> some View {
        Label("No draw reading", systemImage: "sensor.fill")
            .font(theme.type.headline)
            .foregroundStyle(theme.palette.warning)
        if let r = snap.reading {
            row("Raw (hex)", r.raw.map { $0.isEmpty ? "(empty)" : Hex.string($0) } ?? "—")
            row("Last error", r.error ?? "—")
            row("Age", age(r.at))
        } else {
            Text("The sensor hasn't been read yet on this connection.")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
        }
    }

    private func formatLabel(_ f: NumberFormat?) -> String {
        switch f {
        case .f32?: "float32"
        case .i32Scaled?: "int32 ÷ 4096"
        case nil: "not detected yet"
        }
    }

    private func age(_ at: Double) -> String {
        guard let now = model.device.sessionNow else { return "—" }
        return String(format: "%.1f s ago", max(0, now - at))
    }

    // MARK: Updates

    private func refresh() async {
        let s = await model.device.sensorSnapshot()
        snap = s
        guard let s else { return }
        let now = Date()
        if let last = lastCounts {
            let dt = now.timeIntervalSince(last.at)
            if dt >= 1 {
                readsPerSecond = Double(s.readCount - last.reads) / dt
                watchesPerSecond = Double(s.watchCount - last.watches) / dt
                lastCounts = (s.readCount, s.watchCount, now)
            }
        } else {
            lastCounts = (s.readCount, s.watchCount, now)
        }
        if let r = s.reading, let v = r.value, r.at != lastNormalizedAt {
            lastNormalizedAt = r.at
            let out = normalizer.update(raw: v, time: r.at)
            level = out.level
            span = out.span
        }
    }

    private func setWatch(_ on: Bool) async {
        watchError = await model.device.setDrawWatch(on)
        watchOn = on && watchError == nil
    }
}
