import SwiftUI

/// The way back from "not connected", in plain words (v2 R1 B4): Retry for a claimed device, Use Demo
/// mode, Restart Demo, and (where allowed) Connect a Puffco. Heat, Presets, the 1v1 lobby and pre-round
/// all use it, so a dead end is never just a sentence. It never starts heat.
struct OfflineActions: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    /// One line above the buttons (what the owner can't do right now).
    var message: String?
    /// Offer "Connect a Puffco" (the claim flow) when no device is claimed yet. Off inside a match.
    var allowClaim = true

    var body: some View {
        let dev = model.device
        let p = theme.palette
        VStack(alignment: .leading, spacing: Space.m) {
            if let message {
                Text(message)
                    .font(theme.type.callout)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if case .device(_) = dev.source {
                Text(dev.link.detail ?? "Wake your \(dev.deviceName) with a button press; Terpy connects when it's in range.")
                    .font(theme.type.caption)
                    .foregroundStyle(p.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if dev.link != .keyMissing {
                    TButton("Retry connection", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
                        .accessibilityIdentifier("offline.retry")
                }
            } else if allowClaim, !model.demoMode, model.connections.primary == nil {
                TButton("Connect a Puffco", systemImage: "antenna.radiowaves.left.and.right", kind: .primary,
                        fullWidth: true, navigates: true) { OnboardingEntry.claim(model) }
                    .accessibilityIdentifier("offline.connect")
            }
            if !model.demoMode {
                TButton("Try Demo mode", systemImage: "play.circle", fullWidth: true) { model.setDemoMode(true) }
                    .accessibilityIdentifier("offline.demo")
            } else if dev.link.detail != nil {
                TButton("Restart Demo", systemImage: "arrow.clockwise", kind: .primary, fullWidth: true) { dev.retry() }
            }
        }
    }
}

/// The one caption for "this control is off because ..." (v2 R1 B2): lock icon + plain words, optionally
/// with the way out. Use it directly under the disabled control.
struct DisabledReason: View {
    @Environment(\.theme) private var theme
    var text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Label(text, systemImage: "lock.fill")
            .font(theme.type.caption)
            .foregroundStyle(theme.palette.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
