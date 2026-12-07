import SwiftUI
import TerpyKit

/// A result note on the Ramp page, shown in the section that caused it, with an optional Undo.
struct RampNote {
    enum Place { case status, presets, mine, slots }
    var place: Place
    var text: String
    var tone: TNoteTone
    var undo: (@MainActor () -> Void)?

    init(place: Place, text: String, tone: TNoteTone, undo: (@MainActor () -> Void)? = nil) {
        self.place = place
        self.text = text
        self.tone = tone
        self.undo = undo
    }
}

struct RampNoteView: View {
    var note: RampNote
    var onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            TNote(note.text, tone: note.tone) { onClear() }
            if let undo = note.undo {
                TButton("Undo", systemImage: "arrow.uturn.backward", fullWidth: true) {
                    undo()
                    onClear()
                }
            }
        }
    }
}

/// The Ramp page (v2 R2, D1): shape the heat. Heat is "this cycle"; everything about ramps lives here.
/// Top to bottom: status, curve, presets, my ramps, slot bindings. Arming writes nothing to the device and
/// starts no heat; a ramp runs only on the next owner-started cycle, clamped to the device limits.
struct RampView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var note: RampNote?
    @State private var editID: String?
    @State private var renameID: String?
    @State private var renameText = ""
    @State private var sharing: SharedRamp?
    @State private var importing: ImportRequest?

    struct SharedRamp: Identifiable { let id: String; let name: String; let curve: RampCurve }
    struct ImportRequest: Identifiable { let id = UUID(); let text: String }

    var body: some View {
        TScreen(id: "ramp", title: "Ramp", subtitle: "Shape the heat", showsGear: true, mode: .laboratory) {
            if !model.deviceAvailable {
                TCard {
                    OfflineActions(message: "Ramps need your Proxy, or Demo mode, to arm and run.")
                }
            }
            RampStatusSection(note: $note)
            RampCurveSection { editID = $0 }
            RampPresetsSection(note: $note)
            RampMySection(note: $note, onEdit: { editID = $0 }, onRename: { p in
                renameText = p.name
                renameID = p.id
            }, onShare: { p in
                if let r = p.ramp { sharing = SharedRamp(id: p.id, name: p.name, curve: r) }
            }, onImport: { importing = ImportRequest(text: "") })
            RampSlotsSection(note: $note)
        }
        .navigationDestination(item: $editID) { id in RampEditorScreen(profileID: id) }
        .alert("Rename ramp", isPresented: Binding(get: { renameID != nil }, set: { if !$0 { renameID = nil } })) {
            TextField("Name", text: $renameText)
                .font(theme.type.body)
            Button("Rename") {
                if let id = renameID { ProfilesHub.store(for: model).rename(id, to: renameText) }
                renameID = nil
            }
            Button("Cancel", role: .cancel) { renameID = nil }
        } message: {
            Text("This renames the profile that holds the ramp.")
        }
        .task { ProfilesHub.start(model) }
        .sheet(item: $sharing) { s in RampShareSheet(name: s.name, curve: s.curve) }
        .sheet(item: $importing) { req in
            RampImportSheet(initialText: req.text) { name in
                note = RampNote(place: .mine, text: "Saved \(name) to My ramps. It isn't armed; choose a slot for it when you want it to run.", tone: .success)
            }
        }
        // A terpy://ramp link (or file text) handed over by the app's URL handler: preview only.
        .onAppear { takePendingImport() }
        .onChange(of: model.pendingRampImport) { _, _ in takePendingImport() }
    }

    private func takePendingImport() {
        guard let text = model.pendingRampImport else { return }
        model.pendingRampImport = nil
        importing = ImportRequest(text: text)
    }
}

// MARK: - Status

struct RampStatusSection: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Binding var note: RampNote?

    var body: some View {
        let dev = model.device
        let ramps = ProfilesHub.ramps(for: model)
        @Bindable var bindable = ramps
        TSectionLabel(text: "Status")
        TCard {
            AdaptiveRow {
                Text("Slot \(dev.activeProfileID + 1) · \(dev.activeProfile.name)")
                    .font(theme.type.headline)
                    .foregroundStyle(theme.palette.textPrimary)
                Spacer(minLength: Space.s)
                if ramps.active != nil {
                    TBadge("Running", systemImage: "waveform.path.ecg", tone: .accent)
                } else if ramps.nextRamp != nil {
                    TBadge("Armed", systemImage: "target", tone: .accent)
                } else if ramps.rampProfile(slot: dev.activeProfileID) != nil {
                    TBadge("Off", systemImage: "pause.circle", tone: .neutral)
                } else {
                    TBadge("None", systemImage: "minus.circle", tone: .neutral)
                }
            }
            TToggle("Run ramps on cycles", isOn: $bindable.enabled)
            statusBody(ramps)
            if let note, note.place == .status { RampNoteView(note: note) { self.note = nil } }
        }
    }

    @ViewBuilder private func statusBody(_ ramps: RampStore) -> some View {
        let p = theme.palette
        let dev = model.device
        let celsius = model.units == .celsius
        let slot = dev.activeProfileID
        if let a = ramps.active {
            let t = RampProgress.position(of: a.curve, timeRemaining: dev.timeRemaining)
            Text(a.profileName).font(theme.type.callout.weight(.semibold)).foregroundStyle(p.textPrimary)
            Text(a.status).font(theme.type.caption).foregroundStyle(p.textSecondary)
            Text("Setpoint now \(ProfileFormat.temp(dev.targetF, celsius: celsius))")
                .font(theme.type.numeralsSmall).foregroundStyle(p.textPrimary)
            if let next = RampProgress.nextKeyframe(of: a.curve, after: t) {
                Text("Next: \(ProfileFormat.temp(next.tempF, celsius: celsius)) at \(Int(next.timeS)) s")
                    .font(theme.type.caption).foregroundStyle(p.textSecondary)
            }
            TButton("Stop ramp", systemImage: "stop.circle", fullWidth: true) { ramps.cancel() }
                .accessibilityHint("The cycle keeps running at the device's own target")
        } else if let next = ramps.nextRamp, let r = next.ramp {
            let armed = ramps.armedPreset(slot: slot).flatMap { BuiltInRampPresets.preset(id: $0.presetID) }
            Text("Armed: \(armed?.name ?? next.name)").font(theme.type.callout.weight(.semibold)).foregroundStyle(p.textPrimary)
            Text(ProfileFormat.rampSummary(r, celsius: celsius)).font(theme.type.caption).foregroundStyle(p.textSecondary)
            Text("It runs on the next cycle you start, from Terpy or the device button. Arming never starts heat.")
                .font(theme.type.caption).foregroundStyle(p.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            TButton("Remove ramp", systemImage: "xmark", fullWidth: true) { remove(ramps) }
                .disabled(dev.phase.isRunning || !model.deviceAvailable)
            if dev.phase.isRunning { DisabledReason("Stop the cycle to change the ramp.") }
        } else if let held = ramps.rampProfile(slot: slot), !ramps.enabled {
            Text("Ramps are off. \(held.name)'s ramp on this slot will not run until you turn them back on.")
                .font(theme.type.callout).foregroundStyle(p.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("No ramp. This slot holds one temperature.")
                .font(theme.type.callout).foregroundStyle(p.textSecondary)
        }
        if let last = ramps.lastRun, ramps.active == nil {
            Label("Last: \(last.profileName) — \(last.outcome)",
                  systemImage: last.interrupted ? "exclamationmark.triangle.fill" : "clock")
                .font(theme.type.caption)
                .foregroundStyle(last.interrupted ? p.warning : p.textSecondary)
        }
    }

    private func remove(_ ramps: RampStore) {
        let dev = model.device
        let store = ProfilesHub.store(for: model)
        let slot = dev.activeProfileID
        guard let before = store.boundProfile(slot: slot) else { return }
        ramps.disarm()
        note = RampNote(place: .status,
                        text: "Removed the ramp from slot \(slot + 1)'s profile (\(before.name)). The slot itself is unchanged.",
                        tone: .success) {
            store.save(before)
        }
    }
}

// MARK: - Curve

struct RampCurveSection: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var onEdit: (String) -> Void

    var body: some View {
        let dev = model.device
        let ramps = ProfilesHub.ramps(for: model)
        let slot = dev.activeProfileID
        let held = ramps.rampProfile(slot: slot)
        let curve: RampCurve? = ramps.active?.curve ?? held?.ramp
        let pid: String? = ramps.active?.profileID ?? held?.id
        if let curve, let pid {
            let live = ramps.active != nil && (dev.phase == .active || dev.phase == .ready)
            let celsius = model.units == .celsius
            let presetName = ramps.armedPreset(slot: slot).flatMap { BuiltInRampPresets.preset(id: $0.presetID)?.name }
            let shape = presetName ?? held?.name ?? "Custom ramp"
            let running = ramps.active != nil
            let armed = running || ramps.nextRamp != nil
            TSectionLabel(text: "Curve")
            Button { onEdit(pid) } label: {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Text(shape)
                            .font(theme.type.headline)
                            .foregroundStyle(theme.palette.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        TBadge(running ? "Running" : (armed ? "Armed" : "Ramps off"),
                               systemImage: running ? "waveform.path.ecg" : (armed ? "target" : "pause.circle"),
                               tone: armed ? .accent : .neutral)
                    }
                    RampCurveChart(curve: curve,
                                   baseF: held?.tempF ?? Double(dev.activeProfile.tempF),
                                   celsius: celsius,
                                   markerS: live ? RampProgress.position(of: curve, timeRemaining: dev.timeRemaining) : nil,
                                   height: 220)
                    HStack(spacing: Space.s) {
                        Text("\(curve.interpolation.label.capitalized) · \(curve.keyframes.count) points · dashed line is this slot's own temperature. Tap to edit.")
                            .font(theme.type.caption)
                            .foregroundStyle(theme.palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(theme.type.caption.weight(.bold))
                            .foregroundStyle(theme.palette.textSecondary)
                            .accessibilityHidden(true)
                    }
                }
            }
            .buttonStyle(TTapStyle())
            .accessibilityHint("Opens the ramp editor")
            .accessibilityIdentifier("ramp.curve")
        }
    }
}

// MARK: - My ramps

struct RampMySection: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Binding var note: RampNote?
    var onEdit: (String) -> Void
    var onRename: (Profile) -> Void
    var onShare: (Profile) -> Void
    var onImport: () -> Void

    var body: some View {
        let store = ProfilesHub.store(for: model)
        let mine = store.profiles.filter { $0.ramp != nil }
        TSectionLabel(text: "My ramps")
        TCard {
            if mine.isEmpty {
                Text("Ramps you make or arm are saved here with their profile.")
                    .font(theme.type.callout).foregroundStyle(theme.palette.textSecondary)
                    .environment(\.screenMode, .ritual)
            } else {
                ForEach(mine) { p in row(p, store: store) }
            }
            if let note, note.place == .mine { RampNoteView(note: note) { self.note = nil } }
            TButton("New custom ramp", systemImage: "plus", fullWidth: true) { create(store) }
                .accessibilityIdentifier("ramp.new")
            TButton("Import a ramp", systemImage: "square.and.arrow.down", fullWidth: true) { onImport() }
                .accessibilityHint("Paste a link or choose a file. You preview it before saving.")
                .accessibilityIdentifier("ramp.import")
        }
    }

    private func row(_ p: Profile, store: ProfileStore) -> some View {
        let celsius = model.units == .celsius
        let slots = (0..<store.limits.slotCount).filter { store.boundProfile(slot: $0)?.id == p.id }.map { "Slot \($0 + 1)" }
        return HStack(spacing: Space.s) {
            Button { onEdit(p.id) } label: {
                VStack(alignment: .leading, spacing: theme.space.captionGap) {
                    Text(p.name).font(theme.type.headline).foregroundStyle(theme.palette.textPrimary)
                    if let r = p.ramp {
                        Text(ProfileFormat.rampSummary(r, celsius: celsius))
                            .font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
                    }
                    if !slots.isEmpty {
                        Text("Follows " + slots.joined(separator: ", "))
                            .font(theme.type.caption).foregroundStyle(theme.palette.accentText)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .buttonStyle(TTapStyle())
            Menu {
                Button("Edit curve", systemImage: "slider.horizontal.3") { onEdit(p.id) }
                Button("Duplicate", systemImage: "plus.square.on.square") { duplicate(p, store: store) }
                Button("Share…", systemImage: "square.and.arrow.up") { onShare(p) }
                Button("Rename…", systemImage: "pencil") { onRename(p) }
                Button("Remove ramp", systemImage: "trash", role: .destructive) { remove(p, store: store) }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(theme.type.headline)
                    .foregroundStyle(theme.palette.textPrimary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Actions for \(p.name)")
        }
    }

    private func duplicate(_ p: Profile, store: ProfileStore) {
        if let d = store.duplicate(p.id) {
            note = RampNote(place: .mine, text: "Duplicated as \(d.name).", tone: .success)
        }
    }

    private func remove(_ p: Profile, store: ProfileStore) {
        guard var q = store.profile(id: p.id), let before = q.ramp else { return }
        q.ramp = nil
        store.save(q)
        let ramps = ProfilesHub.ramps(for: model)
        ramps.clearArmedRecord(forProfile: p.id)
        let id = p.id
        note = RampNote(place: .mine, text: "Removed the ramp from \(p.name). The profile is still in your library.", tone: .success) {
            if var r = store.profile(id: id) { r.ramp = before; store.save(r) }
        }
    }

    /// A new library profile that mirrors the active slot, with a starter curve, opened in the editor.
    private func create(_ store: ProfileStore) {
        let chip = model.device.activeProfile
        var p = store.newProfile()
        p.name = chip.name + " ramp"
        p.tempF = Double(chip.tempF)
        p.timeS = Double(chip.seconds)
        p.ramp = RampEditorScreen.starter(for: p)
        let v = store.save(p)
        guard v.isValid, let saved = store.profile(id: p.id), saved.ramp != nil else {
            note = RampNote(place: .mine, text: "Couldn't create a ramp from this slot's values.", tone: .error)
            return
        }
        FeedbackCenter.send(.confirmed)
        onEdit(saved.id)
    }
}

// MARK: - Slot bindings

struct RampSlotsSection: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Binding var note: RampNote?
    @State private var confirmReset = false

    var body: some View {
        let dev = model.device
        let store = ProfilesHub.store(for: model)
        let ramps = ProfilesHub.ramps(for: model)
        let locked = dev.phase.isRunning || !model.deviceAvailable
        let mine = store.profiles.filter { $0.ramp != nil }
        TSectionLabel(text: "Slot bindings")
        TCard {
            Text("A ramp runs on cycles that start on the slot it follows. Binding only tells Terpy which ramp to run; the slot on the device keeps its own temperature and time.")
                .font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(dev.profiles) { chip in
                slotRow(chip, store: store, ramps: ramps, mine: mine, locked: locked)
            }
            if dev.phase.isRunning { DisabledReason("Stop the cycle to change which ramp a slot follows.") }
            if let note, note.place == .slots { RampNoteView(note: note) { self.note = nil } }
            TButton("Reset ramp learning", systemImage: "arrow.uturn.backward", fullWidth: true) { confirmReset = true }
                .disabled(!model.deviceAvailable)
                .accessibilityHint("Forgets how ramps have been adjusting to this device. Profiles stay as they are.")
                .accessibilityIdentifier("ramp.resetLearning")
                .confirmationDialog("Reset ramp learning?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Reset", role: .destructive) { reset(ramps) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Ramps start learning this device's response again from the next cycle. Profiles and slots aren't changed.")
                }
        }
    }

    private func slotRow(_ chip: ProfileChip, store: ProfileStore, ramps: RampStore, mine: [Profile], locked: Bool) -> some View {
        let bound = store.boundProfile(slot: chip.id)
        let current = bound?.ramp != nil ? bound : nil
        return AdaptiveRow {
            VStack(alignment: .leading, spacing: theme.space.captionGap) {
                Text("Slot \(chip.id + 1) · \(chip.name)").font(theme.type.body).foregroundStyle(theme.palette.textPrimary)
                Text(current.map { "Follows \($0.name)" } ?? "No ramp")
                    .font(theme.type.caption).foregroundStyle(theme.palette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                ForEach(mine) { p in
                    Button {
                        store.bind(slot: chip.id, to: p.id)
                        note = RampNote(place: .slots, text: "Slot \(chip.id + 1) now follows \(p.name).", tone: .success)
                    } label: {
                        if current?.id == p.id { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                    }
                }
                if current != nil {
                    Button("No ramp", role: .destructive) {
                        store.bind(slot: chip.id, to: nil)
                        note = RampNote(place: .slots, text: "Slot \(chip.id + 1) has no ramp now. The ramp is still in My ramps.", tone: .success)
                    }
                }
            } label: {
                Label("Choose", systemImage: "chevron.up.chevron.down")
                    .font(theme.type.callout.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .disabled(locked || (mine.isEmpty && current == nil))
            .accessibilityLabel("Ramp for slot \(chip.id + 1)")
        }
    }

    private func reset(_ ramps: RampStore) {
        if ramps.resetMemory() {
            note = RampNote(place: .slots, text: "Ramp learning reset. Ramps probe this device again from the next cycle.", tone: .success)
            FeedbackCenter.send(.confirmed)
        } else {
            note = RampNote(place: .slots, text: "No device is known yet, so there is nothing to reset. Connect or use Demo first.", tone: .warning)
        }
    }
}

// MARK: - One-line hint (Dab)

/// "Ramp running: <name> · Stop ramp" / "Ramp armed: <name> · Disarm": the one line Dab keeps.
/// The action lives here, so nobody has to open Studio to stop what is changing their heat.
/// Shows nothing when no ramp is armed or running.
struct RampHintLine: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let ramps = ProfilesHub.ramps(for: model)
        if let active = ramps.active {
            row(text: "Ramp running: \(active.profileName)", action: "Stop ramp") { ramps.cancel() }
        } else if let next = ramps.nextRamp {
            row(text: "Ramp armed: \(next.name)", action: "Disarm") { ramps.disarm() }
        }
    }

    private func row(text: String, action: String, run: @escaping () -> Void) -> some View {
        HStack(spacing: Space.s) {
            Image(systemName: "chart.line.uptrend.xyaxis")
                .foregroundStyle(theme.palette.accentText)
                .accessibilityHidden(true)
            Text(text)
                .font(theme.type.callout.weight(.semibold))
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(2)
            Spacer(minLength: Space.s)
            Button(action: run) {
                Text(action)
                    .font(theme.type.caption.weight(.bold))
                    .foregroundStyle(theme.palette.accentText)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TTapStyle())
            .accessibilityIdentifier("ramp.inlineAction")
            .accessibilityHint("\(action) without leaving this screen")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ramp.hint")
    }
}
