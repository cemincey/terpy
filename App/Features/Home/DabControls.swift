import SwiftUI
import TerpyKit

// R16: direct control on the Dab tab. The four device slots as chips (one tap switches), the
// active slot's temperature and time as − / + steppers (no review sheet), and the same steppers on
// the Live dock for the running cycle. Every value is clamped in `DeviceStore` and again by the
// session, which writes with read-back. Nothing here starts heat.

/// − value +. One VoiceOver element with an adjustable action; the two buttons stay 44 pt targets.
struct DabStepper: View {
    @Environment(\.theme) private var theme
    /// Spoken name, e.g. "Temperature".
    var label: String
    /// Shown and spoken value, e.g. "490 °F".
    var value: String
    /// Spoken hint, e.g. "Changes by 5 degrees."
    var hint: String
    var canDecrease: Bool
    var canIncrease: Bool
    var id: String
    /// true = up.
    var onStep: (Bool) -> Void

    var body: some View {
        HStack(spacing: Space.xs) {
            button("minus", up: false, enabled: canDecrease)
            Text(value)
                .font(theme.type.numeralsSmall)
                .monospacedDigit()
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minWidth: 56, maxWidth: .infinity)
            button("plus", up: true, enabled: canIncrease)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityHint(hint)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if canIncrease { onStep(true) }
            case .decrement: if canDecrease { onStep(false) }
            @unknown default: break
            }
        }
        .accessibilityIdentifier(id)
    }

    private func button(_ symbol: String, up: Bool, enabled: Bool) -> some View {
        Button { onStep(up) } label: {
            Image(systemName: symbol)
                .font(theme.type.body.weight(.semibold))
                .foregroundStyle(theme.palette.textPrimary)
                .frame(width: 44, height: 44)
                .themedSurface(.circle)
        }
        .buttonStyle(TTapStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
        .accessibilityHidden(true)   // the adjustable action above covers VoiceOver
    }
}

/// The device's four slots, in slot order. One tap switches; tapping the selected one opens its
/// editor, and a long press (or the pencil on the selected chip) edits any slot without selecting it.
struct DabProfileChips: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    /// Opens the slot editor for this slot id.
    var onEdit: (Int) -> Void

    var body: some View {
        let dev = model.device
        let celsius = model.units == .celsius
        let chips = dev.profiles.sorted { $0.id < $1.id }
        HStack(spacing: Space.s) {
            ForEach(chips) { chip in
                let selected = chip.id == dev.activeProfileID
                Button {
                    if selected { onEdit(chip.id) } else { dev.selectProfile(chip.id) }
                } label: {
                    VStack(spacing: 0) {
                        Text(chip.name)
                            .font(theme.type.caption.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(CycleRecapCard.temp(Double(chip.tempF), celsius: celsius))
                            .font(theme.type.caption)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(TButtonStyle(kind: .chip, isSelected: selected))
                .disabled(dev.phase.isRunning || !model.deviceAvailable)
                // Edit any slot without selecting it (the device keeps its current selection).
                .contextMenu {
                    Button { onEdit(chip.id) } label: { Label("Edit \(chip.name)", systemImage: "slider.horizontal.3") }
                    if !selected { Button { dev.selectProfile(chip.id) } label: { Label("Use this profile", systemImage: "checkmark.circle") } }
                }
                .accessibilityAction(named: "Edit profile") { onEdit(chip.id) }
                .accessibilityLabel("\(chip.name), \(CycleRecapCard.temp(Double(chip.tempF), celsius: celsius)), \(chip.seconds) seconds")
                .accessibilityHint(selected ? "Selected. Opens this profile's editor." : "Switches to this profile.")
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("home.slot\(chip.id + 1)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.slots")
    }
}

/// Temperature and time of the active slot, changed in place. Idle only.
struct DabDirectControls: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        let profile = dev.activeProfile
        let on = model.deviceAvailable && dev.canEditProfiles
        let topStep = (dev.tempCeilingF / 5).rounded(.down) * 5
        VStack(alignment: .leading, spacing: Space.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) {
                    temperature(dev, profile, on: on, topStep: topStep)
                    time(dev, profile, on: on)
                }
                VStack(spacing: Space.s) {
                    temperature(dev, profile, on: on, topStep: topStep)
                    time(dev, profile, on: on)
                }
            }
            if on && !dev.canEditProfileTime {
                Text("Time unlocks once Terpy has read this device's time format.")
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func temperature(_ dev: DeviceStore, _ profile: ProfileChip, on: Bool, topStep: Double) -> some View {
        DabStepper(label: "Temperature",
                   value: CycleRecapCard.temp(Double(profile.tempF), celsius: model.units == .celsius),
                   hint: "Changes \(profile.name) by 5 degrees Fahrenheit and saves it to the device.",
                   canDecrease: on && Double(profile.tempF) > DeviceStore.tempRangeF.lowerBound,
                   canIncrease: on && Double(profile.tempF) < topStep,
                   id: "home.tempStepper") { up in
            dev.stepActiveProfileTemp(byF: up ? 5 : -5)
        }
    }

    private func time(_ dev: DeviceStore, _ profile: ProfileChip, on: Bool) -> some View {
        let can = on && dev.canEditProfileTime
        return DabStepper(label: "Time",
                          value: "\(profile.seconds) s",
                          hint: "Changes \(profile.name) by 5 seconds and saves it to the device.",
                          canDecrease: can && Double(profile.seconds) > DeviceStore.timeRangeS.lowerBound,
                          canIncrease: can && Double(profile.seconds) < DeviceStore.timeRangeS.upperBound,
                          id: "home.timeStepper") { up in
            dev.stepActiveProfileSeconds(by: up ? 5 : -5)
        }
    }
}

/// Live dock: ±5 °F and ±10 s on the running cycle. The session keeps the total under the owner's
/// cap and the device limit, and inside 15–120 s. Off while a ramp drives the temperature.
struct LiveNudgeRow: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let dev = model.device
        let rampRunning = ProfilesHub.ramps(for: model).active != nil
        let reason = rampRunning ? "A ramp is setting the temperature." : dev.liveNudgeBlockReason
        let on = reason == nil && !dev.liveNudgeBusy
        let target = dev.targetF
        VStack(alignment: .leading, spacing: Space.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.m) {
                    temperature(dev, on: on, target: target)
                    time(dev, on: on)
                }
                VStack(spacing: Space.s) {
                    temperature(dev, on: on, target: target)
                    time(dev, on: on)
                }
            }
            if let reason, rampRunning || !dev.link.isConnected {
                Text(reason)
                    .font(theme.type.caption)
                    .foregroundStyle(theme.palette.textSecondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home.liveNudges")
    }

    private func temperature(_ dev: DeviceStore, on: Bool, target: Double) -> some View {
        DabStepper(label: "Cycle temperature",
                   value: CycleRecapCard.temp(target, celsius: model.units == .celsius),
                   hint: "Changes the running cycle by 5 degrees Fahrenheit.",
                   canDecrease: on && target > DeviceStore.tempRangeF.lowerBound + 0.5,
                   canIncrease: on && target < dev.tempCeilingF - 0.5,
                   id: "home.liveTemp") { up in
            dev.nudgeLiveTemperature(byF: up ? LiveNudge.tempStepF : -LiveNudge.tempStepF)
        }
    }

    private func time(_ dev: DeviceStore, on: Bool) -> some View {
        DabStepper(label: "Cycle time left",
                   value: CycleStrip.clock(dev.timeRemaining),
                   hint: "Changes the running cycle by 10 seconds.",
                   canDecrease: on,
                   canIncrease: on,
                   id: "home.liveTime") { up in
            dev.nudgeLiveTime(byS: up ? LiveNudge.timeStepS : -LiveNudge.timeStepS)
        }
    }
}
