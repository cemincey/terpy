import Foundation
import Observation
import TerpyKit
import UIKit
import UserNotifications

/// Care & maintenance (§7.10): cleaning reminders, parts tracker, maintenance log, battery
/// history, tolerance breaks, and the Warm Q-tip assist. Real data lives in `CareFile`; Demo
/// mode works on a seeded in-memory copy so virtual cycles never touch the real log.
///
/// Safety (§12.1): Warm Q-tip never starts heat. It shows instructions; the owner starts the
/// cycle (device button or the normal interlocked Hold-to-start) and Terpy prompts when to swab.
@MainActor
@Observable
final class CareStore {
    private let model: AppModel
    private var real: CareFileContents
    private var demo: CareFileContents
    private(set) var saveError: String?

    // Warm Q-tip
    private(set) var qtipCues: [WarmQtipCue] = []
    private(set) var qtipPhase: WarmQtipPlanner.Phase = .idle
    @ObservationIgnored private var planner = WarmQtipPlanner()
    @ObservationIgnored private var qtipTask: Task<Void, Never>?

    let calendar = CareCalendar.gregorian(timeZone: .current)

    init(model: AppModel) {
        self.model = model
        real = model.screenshotMode ? CareFileContents() : CareFile.load()
        demo = Self.demoSeed()
    }

    private var isDemo: Bool { model.device.isDemo || model.screenshotMode }

    private var contents: CareFileContents {
        get {
            if isDemo { return demo }
            return real
        }
        set {
            if isDemo { demo = newValue; return }
            real = newValue
            do { try CareFile.save(newValue); saveError = nil } catch {
                saveError = "Couldn't save care data: \(error.localizedDescription)"
            }
        }
    }

    var state: CareState { contents.care }
    var breaks: [ToleranceBreak] { contents.breaks }

    /// The dab counter reminders and parts count from: Terpy's counted, non-care cycles.
    var dabCount: Int { M8Hub.stats(model).countedTotal }

    /// Home's Care row (N1 U4): what is due right now, nil when nothing is.
    var dueSummary: String? {
        var items: [String] = []
        if reminderStatus?.isDue == true { items.append("Cleaning is due") }
        let parts = state.parts.filter { $0.isReplacementSuggested(currentDabCount: dabCount) }
        if parts.count == 1 { items.append("\(parts[0].label) is due for a check") }
        else if parts.count > 1 { items.append("\(parts.count) parts are due for a check") }
        return items.isEmpty ? nil : items.joined(separator: " · ")
    }

    var reminderStatus: CleaningReminderStatus? {
        state.reminderStatus(now: Date(), dabCount: dabCount, calendar: calendar, firstUseAt: firstUse)
    }

    private var firstUse: Date? { M8Hub.stats(model).records.map(\.startedAt).min() }

    // MARK: Mutations

    func setRule(everyDabs: Int?, everyDays: Int?) {
        var c = contents
        c.care.reminderRule = CleaningReminderRule(everyDabs: everyDabs, everyDays: everyDays)
        contents = c
        rescheduleReminders()
    }

    func log(_ action: MaintenanceAction, partID: String? = nil, note: String = "", date: Date = Date()) {
        // N4: the reminder's due date in force is read before this entry resets it.
        let status = reminderStatus
        var c = contents
        let entry = MaintenanceLogEntry(date: date, action: action, partID: partID, note: note, dabCount: dabCount)
        c.care.record(entry)
        contents = c
        rescheduleReminders()
        // A clean that clears a due reminder counts as on time; a dab-count reminder has no due date, so its
        // logging day is the due date. Rewards go through the care rule only (once per 7 days, never for use).
        let due: Date? = status.flatMap { $0.dueDateByDays ?? ($0.isDue ? date : nil) }
        RewardsHub.coordinator(for: model).careLogged(entry, dueDate: due)
    }

    func deleteLogEntry(id: String) {
        var c = contents
        c.care.log.removeAll { $0.id == id }
        contents = c
    }

    func addPart(kind: CarePartKind, label: String?, replaceAfterDabs: Int?) {
        var c = contents
        let name = label?.trimmingCharacters(in: .whitespaces)
        c.care.parts.append(TrackedPart(kind: kind, label: (name?.isEmpty ?? true) ? nil : name, installedAt: Date(),
                                        dabCountAtInstall: dabCount, replaceAfterDabs: replaceAfterDabs))
        contents = c
        rescheduleReminders()
    }

    func removePart(id: String) {
        // N1 B3: the part's ID is computed before it leaves the list, so its notification is cleared.
        var c = contents
        c.care.parts.removeAll { $0.id == id }
        contents = c
        rescheduleReminders(alsoClear: [ReminderScheduler.partID(id)])
    }

    func noteBattery(percent: Double, charging: Bool) {
        var c = contents
        guard c.care.battery.append(BatteryLevelSample(date: Date(), percent: percent, charging: charging)) else { return }
        contents = c
    }

    // Tolerance breaks (off by default; neutral wording — §7.9, §12.2).
    func startBreak(plannedDays: Int?) {
        var c = contents
        guard !c.breaks.contains(where: \.isOngoing) else { return }
        c.breaks.append(ToleranceBreak(startedAt: Date(), plannedDays: plannedDays))
        contents = c
    }

    func endBreak() {
        var c = contents
        guard let i = c.breaks.lastIndex(where: \.isOngoing) else { return }
        c.breaks[i].endedAt = Date()
        contents = c
    }

    // MARK: Backup / reset

    func replaceAll(care: CareState, breaks: [ToleranceBreak]) {
        contents = CareFileContents(care: care, breaks: breaks)
        rescheduleReminders()
    }

    func resetAll() {
        demo = Self.demoSeed()
        real = CareFileContents()
        CareFile.delete()
        rescheduleReminders()
    }

    // MARK: Reminders

    /// Replace pending care notifications with a fresh plan (after any care change, on foreground).
    /// The signing reminder stays M9's (`SigningExpiry`), so it's left out here.
    /// Due episodes and when each one's reminder fires or fired (N1 B2): a due item notifies once
    /// until it's logged, however often the app opens.
    private static let deliveredKey = "terpy.care.deliveredEpisodes"

    private static func loadDelivered() -> [String: Date] {
        let raw = UserDefaults.standard.dictionary(forKey: deliveredKey) as? [String: Double] ?? [:]
        return raw.mapValues { Date(timeIntervalSinceReferenceDate: $0) }
    }

    private static func saveDelivered(_ map: [String: Date]) {
        UserDefaults.standard.set(map.mapValues { $0.timeIntervalSinceReferenceDate }, forKey: deliveredKey)
    }

    func rescheduleReminders(alsoClear extraIDs: [String] = []) {
        guard !model.screenshotMode, !isDemo else { return }
        let settings = M8Hub.settings(model)
        var prefs = ReminderPreferences()
        prefs.cleaningDue = settings.notifyCleaningDue
        prefs.partReplacement = settings.notifyCleaningDue
        prefs.signingExpiry = false
        let care = state
        let input = ReminderScheduler.Input(now: Date(), calendar: calendar, care: care, dabCount: dabCount,
                                            dabsPerDay: M8Hub.stats(model).aggregator.recentDabsPerDay(now: Date()),
                                            firstUseAt: firstUse, preferences: prefs,
                                            delivered: Self.loadDelivered())
        let plan = ReminderScheduler.plan(input)
        Self.saveDelivered(ReminderScheduler.delivered(after: plan, input: input))
        let center = UNUserNotificationCenter.current()
        let clear = Array(Set(ReminderScheduler.identifiers(care: care) + extraIDs))
        center.removePendingNotificationRequests(withIdentifiers: clear)
        center.removeDeliveredNotifications(withIdentifiers: extraIDs)
        for r in plan {
            let content = UNMutableNotificationContent()
            content.title = r.title
            content.body = r.body
            content.threadIdentifier = r.threadIdentifier
            var trigger: UNNotificationTrigger?
            if case .at(let date) = r.trigger {
                let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            }
            let request = UNNotificationRequest(identifier: r.identifier, content: content, trigger: trigger)
            Task { try? await UNUserNotificationCenter.current().add(request) }
        }
    }

    // MARK: Warm Q-tip

    var qtipActive: Bool { planner.isActive }

    func beginQtip() {
        qtipTask?.cancel()
        planner = WarmQtipPlanner()
        qtipCues = planner.begin(at: Self.now())
        qtipPhase = planner.phase
        qtipTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.planner.isActive else { return }
                self.observeQtip()
            }
        }
    }

    private func observeQtip() {
        let dev = model.device
        let obs = WarmQtipObservation(time: Self.now(), state: dev.dashboard.operatingState,
                                      chamberTempF: dev.dashboard.tempC.map(Temperature.cToF))
        let cues = planner.observe(obs)
        qtipPhase = planner.phase
        guard !cues.isEmpty else { return }
        apply(cues)
    }

    func qtipSwabDone() {
        let cues = planner.swabDone()
        qtipPhase = planner.phase
        if !cues.isEmpty { log(.qtipClean, note: "Warm Q-tip assist") }
        apply(cues)
    }

    func cancelQtip() {
        apply(planner.cancel())
        qtipPhase = planner.phase
        qtipTask?.cancel()
    }

    private func apply(_ cues: [WarmQtipCue]) {
        if cues.contains(.haptic) { FeedbackCenter.send(.confirmed) }
        // Keep the instructions on screen; replace the transient cues.
        let keep = qtipCues.filter { if case .instructions = $0 { return true } else { return false } }
        qtipCues = keep + cues.filter { $0 != .haptic }
    }

    private static func now() -> Double { Date().timeIntervalSinceReferenceDate }

    // MARK: Demo

    private static func demoSeed() -> CareFileContents {
        let now = Date()
        var c = CareState(reminderRule: CleaningReminderRule(everyDabs: 20, everyDays: 7))
        c.parts = [TrackedPart(kind: .chamber, label: "Proxy chamber", installedAt: now.addingTimeInterval(-40 * 86_400),
                               dabCountAtInstall: 0, replaceAfterDabs: 400),
                   TrackedPart(kind: .glass, label: "Glass top", installedAt: now.addingTimeInterval(-40 * 86_400), dabCountAtInstall: 0)]
        c.record(MaintenanceLogEntry(date: now.addingTimeInterval(-3 * 86_400), action: .qtipClean, dabCount: 1))
        c.record(MaintenanceLogEntry(date: now.addingTimeInterval(-12 * 86_400), action: .isoSoak, partID: c.parts[1].id,
                                     note: "Glass soak", dabCount: 0))
        for h in stride(from: 72, through: 0, by: -6) {
            let pct = 40 + Double((72 - h) % 48)
            _ = c.battery.append(BatteryLevelSample(date: now.addingTimeInterval(-Double(h) * 3600), percent: pct, charging: h % 24 == 0))
        }
        return CareFileContents(care: c)
    }
}
