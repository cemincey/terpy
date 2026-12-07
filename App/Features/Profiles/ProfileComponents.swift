import SwiftUI
import TerpyKit

/// Text helpers for profile values (°F / °C follow the app setting).
enum ProfileFormat {
    static func temp(_ f: Double, celsius: Bool) -> String {
        celsius ? "\(Int(((f - 32) * 5 / 9).rounded())) °C" : "\(Int(f.rounded())) °F"
    }

    /// Second line for °C temperature sliders: the device stores °F in 5 °F steps, so °C values
    /// move by 2–3 degrees per step; showing the °F makes the step size make sense.
    static func fahrenheitDetail(_ celsius: Bool) -> ((Double) -> String)? {
        guard celsius else { return nil }
        return { (f: Double) -> String in "\(Int(f.rounded())) °F on the device" }
    }

    /// A temperature difference (boost), not an absolute temperature.
    static func delta(_ f: Double, celsius: Bool) -> String {
        celsius ? "+\(Int((f * 5 / 9).rounded())) °C" : "+\(Int(f.rounded())) °F"
    }

    static func summary(_ p: Profile, celsius: Bool) -> String {
        var s = "\(temp(p.tempF, celsius: celsius)) · \(Int(p.timeS.rounded())) s"
        if p.boostTempF > 0 { s += " · boost +\(Int(p.boostTempF.rounded()))°" }
        return s
    }

    /// "Slot 2 (Balanced)" for slot pickers.
    @MainActor
    static func slotChoice(_ slot: Int, device: DeviceStore) -> String {
        guard let chip = device.profiles.first(where: { $0.id == slot }) else { return "Slot \(slot + 1)" }
        return "Slot \(slot + 1) (\(chip.name))"
    }

    static func rampSummary(_ r: RampCurve, celsius: Bool) -> String {
        let k = r.sortedKeyframes
        guard let first = k.first, let last = k.last else { return "Ramp" }
        return "Ramp \(temp(first.tempF, celsius: celsius)) → \(temp(last.tempF, celsius: celsius)), \(r.interpolation.label)"
    }
}

extension RampInterpolation {
    var label: String {
        switch self {
        case .step: return "step"
        case .linear: return "linear"
        case .easeIn: return "ease-in"
        case .easeOut: return "ease-out"
        }
    }
}

/// "Terpy-enhanced": the profile carries data a device slot can't store (ramp, lighting) — §7.6.
struct EnhancedBadge: View {
    var body: some View {
        TBadge("Terpy-enhanced", systemImage: "sparkles", tone: .accent)
            .accessibilityLabel("Terpy-enhanced: has a ramp or lighting that runs while Terpy is connected")
    }
}

/// One library profile as a cartridge: temperature colour band, name, values, and the device slot
/// that currently follows it (nil = not written to a slot).
struct ProfileRowView: View {
    @Environment(\.theme) private var theme
    var profile: Profile
    var celsius: Bool
    var selected = false
    var slot: Int? = nil

    /// Temperature is the profile's meaning, so its colour comes from the theme's heat scale.
    private var tempColor: Color {
        let stops = theme.palette.heatStops
        guard !stops.isEmpty else { return theme.palette.accent }
        let fraction = Swift.min(Swift.max((profile.tempF - 350) / 300, 0), 0.999)
        return stops[Int(fraction * Double(stops.count))]
    }

    var body: some View {
        let p = theme.palette
        HStack(alignment: .center, spacing: Space.m) {
            RoundedRectangle(cornerRadius: theme.shape.hairline, style: .continuous)
                .fill(tempColor)
                .frame(width: 4, height: 56)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Text(profile.name)
                        .font(theme.type.headline)
                        .foregroundStyle(p.textPrimary)
                        .lineLimit(1)
                    if profile.favorite {
                        Image(systemName: "star.fill").font(theme.type.caption).foregroundStyle(p.accentText)
                            .accessibilityLabel("Favorite")
                    }
                }
                Text(ProfileFormat.summary(profile, celsius: celsius))
                    .font(theme.type.numeralsSmall)
                    .foregroundStyle(p.textSecondary)
                let tags = profile.tags.filter { !$0.hasPrefix("preset:") }
                if profile.isTerpyEnhanced || !tags.isEmpty || slot != nil {
                    HStack(spacing: Space.xs) {
                        if let slot { TBadge("Slot \(slot + 1)", systemImage: "square.grid.2x2", tone: .accent) }
                        if profile.isTerpyEnhanced { EnhancedBadge() }
                        ForEach(tags.prefix(3), id: \.self) { t in TBadge(t, tone: .neutral) }
                    }
                }
            }
            Spacer(minLength: 0)
            if selected || slot != nil {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(p.accentText)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themedSurface(.control, state: selected || slot != nil ? .selected : .raised)
        .accessibilityElement(children: .combine)
    }
}

/// Short-lived result banner with an optional Undo (library delete, add, duplicate...). Mount it as a
/// bottom `safeAreaInset` so it is on screen wherever the list is scrolled, next to the thumb that just
/// tapped; it adds its own tab-bar clearance and nothing at all while there is no notice.
struct ProfileNoticeBanner: View {
    @Environment(\.theme) private var theme
    @Environment(\.tabBarClearance) private var clearance
    var store: ProfileStore

    var body: some View {
        if let n = store.notice {
            AdaptiveRow(spacing: Space.s) {
                Text(n.text)
                    .font(theme.type.callout)
                    .foregroundStyle(theme.palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: Space.xs) {
                    if n.canUndo { TButton("Undo", systemImage: "arrow.uturn.backward", kind: .primary) { store.undoDelete() } }
                    Button { store.dismissNotice() } label: {
                        Image(systemName: "xmark").foregroundStyle(theme.palette.textSecondary).frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TTapStyle())
                    .accessibilityLabel("Dismiss")
                }
            }
            .padding(Space.m)
            .themedSurface(.card)
            .padding(.horizontal, theme.space.margin)
            .padding(.bottom, Space.s + clearance)
            .transition(theme.featureTransition(.move(edge: .bottom).combined(with: .opacity)))
            .accessibilityElement(children: .contain)
            .onAppear { AccessibilityNotification.Announcement(n.text).post() }
        }
    }
}

// MARK: - Slot write review (diff → confirm → write → verify → rollback offer)

/// The review sheet every slot write goes through (§7.6 steps 1–6).
struct SlotReviewSheet: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var flow: SlotSyncFlow

    var body: some View {
        let p = theme.palette
        let celsius = model.units == .celsius
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                switch flow.stage {
                case .idle, .loading:
                    HStack(spacing: Space.m) {
                        TLoader()
                        Text("Reading the device's slots…").font(theme.type.callout).foregroundStyle(p.textSecondary)
                    }
                case .review:
                    review(celsius: celsius)
                case .writing:
                    HStack(spacing: Space.m) {
                        TLoader()
                        Text("Writing and checking each value… \(flow.written)/\(flow.plans.count) slots")
                            .font(theme.type.callout).foregroundStyle(p.textPrimary)
                    }
                    Text("Keep Terpy open and the device nearby.").font(theme.type.caption).foregroundStyle(p.textSecondary)
                case .succeeded(let msg):
                    Label(msg, systemImage: "checkmark.seal.fill")
                        .font(theme.type.headline).foregroundStyle(p.success)
                    Text("The old values were backed up first.").font(theme.type.caption).foregroundStyle(p.textSecondary)
                    TButton("Done", kind: .primary, fullWidth: true) { flow.dismiss() }
                case .failed(let msg):
                    Label(msg, systemImage: "exclamationmark.triangle.fill")
                        .font(theme.type.headline).foregroundStyle(p.warning)
                    if !flow.failedReports.isEmpty {
                        Text("Part of the slot may hold new values. Put the previous values back? (Your before-write backup is saved either way.)")
                            .font(theme.type.callout).foregroundStyle(p.textSecondary)
                        TButton("Restore previous values", systemImage: "arrow.uturn.backward", kind: .primary, fullWidth: true) {
                            Task { await flow.rollback() }
                        }
                        TButton("Keep as is", fullWidth: true) { flow.dismiss() }
                    } else {
                        TButton("Close", fullWidth: true) { flow.dismiss() }
                    }
                case .rollingBack:
                    HStack(spacing: Space.m) {
                        TLoader()
                        Text("Restoring the previous values…").font(theme.type.callout).foregroundStyle(p.textPrimary)
                    }
                case .rolledBack(let msg):
                    Label(msg, systemImage: "arrow.uturn.backward.circle.fill")
                        .font(theme.type.headline).foregroundStyle(p.textPrimary)
                    TButton("Done", kind: .primary, fullWidth: true) { flow.dismiss() }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .interactiveDismissDisabled(flow.stage == .writing || flow.stage == .rollingBack)
        // The write button stays on screen however many slots changed or how large the text is.
        .safeAreaInset(edge: .bottom, spacing: 0) { stickyActions }
    }

    @ViewBuilder private var stickyActions: some View {
        if flow.stage == .review, !flow.plans.isEmpty {
            VStack(spacing: Space.s) {
                TButton("Write \(flow.changeCount) change\(flow.changeCount == 1 ? "" : "s") to the device",
                        systemImage: "square.and.arrow.down", kind: .primary, fullWidth: true) {
                    Task { await flow.confirm() }
                }
                .disabled(!flow.canExecute)
                .accessibilityIdentifier("slotReview.write")
                TButton("Cancel", fullWidth: true) { flow.dismiss() }
            }
            .padding(.top, Space.s)
        }
    }

    @ViewBuilder private func review(celsius: Bool) -> some View {
        let p = theme.palette
        if !flow.problems.isEmpty {
            ForEach(flow.problems, id: \.self) { msg in
                Label(msg, systemImage: "exclamationmark.circle").font(theme.type.callout).foregroundStyle(p.warning)
            }
        }
        if flow.plans.isEmpty && flow.problems.isEmpty {
            Label("The device already has these values. Nothing to write.", systemImage: "checkmark.circle")
                .font(theme.type.callout).foregroundStyle(p.textPrimary)
            TButton("Close", fullWidth: true) { flow.dismiss() }
        }
        ForEach(flow.plans, id: \.slot) { plan in
            TCard(compact: true) {
                AdaptiveRow {
                    Text("Slot \(plan.slot + 1)").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Spacer()
                    if !plan.adjustments.isEmpty { TBadge("Clamped", systemImage: "arrow.down.right.and.arrow.up.left", tone: .warning) }
                }
                ForEach(Array(plan.changes.enumerated()), id: \.offset) { _, c in
                    AdaptiveRow(spacing: Space.s, alignment: .firstTextBaseline) {
                        Text(SlotChangeText.fieldName(c.field).capitalized)
                            .font(theme.type.caption).foregroundStyle(p.textSecondary)
                            .frame(minWidth: 92, alignment: .leading)
                        Text(SlotChangeText.value(c.old, celsius: celsius))
                            .font(theme.type.numeralsSmall).foregroundStyle(p.textSecondary).strikethrough()
                        Image(systemName: "arrow.right").font(theme.type.caption).foregroundStyle(p.textSecondary)
                        Text(SlotChangeText.value(c.new, celsius: celsius))
                            .font(theme.type.numeralsSmall).foregroundStyle(p.textPrimary)
                    }
                    .accessibilityElement(children: .combine)
                }
                ForEach(Array(plan.adjustments.enumerated()), id: \.offset) { _, a in
                    Text("Clamped \(a.field.rawValue): \(a.requested) → \(a.applied)")
                        .font(theme.type.caption).foregroundStyle(p.warning)
                }
                ForEach(Array(plan.warnings.enumerated()), id: \.offset) { _, w in
                    Text(w.message).font(theme.type.caption).foregroundStyle(p.warning)
                }
                ForEach(Array(plan.blockers.enumerated()), id: \.offset) { _, b in
                    Label(SlotSyncFlow.describe(b), systemImage: theme.surface == .plate ? "exclamationmark.triangle.fill" : "lock.fill").font(theme.type.caption).foregroundStyle(p.danger)
                }
            }
        }
        if !flow.plans.isEmpty {
            Text("Terpy backs up the current values, writes each field in order and reads it back. Ramps and lighting stay in Terpy.")
                .font(theme.type.caption).foregroundStyle(p.textSecondary)
        }
    }
}

extension View {
    /// Presents the shared slot-write review sheet.
    func slotReviewSheet(_ flow: SlotSyncFlow) -> some View {
        modifier(SlotReviewPresenter(flow: flow))
    }
}

/// Presents the review sheet with its own chrome instead of `tSheet`: the X is disabled while the device
/// is being written or rolled back (the swipe is already blocked), so the "Restore previous values"
/// offer can't be lost by closing mid-write, and the sheet opens full height once there is a plan to read.
private struct SlotReviewPresenter: ViewModifier {
    @Environment(\.theme) private var theme
    @Bindable var flow: SlotSyncFlow

    private var locked: Bool { flow.stage == .writing || flow.stage == .rollingBack }

    func body(content: Content) -> some View {
        content.sheet(isPresented: $flow.isPresented) {
            VStack(alignment: .leading, spacing: Space.l) {
                header
                SlotReviewSheet(flow: flow)
            }
            .padding(theme.space.margin)
            .environment(\.theme, theme)
            .environment(\.tabBarClearance, 0)   // sheets cover the tab bar
            .presentationDetents(flow.plans.isEmpty ? [.medium, .large] : [.large])
            .presentationDragIndicator(.visible)
            .presentationBackground {
                ThemedBackdrop(animated: false).environment(\.theme, theme)
            }
            .preferredColorScheme(theme.colorScheme)
        }
    }

    private var header: some View {
        HStack {
            Text(flow.job?.title ?? "Write to device")
                .font(theme.type.title)
                .foregroundStyle(theme.palette.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                flow.isPresented = false
            } label: {
                Image(systemName: "xmark")
                    .font(theme.type.body.weight(theme.symbolWeight))
                    .foregroundStyle(theme.palette.textPrimary)
                    .frame(width: 44, height: 44)
                    .themedSurface(.circle)
            }
            .buttonStyle(TTapStyle())
            .disabled(locked)
            .opacity(locked ? 0.35 : 1)
            .accessibilityLabel("Close")
            .accessibilityHint(locked ? "Unavailable while the device is being written." : "")
        }
    }
}

// MARK: - Home: dial long-press quick edit (§7.2)

/// Edits the active slot's temp/time with haptic detents, then saves through the review sheet.
struct SlotQuickEditView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    /// R8: a recap's suggested values prefill the sliders; the owner still reviews and saves.
    var initialTempF: Double? = nil
    var initialTimeS: Double? = nil
    var onSave: () -> Void
    @State private var tempF: Double = 500
    @State private var timeS: Double = 40
    @State private var loaded = false

    var body: some View {
        let dev = model.device
        let store = ProfilesHub.store(for: model)
        let flow = ProfilesHub.flow(for: model)
        let limits = store.limits
        let celsius = model.units == .celsius
        VStack(alignment: .leading, spacing: Space.l) {
            // TSlider plays the selection haptic itself; a second one here doubled every tick.
            TSlider("Temperature", value: $tempF, in: limits.minTempF...limits.maxTempF, step: 5,
                    showsRange: true, detail: ProfileFormat.fahrenheitDetail(celsius)) {
                ProfileFormat.temp($0, celsius: celsius)
            }
            TSlider("Time", value: $timeS, in: limits.minTimeS...limits.maxTimeS, step: 5, showsRange: true) { "\(Int($0)) s" }
            if tempF > limits.warnTempF {
                Text("Above your \(ProfileFormat.temp(limits.warnTempF, celsius: celsius)) warn limit.")
                    .font(theme.type.caption).foregroundStyle(theme.palette.warning)
            }
            if let bound = store.boundProfile(slot: dev.activeProfileID) {
                Text("Also updates “\(bound.name)” in your library.")
                    .font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
            }
            TButton("Review and save to slot \(dev.activeProfileID + 1)", systemImage: "square.and.arrow.down",
                    kind: .primary, fullWidth: true) {
                let slot = dev.activeProfileID, t = tempF, s = timeS
                onSave()
                Task {
                    // Let this sheet finish dismissing before the review sheet presents.
                    try? await Task.sleep(for: .milliseconds(450))
                    await flow.beginQuickEdit(slot: slot, tempF: t, timeS: s)
                }
            }
            .disabled(dev.phase.isRunning || !model.deviceAvailable)
            if dev.phase.isRunning {
                DisabledReason("Stop the cycle to edit the profile.")
            } else if !model.deviceAvailable {
                DisabledReason("Connect your device (or turn on Demo mode) to edit its slots.")
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            // Start on the slider's 5-step grid so the first drag doesn't jump (a device slot can
            // hold e.g. 512 °F or 43 s). A recap suggestion overrides the stored value (R8).
            let startTemp = initialTempF ?? Double(dev.activeProfile.tempF)
            let startTime = initialTimeS ?? Double(dev.activeProfile.seconds)
            tempF = min(max((startTemp / 5).rounded() * 5, limits.minTempF), limits.maxTempF)
            timeS = min(max((startTime / 5).rounded() * 5, limits.minTimeS), limits.maxTimeS)
        }
    }
}
