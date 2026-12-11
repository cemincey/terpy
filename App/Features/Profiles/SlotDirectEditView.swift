import SwiftUI
import TerpyKit

/// Edit one device slot in place. Works on any of the four slots, selected or not: − / + change the
/// value on screen at once and `DeviceStore` writes it to that slot a moment later (clamped,
/// read-back verified, refused while a cycle runs or the chamber is hot). Editing a slot never
/// switches the device to it; "Use this profile" does that on purpose. The library profile bound to
/// the slot follows each verified write (`DeviceStore.onSlotValuesWritten`).
struct SlotDirectEditView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let slot: Int
    /// Optional: open the library picker for this slot (the Profiles tab passes it).
    var onChooseFromLibrary: (() -> Void)? = nil
    var onDone: () -> Void

    var body: some View {
        let dev = model.device
        let store = ProfilesHub.store(for: model)
        let p = theme.palette
        let celsius = model.units == .celsius
        let on = model.deviceAvailable && dev.canEditProfiles
        let topStep = (dev.tempCeilingF / 5).rounded(.down) * 5
        if let chip = dev.profiles.first(where: { $0.id == slot }) {
            let isActive = chip.id == dev.activeProfileID
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(spacing: Space.s) {
                    Capsule().fill(chip.color).frame(width: 4, height: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(chip.name)
                            .font(theme.type.headline)
                            .foregroundStyle(p.textPrimary)
                            .lineLimit(1)
                        Text(isActive ? "Slot \(slot + 1) · selected on the device"
                                      : "Slot \(slot + 1) · not selected, editing won't switch to it")
                            .font(theme.type.caption)
                            .foregroundStyle(p.textSecondary)
                    }
                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: Space.xs) {
                    SectionLabel(text: "Temperature")
                    DabStepper(label: "Temperature",
                               value: CycleRecapCard.temp(Double(chip.tempF), celsius: celsius),
                               hint: "Changes slot \(slot + 1) by 5 degrees Fahrenheit and saves it to the device.",
                               canDecrease: on && Double(chip.tempF) > DeviceStore.tempRangeF.lowerBound,
                               canIncrease: on && Double(chip.tempF) < topStep,
                               id: "slotEdit.temp") { up in
                        dev.stepProfileTemp(slot: slot, byF: up ? 5 : -5)
                    }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    SectionLabel(text: "Time")
                    DabStepper(label: "Time",
                               value: "\(chip.seconds) s",
                               hint: "Changes slot \(slot + 1) by 5 seconds and saves it to the device.",
                               canDecrease: on && dev.canEditProfileTime && Double(chip.seconds) > DeviceStore.timeRangeS.lowerBound,
                               canIncrease: on && dev.canEditProfileTime && Double(chip.seconds) < DeviceStore.timeRangeS.upperBound,
                               id: "slotEdit.time") { up in
                        dev.stepProfileSeconds(slot: slot, by: up ? 5 : -5)
                    }
                }

                if let bound = store.boundProfile(slot: slot) {
                    Text("Changes save to the device as you make them, and update “\(bound.name)” in your library.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Changes save to the device as you make them.")
                        .font(theme.type.caption)
                        .foregroundStyle(p.textSecondary)
                }
                if dev.phase.isRunning {
                    DisabledReason("Stop the cycle to edit a profile.")
                } else if !model.deviceAvailable {
                    DisabledReason("Connect your device (or turn on Demo mode) to edit its slots.")
                } else if let err = dev.actionError {
                    Text(err)
                        .font(theme.type.caption)
                        .foregroundStyle(p.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !isActive {
                    TButton("Use this profile", systemImage: "checkmark.circle", fullWidth: true) {
                        dev.selectProfile(slot)
                    }
                    .disabled(dev.phase.isRunning || !model.deviceAvailable)
                    .accessibilityIdentifier("slotEdit.select")
                }
                if let onChooseFromLibrary {
                    TButton("Replace with a library profile…", systemImage: "square.stack", fullWidth: true) {
                        onChooseFromLibrary()
                    }
                    .disabled(store.profiles.isEmpty || !model.deviceAvailable)
                    .accessibilityIdentifier("slotEdit.library")
                }
                TButton("Done", systemImage: "checkmark", kind: .primary, fullWidth: true) { onDone() }
                    .accessibilityIdentifier("slotEdit.done")
            }
        }
    }
}
