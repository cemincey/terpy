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

    var body: some View {
        let p = theme.palette
        TScreen(id: "diagnostics", title: "Diagnostics", subtitle: "Bluetooth link and frame log", showsNavBar: true, mode: .laboratory) {
            TCard {
                SettingsLinkRow(title: "Sensor check", detail: "Live draw-sensor bytes, decoded value, rate",
                                systemImage: "sensor.fill", accessibilityID: "diagnostics.sensorCheck") { SensorCheckView() }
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

    private func refresh() async {
        let dev = model.device
        header = await dev.diagnosticsHeader()
        recent = Array(dev.log.snapshot.suffix(80).reversed())
        events = dev.log.connectionHistory
    }

    private func export() async {
        exportError = nil
        let dev = model.device
        let text = dev.log.exportText(header: await dev.diagnosticsHeader())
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
