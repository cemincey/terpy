import SwiftUI
import TerpyKit
import UniformTypeIdentifiers

/// Profile library (§7.6): search, tags, favorites, rename, duplicate, reorder, delete with undo,
/// JSON import/export through the share sheet, and the way into Presets, Device Slots and Slot Sets.
struct ProfilesView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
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
        TScreen(id: "profiles", title: "Profiles", subtitle: "\(store.profiles.count) in your library", showsNavBar: true, mode: .laboratory) {
            AdaptiveRow {
                NavigationLink { PresetsView() } label: { hubTile("Presets", "sparkles.rectangle.stack") }
                NavigationLink { DeviceSlotsView() } label: { hubTile("Device slots", "square.grid.2x2") }
                NavigationLink { SlotSetsView() } label: { hubTile("Slot sets", "square.stack.3d.up") }
            }
            .buttonStyle(TTapStyle())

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
                    ProfileRowView(profile: profile, celsius: celsius)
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
            ToolbarItemGroup(placement: .topBarTrailing) {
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

    private func hubTile(_ title: String, _ icon: String) -> some View {
        VStack(spacing: theme.space.captionGap) {
            Image(systemName: icon).font(theme.type.headline.weight(theme.symbolWeight)).foregroundStyle(theme.palette.accentText)
            Text(title).font(theme.type.caption.weight(.semibold)).foregroundStyle(theme.palette.textPrimary)
                .multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 72)
        .padding(.vertical, Space.s)
        .themedSurface(.control)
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
