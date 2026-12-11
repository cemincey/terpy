import SwiftUI
import TerpyKit
import UniformTypeIdentifiers

/// Profile library (§7.6): search, tags, favorites, rename, duplicate, reorder, delete with undo,
/// JSON import/export through the share sheet, and the way into Presets, Device Slots and Slot Sets.
struct ProfilesView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    /// True on the Profiles tab root (Heat segment): gear instead of a back bar, and the tab's
    /// `screen.studio` marker so `-screen studio` keeps resolving.
    @Environment(\.profilesTabRoot) private var tabRoot
    @State private var importing = false
    @State private var reordering = false
    @State private var renaming: Profile?
    @State private var renameText = ""
    @State private var writeTarget: Profile?
    @State private var creating = false
    @State private var newDraft = Profile(name: "New profile", tempF: 500, timeS: 40)

    var body: some View {
        let store = ProfilesHub.store(for: model)
        @Bindable var bindable = store
        let p = theme.palette
        let celsius = model.units == .celsius
        let list = store.filtered
        TScreen(id: tabRoot ? "studio" : "profiles", title: "Profiles", subtitle: "\(store.profiles.count) in your library",
                showsNavBar: !tabRoot, showsGear: tabRoot, mode: .laboratory) {
            ProfileSlotRack()
            PresetShelf()

            HStack(spacing: Space.s) {
                HStack(spacing: Space.s) {
                    Image(systemName: "magnifyingglass").foregroundStyle(p.textSecondary)
                    TextField("Search names, tags, notes", text: $bindable.query)
                        .font(theme.type.body)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("profileSearch")
                    if !store.query.isEmpty {
                        Button { store.query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(p.textSecondary)
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                            .buttonStyle(TTapStyle()).accessibilityLabel("Clear search")
                    }
                }
                .padding(.horizontal, Space.m)
                .frame(minHeight: 44)
                .themedSurface(.control)

                if tabRoot {
                    // The tab root hides the navigation bar, so the library menu sits by the search.
                    libraryMenu(store)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .accessibilityIdentifier("profiles.libraryActions")
                }
            }

            ScrollView(.horizontal) {
                HStack(spacing: Space.s) {
                    TButton("Favorites", systemImage: "star.fill", kind: .chip, isSelected: store.favoritesOnly) {
                        store.favoritesOnly.toggle()
                    }
                    ForEach(store.allTags, id: \.self) { tag in
                        TButton(tag, kind: .chip, isSelected: store.tagFilter == tag) {
                            store.tagFilter = store.tagFilter == tag ? nil : tag
                        }
                    }
                }
                .padding(.vertical, Space.xs)
            }
            .scrollIndicators(.hidden)

            if store.profiles.isEmpty {
                TCard {
                    if theme.plate != nil { AlchemyArtView(.sigil) }
                    Text(theme.plate != nil ? "Your library is empty · prima materia" : "Your library is empty")
                        .font(theme.plate != nil ? theme.type.title : theme.type.headline).foregroundStyle(p.textPrimary)
                    Text("Start from a preset, make your own, or import a Terpy profiles file. Profiles live in Terpy; write any of them to one of the device's 4 slots.")
                        .font(theme.type.callout).foregroundStyle(p.textSecondary)
                    NavigationLink { PresetsView() } label: {
                        Label("Browse presets", systemImage: "sparkles.rectangle.stack")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(TButtonStyle(kind: .primary))
                }
                .environment(\.screenMode, .ritual)
            } else if list.isEmpty {
                TCard {
                    Text("No profiles match.").font(theme.type.callout).foregroundStyle(p.textSecondary)
                    TButton("Clear search and filters", systemImage: "xmark.circle", fullWidth: true) {
                        store.query = ""
                        store.favoritesOnly = false
                        store.tagFilter = nil
                    }
                }
                .environment(\.screenMode, .ritual)
            }

            ForEach(list) { profile in
                NavigationLink { ProfileEditorView(profile: profile, isNew: false) } label: {
                    ProfileRowView(profile: profile, celsius: celsius, slot: boundSlot(profile.id, store: store))
                }
                .buttonStyle(TTapStyle())
                .draggable(profile.id)
                .contextMenu {
                    Button { store.toggleFavorite(profile.id) } label: {
                        Label(profile.favorite ? "Unfavorite" : "Favorite", systemImage: profile.favorite ? "star.slash" : "star")
                    }
                    Button { renameText = profile.name; renaming = profile } label: { Label("Rename", systemImage: "pencil") }
                    Button { store.duplicate(profile.id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    Button { writeTarget = profile } label: {
                        Label(model.deviceAvailable ? "Write to slot…" : "Write to slot… (connect first)",
                              systemImage: "square.and.arrow.down")
                    }
                    .disabled(!model.deviceAvailable)
                    Button { store.saveAsPreset(profile.id) } label: { Label("Save as preset", systemImage: "sparkles") }
                    if let data = try? store.exportData([profile]) {
                        ShareLink(item: ProfileExportFile(data: data), preview: SharePreview(profile.name)) {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                    }
                    Divider()
                    Button(role: .destructive) { store.delete(profile.id) } label: { Label("Delete", systemImage: "trash") }
                }
                .accessibilityAction(named: "Delete") { store.delete(profile.id) }
                .accessibilityAction(named: "Duplicate") { store.duplicate(profile.id) }
            }
        }
        .animation(theme.spring, value: store.notice)   // honors Reduce Motion
        // Results and Undo sit at the bottom, on screen however far the list is scrolled.
        .safeAreaInset(edge: .bottom, spacing: 0) { ProfileNoticeBanner(store: store) }
        .toolbar {
            // Pushed: in the navigation bar. On the Profiles tab root the bar is hidden, so the same
            // menu sits next to the search field instead.
            ToolbarItemGroup(placement: .topBarTrailing) {
                libraryMenu(store)
            }
        }
        .navigationDestination(isPresented: $creating) { ProfileEditorView(profile: newDraft, isNew: true) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { store.importFile(url) }
        }
        .alert("Rename profile", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
                .font(theme.type.body)
            Button("Save") { if let r = renaming { store.rename(r.id, to: renameText) }; renaming = nil }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Up to 16 bytes are stored on the device.")
        }
        .confirmationDialog("Write \(writeTarget?.name ?? "") to which slot?",
                            isPresented: Binding(get: { writeTarget != nil }, set: { if !$0 { writeTarget = nil } }),
                            titleVisibility: .visible) {
            ForEach(0..<4, id: \.self) { slot in
                Button(ProfileFormat.slotChoice(slot, device: model.device)) {
                    if let t = writeTarget { Task { await ProfilesHub.flow(for: model).begin(profile: t, slot: slot) } }
                    writeTarget = nil
                }
            }
        }
        .tSheet(isPresented: $reordering, title: "Reorder") { ProfileReorderList() }
    }

    /// New, import, export and reorder for the whole library.
    private func libraryMenu(_ store: ProfileStore) -> some View {
        Menu {
            Button { newDraft = store.newProfile(); creating = true } label: { Label("New profile", systemImage: "plus") }
            Button { importing = true } label: { Label("Import JSON…", systemImage: "square.and.arrow.down.on.square") }
            if let data = try? store.exportData() {
                ShareLink(item: ProfileExportFile(data: data), preview: SharePreview("Terpy Profiles")) {
                    Label("Export library", systemImage: "square.and.arrow.up")
                }
            }
            Button { reordering = true } label: { Label("Reorder", systemImage: "arrow.up.arrow.down") }
                .disabled(store.profiles.count < 2)
        } label: {
            Image(systemName: "plus.circle.fill").font(theme.type.headline)
        }
        .accessibilityLabel("Library actions")
    }

    private func boundSlot(_ id: String, store: ProfileStore) -> Int? {
        (0..<store.limits.slotCount).first { store.boundProfile(slot: $0)?.id == id }
    }
}

/// The device's four slots as a rack: colour, name, values, and the active slot marked.
private struct ProfileSlotRack: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var pickFor: Int?
    /// The slot being edited in place (tap a card). Editing never needs the slot selected.
    @State private var editSlot: Int?
    @State private var dropTarget: Int?

    var body: some View {
        let store = ProfilesHub.store(for: model)
        let flow = ProfilesHub.flow(for: model)
        let dev = model.device
        let celsius = model.units == .celsius
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                SectionLabel(text: "Device slots")
                Spacer(minLength: 0)
                NavigationLink { DeviceSlotsView() } label: {
                    Text("Manage").font(theme.type.caption.weight(.semibold))
                        .foregroundStyle(theme.palette.accentText)
                        .frame(minHeight: 44)
                }
                NavigationLink { SlotSetsView() } label: {
                    Text("Sets").font(theme.type.caption.weight(.semibold))
                        .foregroundStyle(theme.palette.accentText)
                        .frame(minHeight: 44)
                }
            }
            HStack(spacing: Space.s) {
                ForEach(dev.profiles) { chip in
                    Button { editSlot = chip.id } label: {
                        slotCard(chip, active: chip.id == dev.activeProfileID, celsius: celsius)
                    }
                    .buttonStyle(TTapStyle())
                    .accessibilityHint("Edit this slot's temperature and time. It does not need to be selected.")
                    .overlay {
                        if dropTarget == chip.id {
                            RoundedRectangle(cornerRadius: theme.shape.cardRadius, style: .continuous)
                                .stroke(theme.palette.accent, lineWidth: 3)
                        }
                    }
                    .dropDestination(for: String.self) { ids, _ in
                        guard let id = ids.first, let prof = store.profile(id: id) else { return false }
                        Task { await flow.begin(profile: prof, slot: chip.id) }
                        return true
                    } isTargeted: { on in
                        dropTarget = on ? chip.id : (dropTarget == chip.id ? nil : dropTarget)
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .tSheet(isPresented: Binding(get: { editSlot != nil }, set: { if !$0 { editSlot = nil } }),
                title: "Slot \((editSlot ?? 0) + 1)", scrolls: true) {
            SlotDirectEditView(
                slot: editSlot ?? 0,
                onChooseFromLibrary: {
                    let slot = editSlot
                    editSlot = nil
                    Task {
                        // Let the editor finish dismissing before the picker presents.
                        try? await Task.sleep(for: .milliseconds(450))
                        pickFor = slot
                    }
                }) { editSlot = nil }
        }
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
            Text("You'll see every change before anything is written. Dragging a library cartridge onto a slot does the same.")
        }
    }

    private func slotCard(_ chip: ProfileChip, active: Bool, celsius: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(spacing: Space.xs) {
                Text("\(chip.id + 1)")
                    .font(theme.type.caption.weight(.semibold))
                    .foregroundStyle(theme.palette.textSecondary)
                Spacer(minLength: 0)
                if active {
                    Image(systemName: "checkmark.circle.fill")
                        .font(theme.type.caption)
                        .foregroundStyle(theme.palette.accentText)
                        .accessibilityHidden(true)
                }
            }
            Capsule().fill(chip.color).frame(height: 3)
            Text(chip.name)
                .font(theme.type.caption.weight(.semibold))
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(ProfileFormat.temp(Double(chip.tempF), celsius: celsius))
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(Space.s)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .themedSurface(.control, state: active ? .selected : .raised)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Slot \(chip.id + 1)\(active ? ", active" : ""), \(chip.name), \(ProfileFormat.temp(Double(chip.tempF), celsius: celsius)), \(chip.seconds) seconds")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Built-in presets as a shelf, not a segmented control. Tapping opens the full preset page where
/// adding and slot writes stay explicit.
private struct PresetShelf: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = ProfilesHub.store(for: model)
        let celsius = model.units == .celsius
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                SectionLabel(text: "Presets")
                Spacer(minLength: 0)
                NavigationLink { PresetsView() } label: {
                    Text("All").font(theme.type.caption.weight(.semibold))
                        .foregroundStyle(theme.palette.accentText)
                        .frame(minHeight: 44)
                }
            }
            ScrollView(.horizontal) {
                HStack(spacing: Space.s) {
                    ForEach(store.builtInPresets) { preset in
                        NavigationLink { PresetsView() } label: {
                            PresetShelfCard(preset: preset, store: store, celsius: celsius)
                        }
                        .buttonStyle(TTapStyle())
                    }
                }
                .padding(.vertical, Space.xs)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct PresetShelfCard: View {
    @Environment(\.theme) private var theme
    var preset: Preset
    var store: ProfileStore
    var celsius: Bool

    var body: some View {
        let v = store.presetProfile(preset)
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(preset.name)
                .font(theme.type.headline)
                .foregroundStyle(theme.palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(ProfileFormat.summary(v.profile, celsius: celsius))
                .font(theme.type.caption)
                .foregroundStyle(theme.palette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if v.wasClamped {
                TBadge("Clamped", systemImage: "arrow.down.right.and.arrow.up.left", tone: .warning)
            }
        }
        .padding(Space.m)
        .frame(width: 156, alignment: .leading)
        .themedSurface(.control)
        .accessibilityElement(children: .combine)
    }
}

/// Drag-to-reorder list (a real `List` in edit mode, inside a sheet).
struct ProfileReorderList: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model

    var body: some View {
        let store = ProfilesHub.store(for: model)
        List {
            ForEach(store.profiles) { p in
                Text(p.name).font(theme.type.callout).foregroundStyle(theme.palette.textPrimary)
                    .listRowBackground(Color.clear)
            }
            .onMove { from, to in store.move(fromOffsets: from, toOffset: to) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, .constant(.active))
    }
}
