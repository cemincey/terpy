import SwiftUI
import WidgetKit

// Home + Lock Screen widgets (§7.11): small (battery + status), medium (last session + rank),
// Lock Screen circular (battery) and rectangular (last Rip Score). All read the app's snapshot.

struct SnapshotEntry: TimelineEntry {
    var date: Date
    /// nil = no snapshot (app never ran, or no App Group container) → placeholder copy.
    var snapshot: WidgetSnapshot?
    var groupAvailable: Bool
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .placeholder, groupAvailable: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let snap: WidgetSnapshot? = context.isPreview ? (SnapshotStore.read() ?? .placeholder) : SnapshotStore.read()
        completion(SnapshotEntry(date: Date(), snapshot: snap, groupAvailable: AppGroup.isAvailable))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let entry = SnapshotEntry(date: Date(), snapshot: SnapshotStore.read(), groupAvailable: AppGroup.isAvailable)
        // The app reloads timelines when the snapshot changes; this refresh only keeps "x min ago" honest.
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(30 * 60))))
    }
}

struct TerpyStatusWidget: Widget {
    let kind = "TerpyStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            StatusWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [Color(terpyHex: 0x1A1420), Color(terpyHex: 0x2A1B16)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        }
        .configurationDisplayName("Terpy")
        .description("Your Puffco's battery, status and last session.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct StatusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: SnapshotEntry

    var body: some View {
        if let snap = entry.snapshot {
            switch family {
            case .systemMedium: MediumView(snap: snap)
            case .accessoryCircular: CircularView(snap: snap)
            case .accessoryRectangular: RectangularView(snap: snap)
            default: SmallView(snap: snap)
            }
        } else {
            EmptyStateView(family: family, groupAvailable: entry.groupAvailable)
        }
    }
}

private struct EmptyStateView: View {
    var family: WidgetFamily
    var groupAvailable: Bool

    var body: some View {
        switch family {
        case .accessoryCircular:
            Image(systemName: "flame").font(.title2).widgetAccentable()
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("Terpy").font(.headline)
                Text("Open Terpy once").font(.caption)
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "flame.fill").foregroundStyle(WidgetStyle.ember)
                Text("Terpy").font(.headline).foregroundStyle(.white)
                Text(groupAvailable ? "Open Terpy near your Puffco to fill this in."
                                    : "Widget data isn't shared in this install (App Group missing).")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

private struct SmallView: View {
    var snap: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "flame.fill").foregroundStyle(WidgetStyle.phaseColor(snap.phase))
                Text(snap.deviceName).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(snap.batteryPct.map { "\($0)" } ?? "—")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("%").font(.headline).foregroundStyle(.white.opacity(0.7))
                Image(systemName: WidgetStyle.batterySymbol(snap.batteryPct, charging: snap.charging))
                    .foregroundStyle(WidgetStyle.battery(snap.batteryPct))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WidgetSpoken.battery(snap.batteryPct, charging: snap.charging))
            Text(snap.statusText)
                .font(.caption.weight(.medium))
                .foregroundStyle(snap.connected ? WidgetStyle.good : .white.opacity(0.7))
                .lineLimit(1)
            Text(footer).font(.caption2).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var footer: String {
        snap.isDemo ? "Demo" : "Updated \(snap.updatedAt.formatted(.relative(presentation: .named)))"
    }
}

private struct MediumView: View {
    var snap: WidgetSnapshot

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("LAST SESSION").font(.caption2.weight(.semibold)).tracking(1).foregroundStyle(.white.opacity(0.6))
                if let s = snap.lastSession {
                    HStack(spacing: 6) {
                        Circle().fill(Color(terpyHex: s.colorHex)).frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(s.profileName).font(.headline).lineLimit(1)
                    }
                    Text("\(s.peakF)°F · \(s.durationS)s").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                    Text("\(s.endedAt, style: .relative) ago").font(.caption).foregroundStyle(.white.opacity(0.6))
                } else {
                    Text("No sessions yet").font(.headline)
                    Text("Cycles show up here after they end.").font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Image(systemName: WidgetStyle.batterySymbol(snap.batteryPct, charging: snap.charging))
                        .foregroundStyle(WidgetStyle.battery(snap.batteryPct))
                    Text(snap.batteryPct.map { "\($0)%" } ?? "—").font(.caption.weight(.semibold))
                    Text("· \(snap.statusText)").font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 6) {
                Text("RIP").font(.caption2.weight(.semibold)).tracking(1).foregroundStyle(.white.opacity(0.6))
                Text(snap.lastRipScore.map { "\($0)" } ?? "—")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(WidgetStyle.ember)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .accessibilityLabel(snap.lastRipScore.map { "Last Rip Score \($0)" } ?? "No Rip Score yet")
                Text(snap.rankName ?? "Unranked").font(.caption.weight(.semibold)).lineLimit(1)
                if let r = snap.rating { Text("\(r)").font(.caption2).foregroundStyle(.white.opacity(0.6)) }
                if snap.todayCycles > 0 {
                    Text("\(snap.todayCycles) today").font(.caption2).foregroundStyle(.white.opacity(0.6))
                }
            }
            .frame(width: 92)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct CircularView: View {
    var snap: WidgetSnapshot

    var body: some View {
        Gauge(value: Double(snap.batteryPct ?? 0), in: 0...100) {
            Image(systemName: snap.charging ? "bolt.fill" : "flame.fill")
        } currentValueLabel: {
            Text(snap.batteryPct.map { "\($0)" } ?? "—")
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
        .accessibilityLabel(WidgetSpoken.battery(snap.batteryPct, charging: snap.charging))
    }
}

/// VoiceOver strings shared by the widget views.
enum WidgetSpoken {
    static func battery(_ pct: Int?, charging: Bool) -> String {
        guard let pct else { return "Battery unknown" }
        return charging ? "Battery \(pct) percent, charging" : "Battery \(pct) percent"
    }
}

private struct RectangularView: View {
    var snap: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("Terpy · Rip Score").font(.caption2.weight(.semibold)).widgetAccentable()
            Text(snap.lastRipScore.map { "\($0)" } ?? "—").font(.title2.weight(.bold))
            Text(subtitle).font(.caption2).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var subtitle: String {
        if let s = snap.lastSession { return "\(s.profileName) · \(s.peakF)°F" }
        return snap.statusText
    }
}
