import Foundation
import UserNotifications

/// "Signing expires in N days" (§4, Settings) and a local notification 24 h before the free-account
/// signature runs out, read from this install's `embedded.mobileprovision`.
///
/// Notification permission: if the owner hasn't been asked yet, Terpy asks for *provisional*
/// delivery (no prompt; the reminder lands quietly in Notification Center). M4's Ready/Done
/// notifications may ask for full permission later, which upgrades this too.
@MainActor
struct SigningExpiry {
    nonisolated static let notificationID = "terpy.signing-expiry"

    let profile: ProvisioningProfile?

    init(bundle: Bundle = .main) {
        profile = ProvisioningProfile.load(bundle: bundle)
    }

    var expirationDate: Date? { profile?.expirationDate }

    /// Settings → About row text.
    func summary(now: Date = Date()) -> String {
        guard let date = profile?.expirationDate, let days = profile?.daysLeft(now: now) else {
            return "Unknown (no provisioning profile)"
        }
        if date <= now { return "Expired — re-sign Terpy in Sideloadly or SideStore" }
        if days == 0 {
            let hours = max(1, Int(date.timeIntervalSince(now) / 3600))
            return "Expires in \(hours) h — refresh soon"
        }
        return "Expires in \(days) day\(days == 1 ? "" : "s") (\(date.formatted(date: .abbreviated, time: .shortened)))"
    }

    var isUrgent: Bool { (profile?.daysLeft() ?? 99) < 1 }

    /// Replaces any earlier reminder (a re-sign moves the date). Safe to call on every launch.
    func scheduleReminder() {
        guard let date = profile?.expirationDate else { return }
        Task.detached { await Self.schedule(expiry: date) }
    }

    nonisolated private static func schedule(expiry: Date) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [notificationID])
        let fireAt = expiry.addingTimeInterval(-24 * 3600)
        let interval = fireAt.timeIntervalSinceNow
        guard interval > 60 else { return }   // already inside the last day: Settings shows it instead

        var settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .provisional])
            settings = await center.notificationSettings()
        }
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: break
        default: return
        }

        let content = UNMutableNotificationContent()
        content.title = "Terpy's signature expires tomorrow"
        content.body = "Refresh Terpy in SideStore (or reinstall with Sideloadly) to keep it opening. Your data stays."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: notificationID, content: content, trigger: trigger))
    }
}
