import SwiftUI
import TerpyKit
import UIKit
import UniformTypeIdentifiers
import UserNotifications

// MARK: - Notifications

/// Settings → Notifications (§7.10): each kind toggled on its own.
struct NotificationSettingsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var status: UNAuthorizationStatus?

    var body: some View {
        let s = M8Hub.settings(model)
        TScreen(id: "settings.notifications", title: "Notifications", showsNavBar: true) {
            if status == .denied {
                TCard {
                    SettingsNote("Notifications are off for Terpy in iOS Settings, so none of these will show.", tone: .danger)
                    TButton("Open iOS Settings", systemImage: "gear", fullWidth: true) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            } else if status == .notDetermined {
                TCard {
                    SettingsNote("Terpy hasn't asked yet. It asks the first time you hold Start, or now:")
                    TButton("Allow notifications", systemImage: "bell", kind: .primary, fullWidth: true) {
                        Task {
                            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                            await refresh()
                        }
                    }
                }
            }
            TSectionLabel(text: "Heat")
            TCard {
                TToggle("Ready (preheat done)", isOn: Binding(get: { s.notifyReady }, set: { s.notifyReady = $0 }))
                TToggle("Cycle done", isOn: Binding(get: { s.notifyCycleDone }, set: { s.notifyCycleDone = $0 }))
                SettingsValueRow("Heater stopped (safety)", "Always on")
                SettingsNote("Heat notices only show while Terpy is in the background.")
            }
            TSectionLabel(text: "Battery")
            TCard {
                TToggle("Battery low", isOn: Binding(get: { s.notifyBatteryLow }, set: { s.notifyBatteryLow = $0 }))
                TToggle("Charging done", isOn: Binding(get: { s.notifyChargingDone }, set: { s.notifyChargingDone = $0 }))
                SettingsNote("Uses the device's low-battery level and charge limit when it reports them (else 15 % / 100 %). Needs Terpy connected.")
            }
            TSectionLabel(text: "Reminders")
            TCard {
                TToggle("Cleaning due", isOn: Binding(get: { s.notifyCleaningDue }, set: { s.notifyCleaningDue = $0 }))
                TToggle("Signing expiry", isOn: Binding(get: { s.notifySigningExpiry }, set: { s.notifySigningExpiry = $0 }))
                TToggle("Daily challenge (10:00)", isOn: Binding(get: { s.notifyDailyChallenge }, set: { s.notifyDailyChallenge = $0 }))
            }
        }
        .task { await refresh() }
    }

    private func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

// MARK: - Data & privacy

/// Settings → Data & privacy (§7.10): backup now, auto-backup to a Files folder, restore with a
/// preview, export, reset app data (typed confirmation).
struct DataPrivacyView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var share: SharedFile?
    @State private var showImporter = false
    @State private var importKind: ImportKind = .backup

    enum ImportKind { case folder, backup }
    @State private var restoreMode: RestoreMode = .merge
    @State private var resetTyped = ""
    @State private var confirmRestore = false

    var body: some View {
        let p = theme.palette
        let b = M8Hub.backup(model)
        let settings = M8Hub.settings(model)
        TScreen(id: "settings.data", title: "Data & privacy", subtitle: "Everything stays on this phone", showsNavBar: true) {
            if let s = b.status { SettingsNote(s, tone: .success) }
            if let e = b.errorText { SettingsNote(e, tone: .danger) }
            if b.restartNeeded {
                SettingsNote("Restart Terpy (swipe it away once and reopen) so 1v1 and Lighting load the restored data.")
            }

            TCard {
                Text("Terpy keeps your history, settings and care log on this iPhone only. No accounts, no analytics, nothing uploaded. A backup is a file you keep in Files (or anywhere you share it).")
                    .font(theme.type.callout).foregroundStyle(p.textPrimary)
            }

            TSectionLabel(text: "Backup")
            TCard {
                TButton("Back up now", systemImage: "square.and.arrow.up", kind: .primary, fullWidth: true) {
                    Task { if let url = await b.backupFileForSharing() { share = SharedFile(url: url) } }
                }
                if model.demoMode { SettingsNote("Demo mode is on: this backup holds Demo sessions, not your real history.") }
                Text("Auto-backup").font(theme.type.body).foregroundStyle(p.textPrimary)
                TSegmented(TerpySettingsSnapshot.AutoBackup.allCases,
                           selection: Binding(get: { settings.autoBackup }, set: { settings.autoBackup = $0 })) { $0.rawValue.capitalized }
                SettingsValueRow("Folder", b.folderName ?? "Not chosen")
                HStack {
                    TButton(b.folderName == nil ? "Choose folder" : "Change folder", systemImage: "folder") { importKind = .folder; showImporter = true }
                    if b.folderName != nil {
                        TButton("Back up to folder", systemImage: "arrow.down.doc") { Task { await b.writeToFolder() } }
                    }
                }
                SettingsValueRow("Last backup", b.lastBackupAt.map(M8Format.date) ?? "Never")
                SettingsNote("Runs when Terpy opens and a backup is due (daily or weekly). Files are named by day, so one per day is kept and older days stay until you delete them.")
            }

            TSectionLabel(text: "Restore")
            TCard {
                TButton("Choose a backup file…", systemImage: "doc.badge.arrow.up", fullWidth: true) { importKind = .backup; showImporter = true }
                if let reason = b.restoreBlockedReason { SettingsNote(reason) }
                if let pending = b.pending {
                    SettingsValueRow("File", b.pendingSource ?? "backup")
                    SettingsValueRow("Made", M8Format.date(pending.createdAt) + " · v\(pending.appVersion)")
                    TSegmented(RestoreMode.allCases, selection: $restoreMode) { $0 == .merge ? "Merge" : "Replace" }
                    SettingsNote(restoreMode == .merge
                                 ? "Adds what the backup has; the backup wins on a clash; nothing is removed."
                                 : "This phone ends up matching the backup. Original-slot backups are always kept.")
                    if let preview = b.previews[restoreMode] {
                        if preview.hasChanges {
                            ForEach(preview.lines, id: \.self) { line in
                                Text("• " + line).font(theme.type.caption).foregroundStyle(p.textPrimary)
                            }
                        } else {
                            SettingsNote("Nothing would change.")
                        }
                    }
                    HStack {
                        TButton("Cancel") { b.cancelRestore() }
                        TButton("Restore", systemImage: "arrow.uturn.backward", kind: .primary) { confirmRestore = true }
                    }
                    .disabled(b.busy || b.restoreBlockedReason != nil)
                }
            }

            TSectionLabel(text: "Export")
            TCard {
                ForEach(StatsStore.ExportKind.allCases) { kind in
                    TButton(kind.label, systemImage: "tablecells", fullWidth: true) {
                        if let url = M8Hub.stats(model).exportFile(kind) { share = SharedFile(url: url) }
                    }
                }
            }

            TSectionLabel(text: "Reset")
            TCard {
                Text("Deletes session history, care log, settings, 1v1 progress and lighting presets. Keeps your claimed device and its original-slot backups. Back up first if you might want it back.")
                    .font(theme.type.callout).foregroundStyle(p.textPrimary)
                TextField("Type \(AppBackupStore.resetWord) to confirm", text: $resetTyped)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .padding(Space.m)
                    .themedSurface(.control)
                TButton("Reset app data", systemImage: "trash", kind: .destructive, fullWidth: true) {
                    let typed = resetTyped
                    Task { await b.resetAppData(typed: typed); resetTyped = "" }
                }
                .disabled(resetTyped.trimmingCharacters(in: .whitespaces) != AppBackupStore.resetWord || b.busy)
            }
        }
        .shareFile($share)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: importKind == .folder ? [.folder] : [.json]) { result in
            guard case .success(let url) = result else { return }
            if importKind == .folder { b.setFolder(url) } else { Task { await b.loadForRestore(url) } }
        }
        .confirmationDialog("Restore this backup?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button(restoreMode == .merge ? "Merge" : "Replace", role: restoreMode == .replace ? .destructive : nil) {
                let mode = restoreMode
                Task { await b.confirmRestore(mode: mode) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Device settings in the backup aren't written to the device.")
        }
    }
}

// MARK: - About

/// Settings → About (§7.10): version and build, signing expiry, font licenses, disclaimers.
struct AboutView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let p = theme.palette
        TScreen(id: "settings.about", title: "About Terpy", showsNavBar: true) {
            TCard {
                SettingsValueRow("Version", SettingsView.version)
                SettingsValueRow("TerpyKit", TerpyKit.version)
                SettingsValueRow("Signing", BackgroundServices.shared?.signing.summary() ?? SigningExpiry().summary())
                SettingsNote("Free sideload signatures last 7 days. Refresh in SideStore or reinstall with Sideloadly; your data stays.")
            }
            TCard {
                SettingsLinkRow(title: "Font licenses", detail: "SIL Open Font License 1.1", systemImage: "textformat") { LicensesView() }
                SettingsLinkRow(title: "Bot photo credits", detail: "Wikimedia Commons, CC BY / BY-SA", systemImage: "photo") { BotPhotoCreditsView() }
            }
            TSectionLabel(text: "Disclaimers")
            TCard {
                Text("Terpy is an unofficial personal tool. It is not made by, affiliated with or endorsed by Puffco. Puffco and Proxy are their trademarks; Terpy uses no Puffco logos or artwork.")
                    .font(theme.type.callout).foregroundStyle(p.textPrimary)
                Text("1v1 bots are parody characters with original lines. They aren't the real people and don't speak for them.")
                    .font(theme.type.callout).foregroundStyle(p.textPrimary)
                Text("Terpy never flashes firmware, never factory-resets or tunes the heater, and never starts heat without your direct action. It talks only to the device you claimed.")
                    .font(theme.type.callout).foregroundStyle(p.textPrimary)
                Text("For adults 21+, where legal. Your data stays on this phone.")
                    .font(theme.type.callout).foregroundStyle(p.textPrimary)
            }
        }
    }
}
