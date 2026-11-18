import Foundation

/// A local-notification request, framework-free. The app maps it to `UNNotificationRequest`
/// (`.at` → `UNCalendarNotificationTrigger` from the date's components; `.now` → nil trigger).
public struct LocalNotificationRequest: Sendable, Equatable, Codable {
    public enum Trigger: Sendable, Equatable, Codable {
        case now
        case at(Date)
    }

    /// Stable per purpose, so rescheduling replaces the pending request instead of stacking.
    public var identifier: String
    public var title: String
    public var body: String
    public var trigger: Trigger
    public var category: String
    public var threadIdentifier: String
    /// The due episode an immediate (`.now`) reminder belongs to: the same item and the same
    /// baseline. A new episode starts only when the item is logged (N1 B2).
    public var episode: String?

    public init(identifier: String, title: String, body: String, trigger: Trigger, category: String,
                threadIdentifier: String = "care", episode: String? = nil) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.trigger = trigger
        self.category = category
        self.threadIdentifier = threadIdentifier
        self.episode = episode
    }
}

/// Which reminder kinds the owner has switched on (§7.10 Notifications; each toggled on its own).
public struct ReminderPreferences: Codable, Sendable, Equatable {
    public var cleaningDue: Bool
    public var partReplacement: Bool
    public var signingExpiry: Bool
    /// Local hour (0–23) for date-based reminders.
    public var deliveryHour: Int
    /// Days before signing expiry to warn.
    public var signingLeadDays: Int

    public init(cleaningDue: Bool = true, partReplacement: Bool = true, signingExpiry: Bool = true,
                deliveryHour: Int = 10, signingLeadDays: Int = 2) {
        self.cleaningDue = cleaningDue
        self.partReplacement = partReplacement
        self.signingExpiry = signingExpiry
        self.deliveryHour = Swift.min(23, Swift.max(0, deliveryHour))
        self.signingLeadDays = Swift.min(6, Swift.max(0, signingLeadDays))
    }
}

/// Pure reminder planning: given Care state and what is known now, the full set of pending
/// requests the app should have. The app removes every pending `ReminderScheduler.identifiers`
/// request and adds these; re-run after every session, maintenance entry or settings change.
public enum ReminderScheduler {
    public static let cleaningID = "terpy.care.cleaning"
    public static let signingID = "terpy.signing.expiry"
    public static func partID(_ id: String) -> String { "terpy.care.part.\(id)" }

    public struct Input: Sendable, Equatable {
        public var now: Date
        public var calendar: Calendar
        public var care: CareState
        /// Lifetime counted dabs (Terpy's count, quality-gated).
        public var dabCount: Int
        /// Recent average counted dabs per day, to project when a dab-count rule falls due.
        /// nil/0 = don't project (the dab rule then fires only when reached, at the next re-plan).
        public var dabsPerDay: Double?
        public var firstUseAt: Date?
        /// When the sideloaded build's signing expires (7 days for a free Apple ID).
        public var signingExpiresAt: Date?
        public var preferences: ReminderPreferences
        /// Episode → when its reminder fires or fired (persisted by the app). An episode whose time
        /// has passed was already notified — by an immediate request or by iOS delivering a dated
        /// one — so its `.now` reminder is not planned again: one notification per due item, not
        /// one per app open (N1 B2).
        public var delivered: [String: Date]

        public init(now: Date, calendar: Calendar, care: CareState, dabCount: Int, dabsPerDay: Double? = nil,
                    firstUseAt: Date? = nil, signingExpiresAt: Date? = nil, preferences: ReminderPreferences = ReminderPreferences(),
                    delivered: [String: Date] = [:]) {
            self.delivered = delivered
            self.now = now
            self.calendar = calendar
            self.care = care
            self.dabCount = dabCount
            self.dabsPerDay = dabsPerDay
            self.firstUseAt = firstUseAt
            self.signingExpiresAt = signingExpiresAt
            self.preferences = preferences
        }
    }

    public static func plan(_ input: Input) -> [LocalNotificationRequest] {
        var out: [LocalNotificationRequest] = []
        if input.preferences.cleaningDue, let r = cleaning(input) { out.append(r) }
        if input.preferences.partReplacement { out.append(contentsOf: parts(input)) }
        if input.preferences.signingExpiry, let r = signing(input) { out.append(r) }
        return out.filter { r in
            guard r.trigger == .now, let e = r.episode, let at = input.delivered[e] else { return true }
            return at > input.now
        }
    }

    /// The map to persist after scheduling `plan`: past entries of current episodes, plus every
    /// planned request's fire time. Logging the item changes its episode, which drops the old key;
    /// a future time that is no longer planned (its request was removed) is dropped too.
    public static func delivered(after plan: [LocalNotificationRequest], input: Input) -> [String: Date] {
        let current = currentEpisodes(input)
        var out = input.delivered.filter { current.contains($0.key) && $0.value <= input.now }
        for r in plan {
            guard let e = r.episode else { continue }
            switch r.trigger {
            case .now: out[e] = input.now
            case .at(let d): out[e] = d
            }
        }
        return out
    }

    static func currentEpisodes(_ input: Input) -> Set<String> {
        Set([cleaningEpisode(input)] + input.care.parts.map(partEpisode))
    }

    static func cleaningEpisode(_ input: Input) -> String {
        let since = input.care.cleaningBaseline?.lastCleanedAt ?? input.firstUseAt
        return "cleaning@" + (since.map { String(Int($0.timeIntervalSinceReferenceDate)) } ?? "never")
    }

    static func partEpisode(_ p: TrackedPart) -> String {
        "part.\(p.id)@\(Int(p.installedAt.timeIntervalSinceReferenceDate))"
    }

    static func cleaning(_ input: Input) -> LocalNotificationRequest? {
        guard let status = input.care.reminderStatus(now: input.now, dabCount: input.dabCount,
                                                     calendar: input.calendar, firstUseAt: input.firstUseAt) else { return nil }
        let title = "Time to clean"
        if status.isDue {
            return LocalNotificationRequest(identifier: cleaningID, title: title,
                                            body: dueBody(status), trigger: .now, category: "cleaningDue",
                                            episode: cleaningEpisode(input))
        }
        var candidates: [Date] = []
        if let d = status.dueDateByDays {
            candidates.append(CareCalendar.at(hour: input.preferences.deliveryHour, onDayOf: d, calendar: input.calendar))
        }
        if let left = status.dabsRemaining, let pace = input.dabsPerDay, pace.isFinite, pace > 0 {
            let days = Int((Double(left) / pace).rounded(.up))
            let day = CareCalendar.addingDays(Swift.max(0, days), to: input.now, calendar: input.calendar)
            candidates.append(CareCalendar.at(hour: input.preferences.deliveryHour, onDayOf: day, calendar: input.calendar))
        }
        guard var when = candidates.min() else { return nil }
        if when <= input.now {
            // Today's delivery hour has passed: next day at the delivery hour.
            when = CareCalendar.at(hour: input.preferences.deliveryHour,
                                   onDayOf: CareCalendar.addingDays(1, to: input.now, calendar: input.calendar),
                                   calendar: input.calendar)
        }
        return LocalNotificationRequest(identifier: cleaningID, title: title,
                                        body: "Your cleaning reminder is due. A quick Warm Q-tip keeps flavor clean.",
                                        trigger: .at(when), category: "cleaningDue", episode: cleaningEpisode(input))
    }

    static func dueBody(_ s: CleaningReminderStatus) -> String {
        var parts: [String] = []
        if s.dueBecause.contains(.dabCount) { parts.append("\(s.dabsSinceCleaning) dabs") }
        if s.dueBecause.contains(.days) { parts.append("\(s.daysSinceCleaning) days") }
        return "It's been \(parts.joined(separator: " and ")) since the last clean."
    }

    static func parts(_ input: Input) -> [LocalNotificationRequest] {
        input.care.parts
            .filter { $0.isReplacementSuggested(currentDabCount: input.dabCount) }
            .sorted { $0.id < $1.id }
            .map { p in
                LocalNotificationRequest(identifier: partID(p.id), title: "\(p.label) check",
                                         body: "\(p.label) has \(p.dabsSinceInstall(currentDabCount: input.dabCount)) dabs on it — your replacement reminder.",
                                         trigger: .now, category: "partReplacement", episode: partEpisode(p))
            }
    }

    static func signing(_ input: Input) -> LocalNotificationRequest? {
        guard let exp = input.signingExpiresAt, exp > input.now else { return nil }
        let warnDay = CareCalendar.addingDays(-input.preferences.signingLeadDays, to: exp, calendar: input.calendar)
        var when = CareCalendar.at(hour: input.preferences.deliveryHour, onDayOf: warnDay, calendar: input.calendar)
        if when >= exp { when = exp.addingTimeInterval(-3600) }
        let trigger: LocalNotificationRequest.Trigger = when <= input.now ? .now : .at(when)
        return LocalNotificationRequest(identifier: signingID, title: "Terpy needs re-signing soon",
                                        body: "This build stops opening when its signing expires. Re-sideload to keep using it.",
                                        trigger: trigger, category: "signingExpiry", threadIdentifier: "system")
    }

    /// Every identifier this scheduler may have used, for cleanup.
    public static func identifiers(care: CareState) -> [String] {
        [cleaningID, signingID] + care.parts.map { partID($0.id) }
    }
}
