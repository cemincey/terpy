import SwiftUI

/// Settings section for M9: signing expiry, Lock Screen (Session) activity, widget data status and
/// the background log export. Inserted into SettingsView with one line.
struct BackgroundSettingsSection: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        if let services = BackgroundServices.shared, !model.screenshotMode {
            Content(services: services)
        }
    }

    private struct Content: View {
        @Environment(\.theme) private var theme
        var services: BackgroundServices

        var body: some View {
            let p = theme.palette
            TSectionLabel(text: "Background & Lock Screen")
            TCard {
                row("Signing", services.signing.summary(), urgent: services.signing.isUrgent)
                TToggle("Show Proxy on Lock Screen", isOn: Binding(
                    get: { services.sessionActivityOn },
                    set: { services.setSessionActivity($0) }
                ), accessibilityID: "settings.sessionActivity")
                Text(services.liveActivitiesAllowed
                     ? "A Live Activity shows the connection and every heat cycle, including ones started with the device button while Terpy is in the background. iOS ends it after about 8 hours; reopen Terpy to bring it back."
                     : "Live Activities are off for Terpy. Turn them on in iOS Settings → Terpy → Live Activities.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                row("Widgets", AppGroup.isAvailable ? "Sharing data" : "App Group missing — widgets show placeholders")
                row("Cycles logged", "\(services.cyclesLogged)")
                ShareLink(item: services.log.url) {
                    HStack {
                        Text("Export background log")
                            .font(theme.type.body)
                            .foregroundStyle(p.textPrimary)
                        Spacer()
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(p.textSecondary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(TTapStyle())
                .accessibilityIdentifier("settings.backgroundLog")
                .onAppear { _ = services.exportLogURL() }   // flush so the share sheet gets the latest lines
                Text("Don't force-quit Terpy: iOS only wakes it for the device while it's in the app switcher.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
            }
        }

        private func row(_ title: String, _ value: String, urgent: Bool = false) -> some View {
            AdaptiveRow(alignment: .firstTextBaseline) {
                Text(title).font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
                Spacer(minLength: Space.m)
                HStack(spacing: Space.xs) {
                    // Urgency is a glyph plus words, never colour alone.
                    if urgent {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(theme.palette.danger)
                            .accessibilityHidden(true)
                    }
                    Text(value)
                        .font(theme.type.body)
                        .foregroundStyle(urgent ? theme.palette.danger : theme.palette.textSecondary)
                        .multilineTextAlignment(.trailing)
                }
            }
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Confirmation for "Preheat in Terpy" (Control Center control / Shortcut). Heat starts only from
/// the Start button here, a direct tap (§12.1). Inserted over the root view with one line. It is modal
/// for VoiceOver, shows why Start is unavailable before the owner taps, and sends them to the Heat tab
/// once they confirm. It never starts heat by itself.
struct PreheatConfirmOverlay: View {
    @Environment(\.theme) private var theme

    var body: some View {
        if let services = BackgroundServices.shared, services.pendingPreheat {
            Card(services: services)
                .transition(.opacity)
        }
    }

    private struct Card: View {
        @Environment(\.theme) private var theme
        var services: BackgroundServices

        var body: some View {
            ZStack {
                Color.black.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { services.cancelPreheat() }
                    .accessibilityHidden(true)
                ScrollView {
                    TCard { content }
                        .padding(theme.space.margin)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityLabel("Start heat confirmation")
        }

        @ViewBuilder private var content: some View {
            let d = services.model.device
            let p = theme.palette
            Text("Start heat?")
                .font(theme.type.title)
                .foregroundStyle(p.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if d.isConnected {
                // N1 S5: while a slot select is still being written, say so and hold Start,
                // so the card never shows one slot while the device heats another.
                Text(d.selectsPending > 0 ? "Switching \(d.deviceName) to \(d.activeProfile.name)…"
                     : "\(d.deviceName) will preheat \(d.activeProfile.name) to \(d.activeProfile.tempF)°F.")
                    .font(theme.type.body)
                    .foregroundStyle(p.textSecondary)
                ScrollView(.horizontal) {
                    HStack(spacing: Space.s) {
                        ForEach(d.profiles) { chip in
                            TButton(chip.name, kind: .chip, isSelected: chip.id == d.activeProfileID) {
                                d.selectProfile(chip.id)
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
                actions(d)
                Text("Nothing starts until you tap Start heat. If this is left open for 2 minutes it is cleared the next time Terpy comes to the front.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Terpy isn't connected to your Puffco (\(d.link.label)). Wake the device and try again.")
                    .font(theme.type.body)
                    .foregroundStyle(p.textSecondary)
                TButton("OK", kind: .secondary, fullWidth: true) { services.cancelPreheat() }
            }
        }

        /// Start (disabled with the reason shown before any tap) and a full-width Cancel.
        @ViewBuilder private func actions(_ d: DeviceStore) -> some View {
            let reason: String? = d.selectsPending > 0 ? "Switching profile. Start unlocks when it's done."
                : (d.phase.isRunning ? "A heat cycle is already running." : d.heat.startBlockReason)
            VStack(spacing: Space.s) {
                TButton("Start heat", systemImage: "flame.fill", kind: .primary, fullWidth: true) {
                    services.confirmPreheat()
                    services.model.selectedTab = .heat   // watch the cycle where it runs
                }
                .disabled(reason != nil)
                .accessibilityIdentifier("preheat.confirm")
                if let reason { DisabledReason(reason) }
                TButton("Cancel", kind: .secondary, fullWidth: true) { services.cancelPreheat() }
                    .accessibilityIdentifier("preheat.cancel")
            }
        }
    }
}
