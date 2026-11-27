import Charts
import SwiftUI
import TerpyKit

/// Care & maintenance (§7.10): cleaning reminders, Warm Q-tip assist, parts tracker, maintenance
/// log, battery care, firmware, troubleshooting, and links to Puffco's own support pages.
struct CareView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var showAddPart = false
    @State private var showAddLog = false
    @State private var partNotice: CareNotice?
    @State private var logNotice: CareNotice?

    var body: some View {
        let p = theme.palette
        let care = M8Hub.care(model)
        TScreen(id: "care", title: "Care & maintenance", subtitle: model.device.isDemo ? "Demo data" : nil, showsNavBar: true, mode: .laboratory) {
            if let e = care.saveError { TNote(e, tone: .error) }

            CleaningCard()

            TSectionLabel(text: "Warm Q-tip")
            TCard {
                Text("Swab the chamber while it's still warm after a low-temperature cycle. You start the cycle; Terpy tells you when to swab.")
                    .font(theme.type.callout).foregroundStyle(p.textPrimary)
                SettingsLinkRow(title: "Start Warm Q-tip assist", systemImage: "wand.and.sparkles", accessibilityID: "care.qtip") { WarmQtipView() }
            }

            TSectionLabel(text: "Parts")
            TCard {
                if care.state.parts.isEmpty { SettingsNote("Track a chamber, atomizer, glass or carb cap to count dabs since it went in.").environment(\.screenMode, .ritual) }
                ForEach(care.state.parts) { part in
                    PartRow(part: part) { partNotice = $0 }
                }
                CareNoticeView(notice: $partNotice)
                TButton("Add a part", systemImage: "plus", fullWidth: true) { showAddPart = true }
            }

            TSectionLabel(text: "Maintenance log")
            TCard {
                TButton("Log maintenance", systemImage: "square.and.pencil", kind: .primary, fullWidth: true) { showAddLog = true }
                let entries = care.state.log.sorted { $0.date > $1.date }
                CareNoticeView(notice: $logNotice)
                if entries.isEmpty { SettingsNote("Nothing logged yet. Tap Log maintenance after you clean or swap something.").environment(\.screenMode, .ritual) }
                ForEach(entries.prefix(30)) { e in
                    LogRow(entry: e, partName: care.state.parts.first { $0.id == e.partID }?.label) { logNotice = $0 }
                }
            }

            BatteryCareCard()

            TSectionLabel(text: "Firmware")
            TCard {
                SettingsValueRow("Installed", model.device.info?.firmware?.display ?? (model.deviceAvailable ? "Unknown" : "Not connected"))
                if !model.deviceAvailable {
                    TButton("Open Settings to connect", systemImage: "gearshape", fullWidth: true) { model.openSettings() }
                }
                SettingsNote("Terpy never flashes firmware. Updates go through the official Puffco app.")
            }

            TroubleshootingCard()
        }
        .tSheet(isPresented: $showAddPart, title: "Add a part", scrolls: true) { AddPartForm { showAddPart = false; partNotice = CareNotice(text: "Part added. It counts dabs from now.", tone: .success) } }
        .tSheet(isPresented: $showAddLog, title: "Log maintenance", scrolls: true) { AddLogForm { showAddLog = false; logNotice = CareNotice(text: "Logged.", tone: .success) } }
        .onAppear { M8Hub.stats(model).reloadIfStale() }
    }
}

// MARK: - Cleaning reminders

struct CleaningCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var notice: CareNotice?

    var body: some View {
        let p = theme.palette
        let care = M8Hub.care(model)
        let rule = care.state.reminderRule
        TSectionLabel(text: "Cleaning reminder")
        TCard {
            if let s = care.reminderStatus {
                HStack(spacing: Space.m) {
                    if theme.segmented != nil {
                        TGauge(value: s.progress, label: "Clean", valueText: "", tint: s.isDue ? p.warning : p.accent, size: 54)
                            .accessibilityHidden(true)
                    } else {
                        ZStack {
                            Circle().stroke(p.track, lineWidth: 7)
                            Circle().trim(from: 0, to: min(max(s.progress, 0), 1))
                                .stroke(s.isDue ? p.warning : p.accent, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 54, height: 54)
                        .accessibilityHidden(true)
                    }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(s.isDue ? "Cleaning due" : "Next clean").font(theme.type.headline).foregroundStyle(p.textPrimary)
                        Text(statusLine(s)).font(theme.type.caption).foregroundStyle(p.textSecondary)
                    }
                }
                TButton("I cleaned it", systemImage: "checkmark.circle", kind: .primary, fullWidth: true) {
                    care.log(.cleaned)
                    notice = CareNotice(text: "Logged: cleaned just now. The reminder clock starts again.", tone: .success)
                }
                CareNoticeView(notice: $notice)
            } else {
                SettingsNote("Reminders are off.")
            }
            TToggle("By dab count", isOn: Binding(get: { rule.everyDabs != nil },
                                                  set: { care.setRule(everyDabs: $0 ? 20 : nil, everyDays: rule.everyDays) }))
            if let n = rule.everyDabs {
                TStepper("Clean every", value: Binding(get: { n }, set: { care.setRule(everyDabs: $0, everyDays: rule.everyDays) }),
                          in: CleaningReminderRule.dabRange, step: 5) { "\($0) dabs" }
            }
            TToggle("By days", isOn: Binding(get: { rule.everyDays != nil },
                                             set: { care.setRule(everyDabs: rule.everyDabs, everyDays: $0 ? 7 : nil) }))
            if let d = rule.everyDays {
                TStepper("Clean every", value: Binding(get: { d }, set: { care.setRule(everyDabs: rule.everyDabs, everyDays: $0) }),
                          in: CleaningReminderRule.dayRange, step: 1) { "\($0) day\($0 == 1 ? "" : "s")" }
            }
            SettingsNote("Counts Terpy's counted dabs. Notification: Settings → Notifications → Cleaning due.")
        }
    }

    private func statusLine(_ s: CleaningReminderStatus) -> String {
        var parts = ["\(s.dabsSinceCleaning) dabs and \(s.daysSinceCleaning) day\(s.daysSinceCleaning == 1 ? "" : "s") since the last clean"]
        if !s.isDue {
            if let d = s.dabsRemaining { parts.append("\(d) dabs left") }
            if let d = s.daysRemaining { parts.append("\(d) day\(d == 1 ? "" : "s") left") }
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Parts and log rows

struct PartRow: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicType
    var part: TrackedPart
    /// Where the result of Cleaned / Replaced / remove is shown (the Parts card, next to these buttons).
    var onNotice: (CareNotice) -> Void = { _ in }

    var body: some View {
        let p = theme.palette
        let care = M8Hub.care(model)
        let dabs = care.dabCount
        let ax = dynamicType.isAccessibilitySize
        // Two chips + delete clip side by side at accessibility sizes; stack them there.
        let actions = ax ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s)) : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text(part.label).font(theme.type.body.weight(.semibold)).foregroundStyle(p.textPrimary)
                Spacer()
                if part.isReplacementSuggested(currentDabCount: dabs) { TBadge("Replace?", tone: .warning) }
            }
            Text("\(part.dabsSinceInstall(currentDabCount: dabs)) dabs since installed · \(part.dabsSinceCleaning(currentDabCount: dabs)) since cleaned"
                 + (part.replaceAfterDabs.map { " · replace after \($0)" } ?? ""))
                .font(theme.type.caption).foregroundStyle(p.textSecondary)
            actions {
                TButton("Cleaned", systemImage: "drop", kind: .chip) {
                    care.log(.cleaned, partID: part.id)
                    onNotice(CareNotice(text: "Logged: \(part.label) cleaned.", tone: .success))
                }
                TButton("Replaced", systemImage: "arrow.triangle.2.circlepath", kind: .chip) {
                    care.log(.partReplaced, partID: part.id)
                    onNotice(CareNotice(text: "Logged: \(part.label) replaced.", tone: .success))
                }
                if !ax { Spacer() }
                Button(role: .destructive) {
                    onNotice(CareFeedback.removePart(part, care: care))
                } label: {
                    HStack(spacing: Space.xs) {
                        if theme.surface == .plate { Image(systemName: "exclamationmark.triangle.fill") }
                        Image(systemName: "trash")
                    }
                    .font(theme.type.caption)
                    .foregroundStyle(p.danger)
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(TTapStyle())
                .accessibilityLabel("Stop tracking \(part.label)")
            }
        }
        .padding(.vertical, Space.xs)
    }
}

struct LogRow: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var entry: MaintenanceLogEntry
    var partName: String?
    var onNotice: (CareNotice) -> Void = { _ in }

    var body: some View {
        let p = theme.palette
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(entry.action.displayName + (partName.map { " · \($0)" } ?? ""))
                    .font(theme.type.body).foregroundStyle(p.textPrimary)
                Text(M8Format.date(entry.date) + " · after \(entry.dabCount) dabs" + (entry.note.isEmpty ? "" : " · \(entry.note)"))
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
            }
            Spacer()
            Button {
                onNotice(CareFeedback.removeLogEntry(entry, partName: partName, care: M8Hub.care(model)))
            } label: {
                Image(systemName: "xmark.circle").foregroundStyle(p.textSecondary).frame(width: 44, height: 44)
            }
            .buttonStyle(TTapStyle())
            .accessibilityLabel("Delete entry")
        }
    }
}

struct AddPartForm: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var done: () -> Void
    @State private var kind: CarePartKind = .chamber
    @State private var label = ""
    @State private var replaceOn = false
    @State private var replaceAfter = 300

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: Space.m) {
            Picker("Part", selection: $kind) {
                ForEach(CarePartKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .font(theme.type.body).pickerStyle(.menu)
            .tint(p.accentText)
            TextField("Label (optional)", text: $label)
                .font(theme.type.body)
                .padding(.horizontal, Space.m).frame(minHeight: 44).themedSurface(.control).foregroundStyle(p.textPrimary)
            TToggle("Suggest replacing after a dab count", isOn: $replaceOn)
            if replaceOn {
                TStepper("Suggest after", value: $replaceAfter, in: 10...5000, step: 10) { "\($0) dabs" }
                SettingsNote("Your own number. Terpy doesn't invent part lifetimes.")
            }
            TButton("Add", systemImage: "plus", kind: .primary, fullWidth: true) {
                M8Hub.care(model).addPart(kind: kind, label: label, replaceAfterDabs: replaceOn ? replaceAfter : nil)
                done()
            }
        }
    }
}

struct AddLogForm: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var done: () -> Void
    @State private var action: MaintenanceAction = .cleaned
    @State private var partID: String = ""
    @State private var note = ""
    @State private var date = Date()

    var body: some View {
        let p = theme.palette
        let care = M8Hub.care(model)
        VStack(alignment: .leading, spacing: Space.m) {
            Picker("What", selection: $action) {
                ForEach(MaintenanceAction.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .font(theme.type.body).pickerStyle(.menu).tint(p.accentText)
            Picker("Part", selection: $partID) {
                Text("Device in general").tag("")
                ForEach(care.state.parts) { Text($0.label).tag($0.id) }
            }
            .font(theme.type.body).pickerStyle(.menu).tint(p.accentText)
            DatePicker("When", selection: $date, in: ...Date()).foregroundStyle(p.textPrimary)
            TextField("Note (optional)", text: $note)
                .font(theme.type.body)
                .padding(.horizontal, Space.m).frame(minHeight: 44).themedSurface(.control).foregroundStyle(p.textPrimary)
            TButton("Save", systemImage: "checkmark", kind: .primary, fullWidth: true) {
                care.log(action, partID: partID.isEmpty ? nil : partID, note: note, date: date)
                done()
            }
        }
    }
}

// MARK: - Battery care

struct BatteryCareCard: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    private struct Sample: Identifiable {
        var id: Date { date }
        var date: Date
        var pct: Double
    }

    var body: some View {
        let p = theme.palette
        let care = M8Hub.care(model)
        let dev = model.device
        let history = care.state.battery
        let samples = history.samples(since: Date().addingTimeInterval(-7 * 86_400)).map { Sample(date: $0.date, pct: $0.percent) }
        let limit = M8Hub.settings(model).lastReadout?.chargeLimitPercent.flatMap { try? ChargeLimitSetting(percent: $0) }
        TSectionLabel(text: "Battery care")
        TCard {
            if dev.isConnected {
                SettingsValueRow("Now", "\(Int((dev.battery * 100).rounded())) %" + (dev.isCharging ? " · charging" : ""))
            }
            if samples.count >= 2 {
                Chart(samples) { s in
                    LineMark(x: .value("Time", s.date), y: .value("%", s.pct))
                        .foregroundStyle(p.success)
                }
                .chartYScale(domain: 0...100)
                .frame(height: 120)
                .accessibilityLabel("Battery level, last 7 days")
            } else {
                SettingsNote("Terpy records the battery level while connected; a week's history shows here.")
            }
            let week = Date().addingTimeInterval(-7 * 86_400)
            SettingsValueRow("Charged this week", "\(Int(history.chargedPercent(since: week).rounded())) %")
            ForEach(BatteryCareTips.tips(chargeLimit: limit, history: history, now: Date()), id: \.self) { SettingsNote($0) }
        }
    }
}

// MARK: - Troubleshooting

/// Plain help plus links to Puffco's own support pages (found 2026-11-11 on Puffco's help center,
/// puffco.zendesk.com; not opened on the device yet). Terpy doesn't write its own care
/// instructions beyond the swab timing.
struct TroubleshootingCard: View {
    @Environment(\.theme) private var theme

    static let officialLinks: [(title: String, url: String)] = [
        ("How to clean the Proxy (Puffco)", "https://puffco.zendesk.com/hc/en-us/articles/6771963837211-How-do-I-clean-my-Puffco-Proxy"),
        ("Proxy user manual (Puffco)", "https://puffco.zendesk.com/hc/en-us/articles/45365028321307-Proxy-User-Manual"),
        ("Proxy quick start guide (Puffco)", "https://puffco.zendesk.com/hc/en-us/articles/45365095264667-Proxy-Quick-Start-Guide"),
        ("Puffco help center", "https://puffco.zendesk.com/hc/en-us"),
    ]

    var body: some View {
        let p = theme.palette
        TSectionLabel(text: "Troubleshooting")
        TCard {
            help("Terpy won't connect",
                 "Wake the device (press the button). Force-quit the official Puffco app, which can hold the link. Then open Settings and tap Reconnect in the Device card.")
            help("Pairing fails or keeps dropping",
                 "In iOS Settings → Bluetooth, forget the Puffco. Then in Terpy, open Settings and use Forget this device in the Device card, and claim the device again. As a last step, Device settings → Forget all pairings clears the device's own list.")
            help("Unlock key missing",
                 "This copy of Terpy was built without the device unlock key, so only Demo mode works. Install a build that includes the key to control your Puffco.")
            help("What the lights mean",
                 "Light patterns differ by model and firmware. Check the Proxy manual linked below rather than guessing.")
            help("A fault in the log",
                 "Open Settings, then Device settings, then Fault log: it lists recent faults with suggested next steps. If one keeps repeating, contact Puffco support.")
            Text("Official Puffco support").font(theme.type.headline).foregroundStyle(p.textPrimary).padding(.top, Space.xs)
            ForEach(Self.officialLinks, id: \.url) { link in
                if let url = URL(string: link.url) {
                    Link(destination: url) {
                        Label(link.title, systemImage: "arrow.up.right.square")
                            .font(theme.type.body).foregroundStyle(p.accentText)
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
            }
            SettingsNote("Links open Puffco's site in Safari. Terpy is not affiliated with Puffco.")
        }
    }

    private func help(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(theme.type.body.weight(.semibold)).foregroundStyle(theme.palette.textPrimary)
            Text(body).font(theme.type.callout).foregroundStyle(theme.palette.textSecondary)
        }
        .padding(.vertical, Space.xs)
    }
}

// MARK: - Result notes with Undo

/// What a care action did, shown in the card of the control that did it (v2 R1 B3).
struct CareNotice: Identifiable {
    let id = UUID()
    var text: String
    var tone: TNoteTone = .info
    var undo: CareUndo?
}

/// A snapshot taken just before a removal. Undo restores it only while nothing else in the care data
/// has changed since, so it can never overwrite a newer entry.
struct CareUndo {
    var before: CareState
    var breaks: [ToleranceBreak]
    var after: CareState
}

@MainActor
enum CareFeedback {
    static func removePart(_ part: TrackedPart, care: CareStore) -> CareNotice {
        let before = care.state
        let breaks = care.breaks
        care.removePart(id: part.id)
        return CareNotice(text: "Stopped tracking \(part.label).", tone: .info,
                          undo: CareUndo(before: before, breaks: breaks, after: care.state))
    }

    static func removeLogEntry(_ entry: MaintenanceLogEntry, partName: String?, care: CareStore) -> CareNotice {
        let before = care.state
        let breaks = care.breaks
        care.deleteLogEntry(id: entry.id)
        return CareNotice(text: "Removed from the log: \(entry.action.displayName)" + (partName.map { " · \($0)" } ?? "") + ".",
                          tone: .info, undo: CareUndo(before: before, breaks: breaks, after: care.state))
    }
}

/// Shows a `CareNotice` inline with an Undo button when it has one; clears itself after a while.
struct CareNoticeView: View {
    @Environment(AppModel.self) private var model
    @Binding var notice: CareNotice?

    var body: some View {
        if let n = notice {
            VStack(alignment: .leading, spacing: Space.s) {
                TNote(n.text, tone: n.tone) { notice = nil }
                if let undo = n.undo {
                    TButton("Undo", systemImage: "arrow.uturn.backward", fullWidth: true) { apply(undo) }
                }
            }
            .task(id: n.id) {
                try? await Task.sleep(for: .seconds(n.undo == nil ? 6 : 12))
                if notice?.id == n.id { notice = nil }
            }
        }
    }

    private func apply(_ undo: CareUndo) {
        let care = M8Hub.care(model)
        if care.state == undo.after {
            care.replaceAll(care: undo.before, breaks: undo.breaks)
            notice = CareNotice(text: "Put back.", tone: .success)
        } else {
            notice = CareNotice(text: "Can't undo: your care data changed since. Add it again by hand.", tone: .warning)
        }
    }
}
