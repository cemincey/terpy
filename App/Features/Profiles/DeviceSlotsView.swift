import SwiftUI
import TerpyKit

/// The device's 4 slots as read from the device (§7.6). Drag a library profile onto a slot or tap
/// "Write to slot"; every write goes through the review sheet (diff → confirm → backup → write →
/// verify → success haptic or a rollback offer). "Restore originals" writes the first-connect
/// backup back byte-for-byte, with verify.
struct DeviceSlotsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var pickFor: Int?
    @State private var dropTarget: Int?
    @State private var unlinkSlot: Int?

    var body: some View {
        let store = ProfilesHub.store(for: model)
        let flow = ProfilesHub.flow(for: model)
        let ramps = ProfilesHub.ramps(for: model)
        let p = theme.palette
        let celsius = model.units == .celsius
        TScreen(id: "deviceSlots", title: "Device slots", subtitle: model.deviceAvailable ? model.device.deviceName : "Not connected",
                showsNavBar: true, mode: .laboratory) {
            if let e = flow.slotsError {
                TCard {
                    Label(e, systemImage: "antenna.radiowaves.left.and.right.slash").font(theme.type.callout).foregroundStyle(p.textPrimary)
                    if model.deviceAvailable {
                        TButton("Read again", systemImage: "arrow.clockwise", fullWidth: true) { Task { await flow.loadSlots() } }
                    } else {
                        // Reading can't succeed while disconnected: offer the way back instead.
                        OfflineActions()
                    }
                }
            } else if !model.deviceAvailable && flow.slots.isEmpty {
                TCard {
                    Label("No device connected", systemImage: "antenna.radiowaves.left.and.right.slash")
                        .font(theme.type.callout).foregroundStyle(p.textPrimary)
                    OfflineActions(message: "Connect your device to see its slots.")
                }
            }
            if flow.loadingSlots && flow.slots.isEmpty {
                HStack(spacing: Space.m) { TLoader(); Text("Reading slots…").font(theme.type.callout).foregroundStyle(p.textSecondary) }
            }

            if !store.profiles.isEmpty && model.deviceAvailable {
                TSectionLabel(text: "Drag a profile onto a slot")
                ScrollView(.horizontal) {
                    HStack(spacing: Space.s) {
                        ForEach(store.profiles) { prof in
                            Text(prof.name)
                                .font(theme.type.callout.weight(.semibold))
                                .foregroundStyle(p.textPrimary)
                                .padding(.horizontal, Space.m)
                                .frame(minHeight: 44)
                                .themedSurface(.capsule)
                                .draggable(prof.id) {
                                    Text(prof.name).padding(Space.m).themedSurface(.capsule)
                                }
                                .accessibilityHint("Drag onto a slot to write it")
                        }
                    }
                    .padding(.vertical, Space.xs)
                }
                .scrollIndicators(.hidden)
            }

            ForEach(flow.slots, id: \.slot) { snap in
                let bound = store.boundProfile(slot: snap.slot)
                let isActive = model.device.activeProfileID == snap.slot
                TCard {
                    AdaptiveRow(alignment: .firstTextBaseline) {
                        Text("Slot \(snap.slot + 1)").font(theme.type.caption.weight(.semibold)).foregroundStyle(p.textSecondary)
                        if isActive { TBadge("Active", systemImage: "checkmark", tone: .success) }
                        Spacer()
                        if let bound, bound.isTerpyEnhanced { EnhancedBadge() }
                    }
                    Text(snap.values.name).font(theme.type.title).foregroundStyle(p.textPrimary)
                    Text(Self.slotLine(snap.values, celsius: celsius))
                        .font(theme.type.numeralsSmall).foregroundStyle(p.textPrimary)
                    if let bound {
                        Text("From your library: \(bound.name)").font(theme.type.caption).foregroundStyle(p.textSecondary)
                        if bound.ramp != nil {
                            Text(ramps.enabled ? "Its ramp runs when this slot's cycle starts — from Terpy or the device button."
                                               : "Ramps are off (Profiles → Ramp).")
                                .font(theme.type.caption).foregroundStyle(p.textSecondary)
                        }
                    }
                    AdaptiveRow {
                        TButton("Write to slot", systemImage: "square.and.arrow.down", kind: .primary, fullWidth: true) {
                            pickFor = snap.slot
                        }
                        .disabled(store.profiles.isEmpty)
                        if bound != nil {
                            TButton("Unlink", systemImage: "minus.circle", fullWidth: true) { unlinkSlot = snap.slot }
                                .accessibilityHint("Stops treating this slot as the library profile; nothing is written")
                        }
                    }
                    if store.profiles.isEmpty {
                        DisabledReason("Your library is empty. Add a profile or a preset first, then write it here.")
                    }
                }
                .confirmationDialog("Unlink slot \(snap.slot + 1)?",
                                    isPresented: Binding(get: { unlinkSlot == snap.slot },
                                                         set: { if !$0 && unlinkSlot == snap.slot { unlinkSlot = nil } }),
                                    titleVisibility: .visible) {
                    Button("Unlink", role: .destructive) {
                        store.bind(slot: snap.slot, to: nil)
                        unlinkSlot = nil
                    }
                    Button("Cancel", role: .cancel) { unlinkSlot = nil }
                } message: {
                    Text("Nothing is written to the device. The slot stops following its library profile, so a ramp on that profile no longer runs for this slot.")
                }
                .overlay {
                    if dropTarget == snap.slot {
                        RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous).stroke(p.accent, lineWidth: 3)
                    }
                }
                .dropDestination(for: String.self) { ids, _ in
                    guard let id = ids.first, let prof = store.profile(id: id) else { return false }
                    Task { await flow.begin(profile: prof, slot: snap.slot) }
                    return true
                } isTargeted: { on in dropTarget = on ? snap.slot : (dropTarget == snap.slot ? nil : dropTarget) }
            }

            if model.deviceAvailable {
                TCard {
                    Text("Restore originals").font(theme.type.headline).foregroundStyle(p.textPrimary)
                    Text(flow.originals == nil
                         ? "No first-connect backup on file for this device yet."
                         : "Writes back the slots exactly as they were when Terpy first connected (byte-for-byte, then checked).")
                        .font(theme.type.callout).foregroundStyle(p.textSecondary)
                    TButton("Review restore…", systemImage: "clock.arrow.circlepath", fullWidth: true) {
                        Task { await flow.beginRestore() }
                    }
                    .disabled(flow.originals == nil)
                }
                NavigationLink { SlotSetsView() } label: {
                    Label("Slot sets", systemImage: "square.stack.3d.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(TButtonStyle(kind: .secondary))
            }

            Text("Slot writes happen only when you confirm them here. Ramps never write slots; they move the running session's target.")
                .font(theme.type.caption).foregroundStyle(p.textSecondary)
        }
        .task { await flow.loadSlots() }
        .refreshable { await flow.loadSlots() }
        .confirmationDialog("Write which profile to slot \((pickFor ?? 0) + 1)?",
                            isPresented: Binding(get: { pickFor != nil }, set: { if !$0 { pickFor = nil } }),
                            titleVisibility: .visible) {
            ForEach(store.profiles.prefix(12)) { prof in
                Button(prof.name) {
                    if let slot = pickFor { Task { await flow.begin(profile: prof, slot: slot) } }
                    pickFor = nil
                }
            }
        } message: {
            Text(store.profiles.count > 12 ? "Showing your first 12 profiles; drag any profile from the strip above." : "You'll see every change before anything is written.")
        }
    }

    static func slotLine(_ v: SlotValues, celsius: Bool) -> String {
        var s = ProfileFormat.temp(v.tempF, celsius: celsius)
        s += " · \(Int(v.timeS.rounded())) s"
        if v.boostTempF > 0 {
            s += " · boost +\(Int(v.boostTempF.rounded()))° / \(Int(v.boostTimeS.rounded())) s"
        }
        return s
    }
}

/// Named sets of profiles written to the device in one action, with one combined diff (§7.6).
struct SlotSetsView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var editing: SlotSet?

    var body: some View {
        let store = ProfilesHub.store(for: model)
        let flow = ProfilesHub.flow(for: model)
        let p = theme.palette
        TScreen(id: "slotSets", title: "Slot sets", subtitle: "Load several slots at once", showsNavBar: true, mode: .laboratory) {
            if store.slotSets.isEmpty {
                Text("Make a set like “Daily”, “Friends” or “Faceoff” and write all its slots with one review.")
                    .font(theme.type.callout).foregroundStyle(p.textSecondary)
                    .environment(\.screenMode, .ritual)
            }
            ForEach(store.slotSets) { set in
                TCard {
                    Text(set.name).font(theme.type.headline).foregroundStyle(p.textPrimary)
                    ForEach(set.assignments.sorted { $0.slot < $1.slot }, id: \.slot) { a in
                        Text("Slot \(a.slot + 1): \(store.profile(id: a.profileId)?.name ?? "missing profile")")
                            .font(theme.type.callout).foregroundStyle(p.textSecondary)
                    }
                    AdaptiveRow {
                        TButton("Write set", systemImage: "square.and.arrow.down", kind: .primary, fullWidth: true) {
                            Task { await flow.beginSet(set) }
                        }
                        .disabled(!model.deviceAvailable || set.assignments.isEmpty)
                        TButton("Edit", systemImage: "pencil", fullWidth: true) { editing = set }
                    }
                    if !model.deviceAvailable {
                        DisabledReason("Write set needs a connected device.")
                    } else if set.assignments.isEmpty {
                        DisabledReason("This set has no slots yet. Tap Edit to choose profiles.")
                    }
                }
            }
            TButton("New slot set", systemImage: "plus", fullWidth: true) {
                editing = SlotSet(name: "Daily", assignments: [])
            }
            .disabled(store.profiles.isEmpty)
            if store.profiles.isEmpty {
                DisabledReason("Your library is empty. Add a profile first, then group some into a set.")
            }
        }
        .tSheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } }), title: "Slot set") {
            if let s = editing { SlotSetEditor(set: s) { editing = nil } }
        }
    }
}

struct SlotSetEditor: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State var set: SlotSet
    var onDone: () -> Void

    var body: some View {
        let store = ProfilesHub.store(for: model)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                TextField("Set name", text: $set.name)
                    .font(theme.type.headline)
                    .padding(.horizontal, Space.m)
                    .frame(minHeight: 44)
                    .themedSurface(.control)
                ForEach(0..<4, id: \.self) { slot in
                    AdaptiveRow {
                        Text("Slot \(slot + 1)").font(theme.type.callout).foregroundStyle(theme.palette.textPrimary)
                        Spacer()
                        Picker("Slot \(slot + 1)", selection: Binding<String>(
                            get: { set.assignments.first { $0.slot == slot }?.profileId ?? "" },
                            set: { id in
                                set.assignments.removeAll { $0.slot == slot }
                                if !id.isEmpty { set.assignments.append(.init(slot: slot, profileId: id)) }
                            })) {
                            Text("Leave as is").tag("")
                            ForEach(store.profiles) { p in Text(p.name).tag(p.id) }
                        }
                        .font(theme.type.body).pickerStyle(.menu)
                    }
                    .frame(minHeight: 44)
                }
                TButton("Save set", systemImage: "checkmark", kind: .primary, fullWidth: true) {
                    store.saveSlotSet(set)
                    onDone()
                }
                if store.slotSets.contains(where: { $0.id == set.id }) {
                    TButton("Delete set", systemImage: "trash", kind: .destructive, fullWidth: true) {
                        store.deleteSlotSet(set.id)
                        onDone()
                    }
                }
            }
        }
    }
}
