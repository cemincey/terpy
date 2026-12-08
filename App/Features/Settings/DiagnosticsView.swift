import SwiftUI
import TerpyKit
import UIKit

/// Settings → Advanced → Diagnostics (§5.6, §7.10): link state, RSSI, device limits, session
/// counters, connection events and the redacted BLE frame log (last 5,000), exportable as a text
/// file through the share sheet. Auth bytes and the key never appear (FrameLog + DiagnosticsLog scrub).
struct DiagnosticsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var header: [String] = []
    @State private var recent: [DiagnosticsLog.Entry] = []
    @State private var events: [DiagnosticsLog.Entry] = []
    @State private var exportURL: URL?
    @State private var exportError: String?
    @State private var stages: [ConnectionStage] = []

    var body: some View {
        let p = theme.palette
        TScreen(id: "diagnostics", title: "Diagnostics", subtitle: "Bluetooth link and frame log", showsNavBar: true, mode: .laboratory) {
            TCard {
                SettingsLinkRow(title: "Sensor check", detail: "Live draw-sensor bytes, decoded value, rate",
                                systemImage: "sensor.fill", accessibilityID: "diagnostics.sensorCheck") { SensorCheckView() }
                SettingsLinkRow(title: "Chamber check", detail: "Grade a finished cycle and watch the chamber drift",
                                systemImage: "checklist", accessibilityID: "diagnostics.chamberCheck") { ChamberCheckView() }
            }

            TSectionLabel(text: "Check connection")
            TCard {
                ForEach(stages) { stage in stageRow(stage) }
                SettingsNote("Built from what Terpy already knows; checking sends nothing to the device.")
            }
            .accessibilityIdentifier("diagnostics.checkConnection")

            if !stages.isEmpty {
                // R15 M7: the staged list finished into one plain next step.
                let step = ConnectionCheck.nextStep(stages)
                TCard {
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Image(systemName: nextStepSymbol(step.tone))
                            .foregroundStyle(nextStepTint(step.tone))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("Next step")
                                .font(theme.type.caption.weight(.semibold))
                                .foregroundStyle(p.textSecondary)
                            Text(step.headline)
                                .font(theme.type.body.weight(.semibold))
                                .foregroundStyle(p.textPrimary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(step.detail)
                                .font(theme.type.caption)
                                .foregroundStyle(p.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Next step. \(step.headline). \(step.detail)")
                }
                .accessibilityIdentifier("diagnostics.nextStep")
            }

            TCard {
                ForEach(header, id: \.self) { line in
                    Text(line)
                        .font(theme.surface == .plate ? theme.type.caption : .system(.caption, design: .monospaced))
                        .foregroundStyle(p.textPrimary)
                        .textSelection(.enabled)
                }
            }

            TButton("Export log", systemImage: "square.and.arrow.up", kind: .primary, fullWidth: true) {
                Task { await export() }
            }
            .accessibilityIdentifier("diagnostics.export")
            if let exportError {
                TNote(exportError, tone: .error) { self.exportError = nil }
            }

            TSectionLabel(text: "Cycle timing capture")
            TCard {
                let cap = model.device.timingCapture
                Text(cap.rows.isEmpty
                     ? "Nothing captured yet. Start a cycle and Terpy notes the clocks once a second."
                     : "\(cap.rows.count) rows · \(cap.recording ? "recording" : "stopped")")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(cap.rows.suffix(6).enumerated()), id: \.offset) { _, r in
                    Text("\(Int(r.t))s \(r.state) elap \(r.deviceElapsedS.map { String(Int($0)) } ?? "-") left \(r.deviceRemainingS.map { String(Int($0)) } ?? "-") hold \(r.holdRemainingS.map(String.init) ?? "-")")
                        .font(theme.surface == .plate ? theme.type.caption : .system(.caption2, design: .monospaced))
                        .foregroundStyle(p.textPrimary)
                }
                TButton("Copy CSV", systemImage: "doc.on.doc", fullWidth: true) {
                    UIPasteboard.general.string = cap.csv
                }
                .disabled(cap.rows.isEmpty)
                .accessibilityIdentifier("diagnostics.copyTiming")
                SettingsNote("Read-only: these are values Terpy already polls. Nothing is sent to the device.")
            }

            TSectionLabel(text: "Connection events")
            TCard {
                if events.isEmpty {
                    Text("None yet.").font(theme.type.caption).foregroundStyle(p.textSecondary).environment(\.screenMode, .ritual)
                }
                ForEach(Array(events.suffix(30).reversed().enumerated()), id: \.offset) { _, e in
                    entry(e)
                }
            }

            TSectionLabel(text: "Latest frames (\(model.device.log.count) kept)")
            TCard {
                if recent.isEmpty {
                    Text("No frames yet. Connect a device or turn on Demo mode.")
                        .font(theme.type.caption).foregroundStyle(p.textSecondary)
                        .environment(\.screenMode, .ritual)
                }
                ForEach(Array(recent.enumerated()), id: \.offset) { _, e in entry(e) }
            }
        }
        .task {
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .sheet(item: Binding(get: { exportURL.map(ShareItem.init) }, set: { if $0 == nil { exportURL = nil } })) { item in
            ShareSheet(items: [item.url])
        }
    }

    private func stageRow(_ s: ConnectionStage) -> some View {
        let p = theme.palette
        let symbol: String
        let tint: Color
        let word: String
        switch s.result {
        case .pass: symbol = "checkmark.circle.fill"; tint = p.success; word = "Passed"
        case .fail: symbol = "xmark.octagon.fill"; tint = p.danger; word = "Failed"
        case .unknown: symbol = "questionmark.circle"; tint = p.textSecondary; word = "Unknown"
        }
        return HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Image(systemName: symbol).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(s.stage.title).font(theme.type.body).foregroundStyle(p.textPrimary)
                if let advice = s.advice {
                    Text(advice).font(theme.type.caption).foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(s.stage.title). \(word). \(s.advice ?? "")")
    }

    private func entry(_ e: DiagnosticsLog.Entry) -> some View {
        let warn = e.level >= .warning
        let stamp = e.time.formatted(date: .omitted, time: .standard)
        // Warnings carry a glyph and a spoken prefix, not just the danger colour.
        return HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            if warn {
                Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
            }
            Text("\(stamp)  \(e.message)")
                .lineLimit(3)
        }
        .font(theme.surface == .plate ? theme.type.caption : .system(.caption2, design: .monospaced))
        .foregroundStyle(warn ? (theme.surface == .plate && e.level == .warning ? theme.palette.warning : theme.palette.danger) : theme.palette.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel((warn ? "Warning. " : "") + "\(stamp) \(e.message)")
    }

    private func nextStepSymbol(_ tone: ConnectionCheck.NextStep.Tone) -> String {
        switch tone {
        case .act: "exclamationmark.circle.fill"
        case .watch: "questionmark.circle"
        case .done: "checkmark.circle.fill"
        }
    }

    private func nextStepTint(_ tone: ConnectionCheck.NextStep.Tone) -> Color {
        switch tone {
        case .act: theme.palette.danger
        case .watch: theme.palette.textSecondary
        case .done: theme.palette.success
        }
    }

    private func refresh() async {        let dev = model.device
        header = await dev.diagnosticsHeader()
        stages = dev.connectionStages
        recent = Array(dev.log.snapshot.suffix(80).reversed())
        events = dev.log.connectionHistory
    }

    private func export() async {
        exportError = nil
        let dev = model.device
        var lines = await dev.diagnosticsHeader()
        lines += ["", "## Connection check"] + ConnectionCheck.exportLines(dev.connectionStages)
        lines += ["", "## Latest cycle analysis"]
        lines += CycleAnalysisLookup.latestSummary(model)
        lines += ["", "## Lighting: last writes (path, bytes, result, errno, read-back, format)"]
        lines += dev.lighting.ledger.exportLines()
        lines += ["Lighting capability: \(dev.lightingCapability.rawValue) · remembered colour format: \(dev.lighting.rememberedFormat?.rawValue ?? "none")"]
        lines += ["", "## Cycle timing capture (CSV)"]
        lines += dev.timingCapture.rows.isEmpty ? ["(none)"] : dev.timingCapture.csv.split(separator: "\n").map(String.init)
        let text = dev.log.exportText(header: lines)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("terpy-diagnostics-\(stamp).txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            exportURL = url
        } catch {
            exportError = "Couldn't write the log file: \(error.localizedDescription)"
        }
    }
}

private struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// UIKit share sheet (Files, AirDrop, Messages…).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
