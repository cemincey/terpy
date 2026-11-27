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
        let now = Date()
        let snap = SnapshotStore.read()
        let group = AppGroup.isAvailable
        var entries = [SnapshotEntry(date: now, snapshot: snap, groupAvailable: group)]
        // Flip to the "Last seen …" state on time: two minutes after the app last wrote, a widget must
        // stop saying "Connected" / "Heating" even if nothing reloads it (the app may have been closed).
        if let snap {
            let staleAt = snap.updatedAt.addingTimeInterval(WidgetSnapshot.staleAfter + 1)
            if staleAt > now { entries.append(SnapshotEntry(date: staleAt, snapshot: snap, groupAvailable: group)) }
        }
        // The app reloads timelines when the snapshot changes; the refresh keeps everything else honest.
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct TerpyStatusWidget: Widget {
    let kind = "TerpyStatusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            StatusWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    if let p = entry.snapshot?.palette, p.usesPlate {
                        Color(terpyHex: p.background)
                    } else {
                        LinearGradient(colors: WidgetStyle.containerColors,
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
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
            if let palette = snap.palette, palette.usesPlate {
                PlateStatusView(snap: snap, now: entry.date, family: family,
                                style: WidgetInstrumentStyle(palette: palette))
            } else {
                switch family {
                case .systemMedium: MediumView(snap: snap, now: entry.date)
                case .accessoryCircular: CircularView(snap: snap)
                case .accessoryRectangular: RectangularView(snap: snap, now: entry.date)
                default: SmallView(snap: snap, now: entry.date)
                }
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
            VStack(alignment: .leading, spacing: Space.xs) {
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

/// "DEMO" marker: the numbers are simulated, so every family says so.
private struct DemoTag: View {
    var body: some View {
        Text("DEMO")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, Space.xs)
            .background(Capsule().fill(.white.opacity(0.22)))
            .accessibilityLabel("Demo data")
    }
}

private struct SmallView: View {
    var snap: WidgetSnapshot
    var now: Date

    var body: some View {
        let stale = snap.isStale(at: now)
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Image(systemName: "flame.fill").foregroundStyle(stale ? Color.secondary : WidgetStyle.phaseColor(snap.phase))
                Text(snap.deviceName).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if snap.isDemo { DemoTag() }
            }
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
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
            // Never "Connected" or "Heating" from an old snapshot.
            Text(snap.statusLine(at: now))
                .font(.caption.weight(.medium))
                .foregroundStyle(snap.connected && !stale ? WidgetStyle.good : .white.opacity(0.7))
                .lineLimit(1)
            footer(stale: stale)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func footer(stale: Bool) -> some View {
        Group {
            if stale {
                Text("Last seen \(snap.updatedAt, style: .relative) ago")
            } else {
                Text("Updated just now")
            }
        }
        .font(.caption2).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
    }
}

private struct MediumView: View {
    var snap: WidgetSnapshot
    var now: Date

    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Text("LAST SESSION").font(.caption2.weight(.semibold)).tracking(1).foregroundStyle(.white.opacity(0.6))
                    if snap.isDemo { DemoTag() }
                }
                if let s = snap.lastSession {
                    HStack(spacing: Space.xs) {
                        Circle().fill(Color(terpyHex: s.colorHex)).frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(s.profileName).font(.headline).lineLimit(1)
                    }
                    Text("\(WidgetTemp.full(s.peakF, celsius: snap.celsius)) · \(WidgetFormat.duration(s.durationS))")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.8))
                    Text("\(s.endedAt, style: .relative) ago").font(.caption).foregroundStyle(.white.opacity(0.6))
                } else {
                    Text("No sessions yet").font(.headline)
                    Text("Cycles show up here after they end.").font(.caption).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                HStack(spacing: Space.xs) {
                    Image(systemName: WidgetStyle.batterySymbol(snap.batteryPct, charging: snap.charging))
                        .foregroundStyle(WidgetStyle.battery(snap.batteryPct))
                    Text(snap.batteryPct.map { "\($0)%" } ?? "—").font(.caption.weight(.semibold))
                    Text("· \(snap.statusLine(at: now))").font(.caption).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: Space.xs) {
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
            Image(systemName: snap.isDemo ? "play.circle.fill" : (snap.charging ? "bolt.fill" : "flame.fill"))
        } currentValueLabel: {
            Text(snap.batteryPct.map { "\($0)" } ?? "—")
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
        .accessibilityLabel((snap.isDemo ? "Demo. " : "") + WidgetSpoken.battery(snap.batteryPct, charging: snap.charging))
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
    var now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(snap.isDemo ? "Terpy · Demo" : "Terpy · Rip Score").font(.caption2.weight(.semibold)).widgetAccentable()
            Text(snap.lastRipScore.map { "\($0)" } ?? "—").font(.title2.weight(.bold))
            Text(subtitle).font(.caption2).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var subtitle: String {
        if let s = snap.lastSession { return "\(s.profileName) · \(WidgetTemp.full(s.peakF, celsius: snap.celsius))" }
        return snap.statusLine(at: now)
    }
}

/// Duration text for widgets: seconds under a minute, else "m min s s".
enum WidgetFormat {
    static func duration(_ seconds: Int) -> String {
        let s = max(seconds, 0)
        return s >= 60 ? "\(s / 60) min \(s % 60) s" : "\(s) s"
    }
}

// Capability-only branch: the five original widget layouts above are intentionally unchanged.
private struct PlateStatusView: View {
    var snap: WidgetSnapshot
    var now: Date
    var family: WidgetFamily
    var style: WidgetInstrumentStyle

    private var heating: Bool { ["preheat", "ready", "active", "cooldown"].contains(snap.phase) }
    private var battery: String { snap.batteryPct.map { "\($0)%" } ?? "—" }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                VStack(spacing: Space.xs) {
                    Text(snap.isDemo ? "DEMO" : "BATTERY").font(WidgetInstrumentStyle.mono(.caption2))
                    Text(battery).font(WidgetInstrumentStyle.mono(.headline, weight: .semibold))
                    meter
                }
                .padding(Space.xs)
                .overlay { Rectangle().strokeBorder(style.ink, lineWidth: 1) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel((snap.isDemo ? "Demo. " : "") + WidgetSpoken.battery(snap.batteryPct, charging: snap.charging))
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 0) {
                    Text(snap.isDemo ? "TERPY · DEMO" : "TERPY").font(WidgetInstrumentStyle.mono(.caption2, weight: .semibold))
                    Text("Battery \(battery)").font(WidgetInstrumentStyle.mono(.headline))
                    Text(snap.statusLine(at: now)).font(WidgetInstrumentStyle.mono(.caption2)).lineLimit(1)
                    meter
                }
            case .systemMedium where heating:
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(snap.isDemo ? "\(snap.deviceName) · DEMO" : snap.deviceName)
                            .font(WidgetInstrumentStyle.mono(.caption, weight: .semibold)).lineLimit(1)
                        Text(snap.statusLine(at: now)).font(WidgetInstrumentStyle.mono(.caption2))
                            .foregroundStyle(style.secondary).lineLimit(1)
                        Text("Battery \(battery)").font(WidgetInstrumentStyle.mono(.caption))
                        meter
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    WidgetPlateStopButton(style: style).frame(width: 112) // space-ok: dominant action width
                }
                .padding(Space.s)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { WidgetPlateFrame().stroke(style.ink.opacity(0.48), lineWidth: 1) }
            case .systemSmall where heating:
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(snap.isDemo ? "\(snap.deviceName) · DEMO" : snap.deviceName)
                        .font(WidgetInstrumentStyle.mono(.caption, weight: .semibold)).lineLimit(1)
                    Text(snap.statusLine(at: now)).font(WidgetInstrumentStyle.mono(.caption2))
                        .foregroundStyle(style.secondary).lineLimit(1)
                    meter
                    WidgetPlateStopButton(style: style)
                }
                .padding(Space.s)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { WidgetPlateFrame().stroke(style.ink.opacity(0.48), lineWidth: 1) }
            default:
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack {
                        Text(snap.deviceName.uppercased()).lineLimit(1)
                        Spacer(minLength: 0)
                        if snap.isDemo { Text("DEMO").accessibilityLabel("Demo data") }
                    }
                    .font(WidgetInstrumentStyle.mono(.caption, weight: .semibold))
                    if family == .systemMedium {
                        HStack(alignment: .top, spacing: Space.m) {
                            session
                            Spacer(minLength: 0)
                            VStack(alignment: .trailing, spacing: Space.xs) {
                                Text(battery).font(WidgetInstrumentStyle.mono(.title2, weight: .semibold))
                                Text(snap.charging ? "Charging" : "Battery").font(WidgetInstrumentStyle.mono(.caption2))
                                Text(snap.lastRipScore.map { "Rip \($0)" } ?? "No score")
                                    .font(WidgetInstrumentStyle.mono(.caption))
                            }
                        }
                    } else {
                        Text(battery)
                            .font(WidgetInstrumentStyle.mono(.largeTitle, weight: .semibold))
                            .lineLimit(1).minimumScaleFactor(0.6)
                        Text(snap.charging ? "Battery · charging" : "Battery").font(WidgetInstrumentStyle.mono(.caption2))
                    }
                    meter
                    Text(snap.statusLine(at: now))
                        .font(WidgetInstrumentStyle.mono(.caption2))
                        .foregroundStyle(style.secondary).lineLimit(1)
                    if heating {
                        // Never start heat. Even a stale snapshot keeps an explicit safe Stop affordance.
                        WidgetPlateStopButton(style: style)
                    }
                }
                .padding(Space.s)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .overlay { WidgetPlateFrame().stroke(style.ink.opacity(0.48), lineWidth: 1) }
            }
        }
        .foregroundStyle(style.ink)
    }

    private var meter: some View {
        WidgetPlateMeter(progress: Double(snap.batteryPct ?? 0) / 100, style: style)
            .accessibilityLabel(WidgetSpoken.battery(snap.batteryPct, charging: snap.charging))
    }

    private var session: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("LAST SESSION").font(WidgetInstrumentStyle.mono(.caption2)).foregroundStyle(style.secondary)
            if let s = snap.lastSession {
                HStack(spacing: Space.xs) {
                    WidgetPlateSwatch(hex: s.colorHex, style: style)
                    Text(s.profileName).font(WidgetInstrumentStyle.mono(.subheadline, weight: .semibold)).lineLimit(1)
                }
                Text("\(WidgetTemp.full(s.peakF, celsius: snap.celsius)) · \(WidgetFormat.duration(s.durationS))")
                    .font(WidgetInstrumentStyle.mono(.caption)).lineLimit(1)
            } else {
                Text("No sessions yet").font(WidgetInstrumentStyle.mono(.caption))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
