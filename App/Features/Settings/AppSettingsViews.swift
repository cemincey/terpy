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
///
/// v2 R1 B3: every result (done / failed / restart needed) appears inside the card of the control that
/// caused it, not at the top of the page, and buttons that await show "Working…".
struct DataPrivacyView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var share: SharedFile?
    @State private var showImporter = false
    @State private var importKind: ImportKind = .backup

    enum ImportKind { case folder, backup }
    /// The card whose control was used last; the shared store's status / error shows only there.
    private enum Part { case backup, restore, export, reset }
    @State private var restoreMode: RestoreMode = .merge
    @State private var resetTyped = ""
    @State private var confirmRestore = false
    @State private var lastPart: Part?
    @State private var makingBackup = false
    @State private var exportText: String?
    @State private var exportFailed = false

    var body: some View {
        let b = M8Hub.backup(model)
        TScreen(id: "settings.data", title: "Data & privacy", subtitle: "Everything stays on this phone", showsNavBar: true) {
            TCard {
                Text("Terpy keeps your history, settings and care log on this iPhone only. No accounts, no analytics, nothing uploaded. A backup is a file you keep in Files (or anywhere you share it).")
                    .font(theme.type.callout).foregroundStyle(theme.palette.textPrimary)
            }

            TSectionLabel(text: "Backup")
            backupCard(b)

            TSectionLabel(text: "Restore")
            restoreCard(b)

            TSectionLabel(text: "Export")
            exportCard

            TSectionLabel(text: "Reset")
            resetCard(b)
        }
        .shareFile($share)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: importKind == .folder ? [.folder] : [.json]) { result in
            guard case .success(let url) = result else { return }
            if importKind == .folder { b.setFolder(url) } else { Task { await b.loadForRestore(url) } }
        }
        .confirmationDialog("Restore this backup?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button(restoreMode == .merge ? "Merge" : "Replace", role: restoreMode == .replace ? .destructive : nil) {
                let mode = restoreMode
                lastPart = .restore
                Task { await b.confirmRestore(mode: mode) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Device settings in the backup aren't written to the device.")
        }
    }

    // MARK: Cards

    private func backupCard(_ b: AppBackupStore) -> some View {
        let settings = M8Hub.settings(model)
        let working = makingBackup || b.busy
        return TCard {
            TButton(makingBackup ? "Working…" : "Back up now", systemImage: "square.and.arrow.up", kind: .primary, fullWidth: true) {
                lastPart = .backup
                b.status = nil
                b.errorText = nil
                makingBackup = true
                Task {
                    let url = await b.backupFileForSharing()
                    makingBackup = false
                    if let url {
                        b.status = "Backup file ready. Pick where to keep it in the share sheet."
                        share = SharedFile(url: url)
                    }
                }
            }
            .disabled(working)
            if model.demoMode { SettingsNote("Demo mode is on: this backup holds Demo sessions, not your real history.") }
            Text("Auto-backup").font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
            TSegmented(TerpySettingsSnapshot.AutoBackup.allCases, selection: Binding(get: { settings.autoBackup }, set: { settings.autoBackup = $0 }),
                       groupLabel: "Auto-backup") { $0.rawValue.capitalized }
            SettingsValueRow("Folder", b.folderName ?? "Not chosen")
            AdaptiveRow {
                TButton(b.folderName == nil ? "Choose folder" : "Change folder", systemImage: "folder", fullWidth: true) {
                    lastPart = .backup
                    importKind = .folder
                    showImporter = true
                }
                .disabled(working)
                if b.folderName != nil {
                    TButton(b.busy ? "Working…" : "Back up to folder", systemImage: "arrow.down.doc", fullWidth: true) {
                        lastPart = .backup
                        b.status = nil
                        b.errorText = nil
                        Task { await b.writeToFolder() }
                    }
                    .disabled(working)
                }
            }
            SettingsValueRow("Last backup", b.lastBackupAt.map(M8Format.date) ?? "Never")
            SettingsNote("Runs when Terpy opens and a backup is due (daily or weekly). Files are named by day, so one per day is kept and older days stay until you delete them.")
            result(.backup, b)
        }
    }

    private func restoreCard(_ b: AppBackupStore) -> some View {
        let p = theme.palette
        return TCard {
            TButton("Choose a backup file", systemImage: "doc.badge.arrow.up", fullWidth: true) {
                lastPart = .restore
                importKind = .backup
                showImporter = true
            }
            .disabled(b.busy)
            if let reason = b.restoreBlockedReason { SettingsNote(reason) }
            if let pending = b.pending {
                SettingsValueRow("File", b.pendingSource ?? "backup")
                SettingsValueRow("Made", M8Format.date(pending.createdAt) + " · v\(pending.appVersion)")
                TSegmented(RestoreMode.allCases, selection: $restoreMode, groupLabel: "Restore mode") { $0 == .merge ? "Merge" : "Replace" }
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
                } else {
                    SettingsNote("Reading what this backup would change…")
                }
                AdaptiveRow {
                    TButton("Cancel", fullWidth: true) { b.cancelRestore() }
                        .disabled(b.busy)
                    TButton(b.busy ? "Working…" : "Restore", systemImage: "arrow.uturn.backward", kind: .primary, fullWidth: true) {
                        lastPart = .restore
                        confirmRestore = true
                    }
                    .disabled(b.busy || b.restoreBlockedReason != nil)
                }
            }
            result(.restore, b)
        }
    }

    private var exportCard: some View {
        TCard {
            ForEach(StatsStore.ExportKind.allCases) { kind in
                TButton(kind.label, systemImage: "tablecells", fullWidth: true) {
                    lastPart = .export
                    let stats = M8Hub.stats(model)
                    if let url = stats.exportFile(kind) {
                        exportFailed = false
                        exportText = "Export ready: \(url.lastPathComponent). Pick where to keep it in the share sheet."
                        share = SharedFile(url: url)
                    } else {
                        exportFailed = true
                        exportText = stats.exportError ?? "That export couldn't be made."
                    }
                }
            }
            if lastPart == .export, let exportText {
                TNote(exportText, tone: exportFailed ? .error : .success) { self.exportText = nil }
            }
        }
    }

    private func resetCard(_ b: AppBackupStore) -> some View {
        let running = model.device.phase.isRunning
        let typedOK = resetTyped.trimmingCharacters(in: .whitespaces) == AppBackupStore.resetWord
        return TCard {
            Text("Deletes session history, care log, settings, 1v1 progress and lighting presets. Keeps your claimed device and its original-slot backups. Back up first if you might want it back.")
                .font(theme.type.callout).foregroundStyle(theme.palette.textPrimary)
            TextField("Type \(AppBackupStore.resetWord) to confirm", text: $resetTyped)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(.horizontal, Space.m)
                .frame(minHeight: 44)
                .themedSurface(.control)
                .accessibilityLabel("Type \(AppBackupStore.resetWord) to confirm reset")
            TButton(b.busy ? "Working…" : "Reset app data", systemImage: "trash", kind: .destructive, fullWidth: true) {
                let typed = resetTyped
                lastPart = .reset
                b.status = nil
                b.errorText = nil
                Task { await b.resetAppData(typed: typed); resetTyped = "" }
            }
            .disabled(!typedOK || b.busy || running)
            if running { SettingsNote("Wait until the heat cycle ends to reset.") }
            result(.reset, b)
        }
    }

    /// Result / error / restart note for one card, shown only where the control was used.
    @ViewBuilder private func result(_ part: Part, _ b: AppBackupStore) -> some View {
        if lastPart == part {
            if let e = b.errorText {
                TNote(e, tone: .error) { b.errorText = nil }
            } else if let s = b.status {
                TNote(s, tone: .success) { b.status = nil }
            }
        }
        if (part == .restore || part == .reset) && b.restartNeeded {
            TNote("Restart Terpy (swipe it away once and reopen) so 1v1 and Lights load the restored data.", tone: .warning)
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
        let signing = BackgroundServices.shared?.signing ?? SigningExpiry()
        TScreen(id: "settings.about", title: "About Terpy", showsNavBar: true) {
            TCard {
                SettingsValueRow("Version", SettingsView.version)
                SettingsValueRow("TerpyKit", TerpyKit.version)
                SettingsValueRow("Signing", signing.summary())
                if signing.isUrgent {
                    // Words and an icon, not just a colour: the signature is about to lapse.
                    TNote("Terpy stops opening when the signature runs out. Refresh it in SideStore or Sideloadly today; your data stays.", tone: .warning)
                }
                SettingsNote("Free sideload signatures last 7 days. Refresh in SideStore or reinstall with Sideloadly; your data stays.")
            }
            TCard {
                SettingsLinkRow(title: "Font licenses", detail: "SIL Open Font License 1.1", systemImage: "textformat") { LicensesView() }
                SettingsLinkRow(title: "Art provenance", detail: "Public-domain engraving and original geometry", systemImage: "doc.text.image") { AlchemyArtProvenanceView() }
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
