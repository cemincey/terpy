import Charts
import SwiftUI
import TerpyKit

/// Stats tab root (§7.9): entries to Care, Compare and Race the ghost, then summary, charts, best Rip Scores, 1v1 record per bot, calendar heat
/// map, device odometer next to Terpy's count, optional pacing / break tracker, session list,
/// CSV/JSON export. Reads M4's cycle store through `StatsStore`; works in Demo mode.
struct StatsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var span: StatsStore.Span = .month
    @State private var share: SharedFile?
    @State private var odometer: OdometerReading?
    @State private var showAll = false
    @State private var exportNote: String?
    @State private var query = ""
    @State private var filter: HistoryFilter = .all

    /// Empty history: say why, and offer the next step (connect, try Demo, or go run a cycle).
    @ViewBuilder private var emptyCard: some View {
        TCard {
            if theme.plate != nil {
                AlchemyArtView(.sigil)
                Text("No sessions yet · the vessel is empty")
                    .font(theme.type.title).foregroundStyle(theme.palette.textPrimary)
            }
            SettingsNote("No sessions yet. Every heat cycle (from Terpy or the device button) is logged here.")
            if model.deviceAvailable {
                TButton("Go to Dab", systemImage: "flame", fullWidth: true) { model.selectedTab = .home }
            } else {
                TButton("Connect a device", systemImage: "dot.radiowaves.left.and.right", kind: .primary, fullWidth: true) { connectAction() }
                if !model.demoMode {
                    TButton("Try Demo mode", systemImage: "play.circle", fullWidth: true) { model.setDemoMode(true) }
                }
            }
        }
        .environment(\.screenMode, .ritual)
    }

    /// With a claimed device: retry the link. Without one: Settings, where the Device card claims it.
    private func connectAction() {
        if model.connections.primary != nil && !model.demoMode {
            model.device.retry()
        } else {
            model.openSettings()
        }
    }

    /// R15 M3: search the history by profile name or note.
    private var historySearch: some View {
        HStack(spacing: Space.xs) {
            Image(systemName: "magnifyingglass")
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .accessibilityHidden(true)
            TextField("Search profiles and notes", text: $query)
                .font(theme.type.body)
                .foregroundStyle(theme.palette.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("stats.search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(TTapStyle())
                .accessibilityLabel("Clear search")
            }
        }
        .frame(minHeight: 44)
    }

    var body: some View {
        let stats = M8Hub.stats(model)
        let range = stats.range(span)
        let agg = stats.aggregator
        let summary = agg.summary(in: range)
        let unit = model.units
        TScreen(id: "stats", title: "Stats", subtitle: model.device.isDemo ? "Demo history" : "Sessions, history and care",
                showsGear: true, mode: .laboratory) {
            // The tools that read your own sessions, one tap from the tab root.
            TCard {
                SettingsLinkRow(title: "Care", detail: "Cleaning, parts, battery, help", systemImage: "sparkles",
                                accessibilityID: "stats.care") { CareView() }
                SettingsLinkRow(title: "Compare profiles", detail: "Two profiles, your own sessions", systemImage: "arrow.left.arrow.right",
                                accessibilityID: "stats.compare") { CompareView() }
                SettingsLinkRow(title: "Race the ghost", detail: "Replay your best cycle live", systemImage: "flag.checkered",
                                accessibilityID: "stats.ghostRace") { GhostRaceView() }
            }

            TSegmented(StatsStore.Span.allCases, selection: $span, groupLabel: "Date range") { $0.label }

            StatsSummaryCard(summary: summary, unit: unit)

            // R15 M3: the coach reads the newest cycles and names one lever, then the history
            // digest adds the views that were missing (search, filter, histogram, bests, week).
            CoachCard(report: CoachReport.make(from: stats.newestFirst))

            ProfileTuneCard()

            if stats.records.isEmpty {
                emptyCard
            } else {
                HistoryDigestCard(digest: HistoryDigest.make(from: stats.newestFirst), unit: unit)

                TSectionLabel(text: "Dabs")
                TCard { DabsChart(buckets: stats.buckets(span), granularity: span.granularity) }

                TSectionLabel(text: "Average peak temperature")
                TCard { AvgTempChart(buckets: stats.buckets(span), unit: unit) }

                TSectionLabel(text: "Heat time")
                TCard { HeatTimeChart(buckets: stats.buckets(span)) }

                let usage = agg.profileUsage(in: range)
                if !usage.isEmpty {
                    TSectionLabel(text: "Profile usage")
                    TCard { ProfileUsageChart(usage: usage) }
                }

                TSectionLabel(text: "Calendar")
                TCard { HeatMapGrid(cells: agg.heatMap(from: stats.range(.quarter).lowerBound, to: Date()), calendar: stats.calendar) }

                let best = agg.bestRipScores(limit: 5)
                if !best.isEmpty {
                    TSectionLabel(text: "Best Rip Scores")
                    TCard {
                        ForEach(best) { r in
                            SettingsValueRow("\(r.profileName) · \(r.startedAt.formatted(date: .abbreviated, time: .omitted))",
                                             "\(Int((r.ripScore ?? 0).rounded()))")
                        }
                    }
                }
            }

            FaceoffRecordCard()

            TSectionLabel(text: "Odometer")
            TCard {
                SettingsValueRow("Dabs Terpy logged", "\(stats.countedTotal)")
                if let d = odometer?.lifetimeDabs { SettingsValueRow("Lifetime dabs (device)", "\(d)") }
                if let t = odometer?.lifetimeHeatSeconds { SettingsValueRow("Lifetime heat time (device)", M8Format.duration(Double(t))) }
                if let d = odometer?.tripDabs { SettingsValueRow("Trip dabs (device)", "\(d)") }
                if odometer == nil {
                    SettingsNote(model.device.settingsSession == nil ? "Connect to read the device's own counters." : "This device doesn't report its counters.")
                    if model.device.settingsSession == nil && !model.deviceAvailable {
                        TButton("Reconnect", systemImage: "arrow.clockwise", fullWidth: true) { connectAction() }
                    }
                }
                SettingsNote("Terpy counts cycles of 20 s or more that reach 450 °F; the device counts its own way, so the numbers can differ.")
            }

            PacingCards()

            TSectionLabel(text: "Sessions")
            TCard {
                // R15 M3 history v2: search and filter the history in place.
                historySearch
                TSegmented(HistoryFilter.allCases, selection: $filter, groupLabel: "Session filter") { $0.label }
                let list = HistoryFilter.rows(stats.newestFirst, filter: filter, query: query)
                if list.isEmpty {
                    SettingsNote(query.isEmpty
                                 ? "Nothing matches this filter."
                                 : "No session matches “\(query)”.")
                        .environment(\.screenMode, .ritual)
                }
                ForEach(showAll ? list : Array(list.prefix(15))) { r in
                    SessionRowLink(record: r, cycle: stats.cyclesByID[r.id])
                }
                if list.count > 15 {
                    TButton(showAll ? "Show fewer" : "Show all \(list.count)", fullWidth: true) { showAll.toggle() }
                }
            }

            TSectionLabel(text: "Export")
            TCard {
                ForEach(StatsStore.ExportKind.allCases) { kind in
                    TButton(kind.label, systemImage: "square.and.arrow.up", fullWidth: true) {
                        exportNote = nil
                        if let url = stats.exportFile(kind) {
                            exportNote = "Export ready: \(url.lastPathComponent). Pick where to keep it in the share sheet."
                            share = SharedFile(url: url)
                        }
                    }
                }
                // The result sits under the buttons that made it.
                if let e = stats.exportError {
                    TNote(e, tone: .error)
                } else if let note = exportNote {
                    TNote(note, tone: .success) { exportNote = nil }
                }
            }
        }
        .shareFile($share)
        .onAppear { stats.reloadIfStale() }
        .onChange(of: model.device.sessions.lastCycle?.id) { _, _ in stats.reload() }
        .task(id: model.device.link.isConnected) {
            odometer = await model.device.readDeviceSettings()?.odometer
            if odometer?.lifetimeDabs == nil && odometer?.lifetimeHeatSeconds == nil && odometer?.tripDabs == nil { odometer = nil }
        }
    }
}

// MARK: - Pieces

struct StatsSummaryCard: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicType
    var summary: StatsSummary
    var unit: TempUnit

    var body: some View {
        // Three tiles side by side clip at accessibility sizes; stack them there instead.
        let row = dynamicType.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.m))
                                                  : AnyLayout(HStackLayout(alignment: .top))
        TCard {
            row {
                tile("\(summary.countedSessions)", "dabs")
                tile(M8Format.duration(summary.totalHeatSeconds), "heat time")
                tile(summary.averagePeakTempF.map { M8Format.temp($0, unit) } ?? "—", "avg peak")
            }
            row {
                tile("\(summary.activeDays)", "active days")
                tile(summary.averageRipScore.map { "\(Int($0.rounded()))" } ?? "—", "avg Rip Score")
                tile("\(summary.notCountedSessions)", "not counted")
            }
            if summary.careSessions > 0 { SettingsNote("\(summary.careSessions) care cycle\(summary.careSessions == 1 ? "" : "s") not counted.") }
        }
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(value).font(theme.type.numerals).foregroundStyle(theme.palette.textPrimary).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct SessionRowLink: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var record: SessionHistoryRecord
    var cycle: RecordedCycle?

    var body: some View {
        let p = theme.palette
        NavigationLink {
            SessionDetailView(record: record, cycle: cycle)
        } label: {
            HStack(spacing: Space.m) {
                // Counted = filled dot, not counted = hollow ring (never color alone).
                Circle()
                    .fill(record.counted ? p.accent : Color.clear)
                    .overlay(Circle().stroke(record.counted ? Color.clear : p.textSecondary, lineWidth: 1.5))
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(record.profileName).font(theme.type.body).foregroundStyle(p.textPrimary)
                    Text(M8Format.date(record.startedAt) + " · " + M8Format.duration(record.durationS))
                        .font(theme.type.caption).foregroundStyle(p.textSecondary)
                }
                Spacer()
                Text(M8Format.temp(record.peakTempF, model.units)).font(theme.type.numeralsSmall).foregroundStyle(p.textSecondary)
                Image(systemName: "chevron.right").font(theme.type.caption.weight(.bold)).foregroundStyle(p.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(TTapStyle())
        .accessibilityValue(record.counted ? "Counted" : "Not counted")
    }
}

/// 1v1 record per bot (§7.9), from M7's progress.
struct FaceoffRecordCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = FaceoffHub.store(for: model)
        let rows = StatsAggregator.faceoffRecords(store.progress)
        if !rows.isEmpty {
            TSectionLabel(text: "1v1 record")
            TCard {
                ForEach(rows, id: \.botID) { row in
                    let name = store.roster.personas.first { $0.id == row.botID }.map { store.name($0) } ?? row.botID
                    SettingsValueRow(name, "\(row.record.wins)–\(row.record.losses)" + (row.record.draws > 0 ? "–\(row.record.draws)" : ""))
                }
                SettingsNote("Wins–losses(–draws). Rating \(Int(store.rating.rating.rounded())).")
            }
        }
    }
}

/// Optional pacing totals and break tracker (§7.9): off by default, facts only.
struct PacingCards: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var plannedDays = 7

    var body: some View {
        let settings = M8Hub.settings(model)
        let stats = M8Hub.stats(model)
        let care = M8Hub.care(model)
        TSectionLabel(text: "Pacing (optional)")
        TCard {
            TToggle("Daily pacing totals", isOn: Binding(get: { settings.pacingEnabled }, set: { settings.pacingEnabled = $0 }))
            if let pace = PacingStats.pacing(stats.aggregator, now: Date(), enabled: settings.pacingEnabled) {
                ForEach(pace.lines, id: \.self) { SettingsNote($0) }
            }
            TToggle("Break tracker", isOn: Binding(get: { settings.toleranceBreakEnabled }, set: { settings.toleranceBreakEnabled = $0 }))
            if let b = PacingStats.breaks(care.breaks, now: Date(), calendar: stats.calendar, enabled: settings.toleranceBreakEnabled) {
                ForEach(b.lines, id: \.self) { SettingsNote($0) }
                if b.current == nil {
                    TStepper("Planned break", value: $plannedDays, in: 1...90, step: 1) { "\($0) day\($0 == 1 ? "" : "s")" }
                    TButton("Start a break", systemImage: "pause.circle", fullWidth: true) { care.startBreak(plannedDays: plannedDays) }
                } else {
                    TButton("End the break", systemImage: "play.circle", fullWidth: true) { care.endBreak() }
                }
            }
        }
    }
}

// MARK: - R8: a profile change the history supports

/// One honest suggestion from the owner's own recorded cycles, with a reviewed way to apply it.
/// Nothing is written to the device from here: the button opens the normal quick-edit sheet.
struct ProfileTuneCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var edit = false

    var body: some View {
        let dev = model.device
        if !dev.phase.isRunning,
           let s = ProfileAdvisor.suggest(profile: dev.profileSnapshot, cycles: dev.sessions.recent) {
            TCard(compact: true) {
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Image(systemName: "wand.and.stars")
                        .foregroundStyle(theme.palette.accentText)
                        .accessibilityHidden(true)
                    Text("From your history")
                        .font(theme.type.headline)
                        .foregroundStyle(theme.palette.textPrimary)
                }
                Text(Self.line(s, celsius: model.units == .celsius))
                    .font(theme.type.callout)
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                TButton("Review \(s.field == .tempF ? "temperature" : "time")",
                        systemImage: "slider.horizontal.3", kind: .secondary, fullWidth: true) {
                    edit = true
                }
            }
            .accessibilityElement(children: .contain)
            .tSheet(isPresented: $edit, title: "Tune \(dev.activeProfile.name)", scrolls: true) {
                SlotQuickEditView(initialTempF: s.field == .tempF ? s.proposedValue : nil,
                                  initialTimeS: s.field == .timeS ? s.proposedValue : nil) { edit = false }
            }
        }
    }

    static func line(_ s: ProfileSuggestion, celsius: Bool) -> String {
        let count = "\(s.sampleCount) cycle\(s.sampleCount == 1 ? "" : "s")"
        switch s.field {
        case .timeS:
            return "Your last \(count) stopped around \(Int(s.proposedValue.rounded())) s, not \(Int(s.currentValue.rounded())) s. A shorter stored time matches how you dab."
        case .tempF:
            return "Peaks over your last \(count) ran hot. Try \(CycleRecapCard.temp(s.proposedValue, celsius: celsius)) instead of \(CycleRecapCard.temp(s.currentValue, celsius: celsius))."
        }
    }
}

// MARK: - R15 M3: coach, history digest and filters

/// One lever from the owner's own last cycles, in plain words. Advice only.
struct CoachCard: View {
    @Environment(\.theme) private var theme
    var report: CoachReport

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            TSectionLabel(text: "Coach")
            TCard {
                if report.cycles == 0 {
                    Text("No counted cycles yet. Run one, then the coach has something to read.")
                        .font(theme.type.callout)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let headline = report.headline {
                    Text(headline)
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(p.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let step = report.nextStep {
                        Label(step, systemImage: "arrow.turn.down.right")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if report.levers.count > 1 {
                        Text(rest(report.levers.dropFirst()))
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                    SettingsNote("From your last \(report.cycles) counted cycles. Nothing is changed for you.")
                } else {
                    Text("Nothing stood out across your last \(report.cycles) counted cycles.")
                        .font(theme.type.callout.weight(.semibold))
                        .foregroundStyle(p.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    SettingsNote("The coach reads cycles you already recorded. It never starts or changes heat.")
                }
            }
        }
    }

    private func rest<C: Collection>(_ levers: C) -> String where C.Element == CoachReport.Lever {
        levers.prefix(2).map { "\(short($0.kind)) \($0.count)" }.joined(separator: " · ")
    }

    private func short(_ kind: CycleAdvice.Kind) -> String {
        switch kind {
        case .earlyPull: "Early pulls"
        case .hotPeak: "Hot peaks"
        case .noDraw: "No draw"
        case .spikyDraw: "Spiky pulls"
        case .shortCycle: "Short cycles"
        case .chamberCare: "Chamber care"
        case .steady: "Steady"
        }
    }
}

/// Peak-temperature spread, this week's heat time and personal records.
struct HistoryDigestCard: View {
    @Environment(\.theme) private var theme
    var digest: HistoryDigest
    var unit: TempUnit

    var body: some View {
        VStack(alignment: .leading, spacing: theme.space.rowGap) {
            TSectionLabel(text: "This week and records")
            TCard {
                SettingsValueRow("Heat time this week", M8Format.duration(digest.weeklyHeatS))
                if digest.hasBuckets {
                    Text("Peak temperature spread")
                        .font(theme.type.caption.weight(.semibold))
                        .foregroundStyle(theme.palette.textSecondary)
                    histogram
                    SettingsNote("Counted sessions, 25 °F buckets from 400 to 650 °F.")
                }
                if let peak = digest.bestPeakF {
                    SettingsValueRow("Highest peak", M8Format.temp(peak, unit))
                }
                if let rip = digest.bestRipScore {
                    SettingsValueRow("Best Rip Score", String(format: "%.0f", rip))
                }
                if let longest = digest.longestCycleS {
                    SettingsValueRow("Longest cycle", M8Format.duration(longest))
                }
                if let pulls = digest.mostPulls, pulls > 0 {
                    SettingsValueRow("Most pulls in a cycle", "\(pulls)")
                }
            }
        }
    }

    private var histogram: some View {
        let p = theme.palette
        let maxCount = max(1, digest.buckets.map(\.count).max() ?? 1)
        return HStack(alignment: .bottom, spacing: Space.xs) {
            ForEach(digest.buckets) { b in
                RoundedRectangle(cornerRadius: 3)
                    .fill(b.count > 0 ? p.accent : p.track)
                    .frame(height: 10 + 46 * CGFloat(b.count) / CGFloat(maxCount))
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(b.label) degrees, \(b.count) session\(b.count == 1 ? "" : "s")")
            }
        }
        .frame(height: 60, alignment: .bottom)
        .accessibilityElement(children: .contain)
    }
}

/// R15 M3: the session list filter. Pure view logic so it stays obvious.
private enum HistoryFilter: String, CaseIterable, Identifiable {
    case all, counted, care, faceoff

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: "All"
        case .counted: "Counted"
        case .care: "Care"
        case .faceoff: "Faceoff"
        }
    }

    func matches(_ r: SessionHistoryRecord) -> Bool {
        switch self {
        case .all: true
        case .counted: r.counted
        case .care: r.isCare
        case .faceoff: r.source == .faceoff
        }
    }

    static func rows(_ records: [SessionHistoryRecord], filter: HistoryFilter, query: String) -> [SessionHistoryRecord] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return records.filter { r in
            guard filter.matches(r) else { return false }
            guard !q.isEmpty else { return true }
            return r.profileName.localizedCaseInsensitiveContains(q)
                || r.notes.localizedCaseInsensitiveContains(q)
        }
    }
}
