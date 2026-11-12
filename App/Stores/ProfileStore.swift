import Foundation
import Observation
import SwiftUI
import TerpyKit
import UniformTypeIdentifiers

/// The profile library (§7.6), user presets (§7.4), slot sets, and which library profile each
/// device slot holds ("ramp follows the slot", the Home chips, the Terpy-enhanced badge).
///
/// Library values are always clamped to the device limits before they're kept (`limits`, built
/// from M1's policy + the user's warn limit). Nothing here talks to the device: slot writes go
/// through `SlotSyncFlow` (diff → confirm → backup → write → verify).
@MainActor
@Observable
final class ProfileStore {

    struct Notice: Identifiable, Equatable {
        let id = UUID()
        let text: String
        var canUndo = false
    }

    // MARK: State

    private(set) var profiles: [Profile] = []
    private(set) var userPresets: [Preset] = []
    private(set) var slotSets: [SlotSet] = []
    /// deviceKey → slot → library profile id.
    private(set) var bindings: [String: [Int: String]] = [:]
    private(set) var notice: Notice?
    private(set) var lastDeleted: ProfileUndoDelete?

    // Search / filters (library screen).
    var query = ""
    var tagFilter: String?
    var favoritesOnly = false

    @ObservationIgnored let archive: ProfileArchive
    @ObservationIgnored private weak var device: DeviceStore?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    init(archive: ProfileArchive, device: DeviceStore) {
        self.archive = archive
        self.device = device
        reload()
    }

    func reload() {
        profiles = archive.loadAll(Profile.self, kind: .profile)
        userPresets = archive.loadAll(Preset.self, kind: .preset)
        slotSets = archive.loadAll(SlotSet.self, kind: .slotSet)
        bindings = archive.load(SlotBindings.self, kind: .meta, id: "bindings")?.map ?? [:]
    }

    // MARK: Limits

    /// The limits every profile, preset and ramp is clamped to (§7.4, §12.1).
    var limits: ProfileLimits {
        ProfileLimits.device(warnTempF: device?.heat.warnLimitF ?? HeatControlRules.defaultWarnLimitF,
                             neverExceedF: device?.heat.neverExceedF)
    }

    // MARK: Queries

    var filtered: [Profile] {
        ProfileLibraryOps.filter(profiles, query: query, tag: tagFilter, favoritesOnly: favoritesOnly)
    }

    var allTags: [String] { ProfileLibraryOps.allTags(profiles) }

    func profile(id: String) -> Profile? { profiles.first { $0.id == id } }

    var builtInPresets: [Preset] { BuiltInPresets.all }

    /// A preset as a clamped library profile (the Presets screen shows the clamps as badges).
    func presetProfile(_ preset: Preset) -> ProfileValidation {
        preset.makeProfile(id: "preset-" + preset.id, limits: limits, at: Date())
    }

    // MARK: Library CRUD

    /// Validates, clamps and saves (same id). Returns the validation so the editor can show what was clamped.
    @discardableResult
    func save(_ input: Profile) -> ProfileValidation {
        var p = input
        p.tags = ProfileLibraryOps.cleanTags(p.tags)
        if let r = p.ramp {
            let v = r.snapped().validated(limits: limits)
            p.ramp = v.isValid && v.curve.keyframes.count >= 2 ? v.curve : nil
        }
        let v = ProfileValidator.validate(p, limits: limits)
        guard v.isValid else { return v }
        var out = v.profile
        out.updatedAt = Date()
        if let i = profiles.firstIndex(where: { $0.id == out.id }) {
            profiles[i] = out
            archive.save(out, kind: .profile, id: out.id, sortIndex: i)
        } else {
            out.name = ProfileLibraryOps.uniqueName(out.name, existing: profiles.map(\.name), maxBytes: limits.nameWriteMaxBytes)
            if out.createdAt.timeIntervalSince1970 == 0 { out.createdAt = Date() }
            profiles.append(out)
            archive.save(out, kind: .profile, id: out.id, sortIndex: profiles.count - 1)
        }
        return v   // carries the clamps; the saved copy is `profile(id:)`
    }

    func newProfile() -> Profile {
        let name = ProfileLibraryOps.uniqueName("New profile", existing: profiles.map(\.name))
        return Profile(name: name, tempF: 500, timeS: 40, createdAt: Date())
    }

    /// Adds a preset to the library as a new profile (clamped). Returns it.
    @discardableResult
    func addFromPreset(_ preset: Preset) -> Profile? {
        var p = presetProfile(preset).profile
        p.id = UUID().uuidString
        p.createdAt = Date()
        let v = save(p)
        guard v.isValid else { return nil }
        show("Added \(preset.name) to the library\(v.wasClamped ? " (clamped to your device)" : "").")
        return profiles.last
    }

    func rename(_ id: String, to name: String) {
        guard var p = profile(id: id) else { return }
        let clean = ProfileName.sanitizedForWrite(name, maxBytes: limits.nameWriteMaxBytes)
        guard !clean.isEmpty else { return }
        p.name = clean
        save(p)
    }

    @discardableResult
    func duplicate(_ id: String) -> Profile? {
        guard let p = profile(id: id) else { return nil }
        let d = ProfileLibraryOps.duplicate(p, existing: profiles, at: Date())
        profiles.append(d)
        archive.save(d, kind: .profile, id: d.id, sortIndex: profiles.count - 1)
        show("Duplicated as \(d.name).")
        return d
    }

    func toggleFavorite(_ id: String) {
        guard var p = profile(id: id) else { return }
        p.favorite.toggle()
        save(p)
    }

    /// Delete with undo (§7.6): the profile stays recoverable until the next delete.
    func delete(_ id: String) {
        guard let i = profiles.firstIndex(where: { $0.id == id }) else { return }
        let p = profiles.remove(at: i)
        lastDeleted = ProfileUndoDelete(profile: p, index: i)
        archive.remove(kind: .profile, id: id)
        archive.saveOrdered(profiles, kind: .profile)
        show("Deleted \(p.name).", canUndo: true)
    }

    func undoDelete() {
        guard let u = lastDeleted else { return }
        profiles = u.restore(into: profiles)
        archive.saveOrdered(profiles, kind: .profile)
        lastDeleted = nil
        show("Restored \(u.profile.name).")
    }

    func move(fromOffsets: IndexSet, toOffset: Int) {
        profiles = ProfileLibraryOps.move(profiles, fromOffsets: fromOffsets, toOffset: toOffset)
        archive.saveOrdered(profiles, kind: .profile)
    }

    func recordUse(_ id: String) {
        guard var p = profile(id: id) else { return }
        p.recordUse(at: Date())
        if let i = profiles.firstIndex(where: { $0.id == id }) {
            profiles[i] = p
            archive.save(p, kind: .profile, id: p.id, sortIndex: i)
        }
    }

    // MARK: User presets

    /// "Save as preset" (§7.4: users can save their own presets).
    func saveAsPreset(_ profileID: String) {
        guard let p = profile(id: profileID) else { return }
        let preset = Preset(id: "user-" + UUID().uuidString, name: p.name, targetF: p.tempF, durationS: p.timeS,
                            ramp: p.ramp, lightingPresetId: p.lightingPresetId, intent: p.notes.isEmpty ? nil : p.notes)
        userPresets.append(preset)
        archive.save(preset, kind: .preset, id: preset.id, sortIndex: userPresets.count - 1)
        show("Saved \(p.name) as a preset.")
    }

    func deleteUserPreset(_ id: String) {
        userPresets.removeAll { $0.id == id }
        archive.remove(kind: .preset, id: id)
    }

    // MARK: Slot sets

    func saveSlotSet(_ s: SlotSet) {
        var set = s
        set.name = set.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if set.name.isEmpty { set.name = "Slot set" }
        set.assignments = set.assignments.filter { (0..<limits.slotCount).contains($0.slot) && profile(id: $0.profileId) != nil }
        if let i = slotSets.firstIndex(where: { $0.id == set.id }) { slotSets[i] = set } else { slotSets.append(set) }
        archive.saveOrdered(slotSets, kind: .slotSet)
    }

    func deleteSlotSet(_ id: String) {
        slotSets.removeAll { $0.id == id }
        archive.remove(kind: .slotSet, id: id)
    }

    // MARK: Slot bindings

    /// The library profile written to `slot` on the current device (nil = unknown / device's own).
    func boundProfile(slot: Int) -> Profile? {
        guard let key = device?.profileDeviceKey, let id = bindings[key]?[slot] else { return nil }
        return profile(id: id)
    }

    func bind(slot: Int, to profileID: String?) {
        guard let key = device?.profileDeviceKey else { return }
        var m = bindings[key] ?? [:]
        m[slot] = profileID
        bindings[key] = m
        archive.save(SlotBindings(map: bindings), kind: .meta, id: "bindings")
    }

    /// After a verified write: the slot holds this profile now; count a use.
    func noteWritten(_ profileID: String, slot: Int) {
        bind(slot: slot, to: profileID)
        recordUse(profileID)
    }

    // MARK: Import / export (share sheet)

    func exportData(_ only: [Profile]? = nil) throws -> Data {
        try ProfileLibraryOps.export(only ?? profiles, slotSets: only == nil ? slotSets : [], at: Date())
    }

    /// Imports a JSON file picked with the document picker (security-scoped URL).
    func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let doc = try ProfileLibraryOps.decode(data)
            let r = try ProfileLibraryOps.prepareImport(doc, existing: profiles, limits: limits, at: Date())
            for p in r.profiles { profiles.append(p) }
            archive.saveOrdered(profiles, kind: .profile)
            for s in r.slotSets { slotSets.append(s) }
            if !r.slotSets.isEmpty { archive.saveOrdered(slotSets, kind: .slotSet) }
            var parts = ["Imported \(r.profiles.count) profile\(r.profiles.count == 1 ? "" : "s")"]
            if !r.slotSets.isEmpty { parts.append("\(r.slotSets.count) slot set\(r.slotSets.count == 1 ? "" : "s")") }
            if !r.clampedIds.isEmpty { parts.append("\(r.clampedIds.count) clamped to your device") }
            if !r.rejectedNames.isEmpty { parts.append("skipped \(r.rejectedNames.joined(separator: ", "))") }
            show(parts.joined(separator: " · ") + ".")
        } catch ProfileLibraryError.newerVersion(let v) {
            show("That file is from a newer Terpy (format \(v)). Update Terpy to import it.")
        } catch {
            show("That file isn't a Terpy profile export.")
        }
    }

    // MARK: Notices

    func show(_ text: String, canUndo: Bool = false) {
        notice = Notice(text: text, canUndo: canUndo)
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(canUndo ? 8 : 4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    func dismissNotice() { notice = nil }
}

/// Persisted slot bindings (deviceKey → slot → profile id).
struct SlotBindings: Codable {
    var map: [String: [Int: String]]
}

/// The library as a share-sheet file ("Terpy Profiles.json").
struct ProfileExportFile: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { $0.data }
            .suggestedFileName("Terpy Profiles.json")
    }
}

/// One shared instance per app (like `FaceoffHub`): the library, the slot-write flow and the ramp
/// runner. Started from Home's `.task` at launch so "ramp follows the slot" works from the first cycle.
@MainActor
enum ProfilesHub {
    private static var profileStore: ProfileStore?
    private static var slotFlow: SlotSyncFlow?
    private static var rampStore: RampStore?

    static func store(for model: AppModel) -> ProfileStore {
        if let profileStore { return profileStore }
        let s = ProfileStore(archive: ProfileArchive(inMemory: model.screenshotMode), device: model.device)
        profileStore = s
        return s
    }

    static func flow(for model: AppModel) -> SlotSyncFlow {
        if let slotFlow { return slotFlow }
        let f = SlotSyncFlow(device: model.device, profiles: store(for: model))
        slotFlow = f
        return f
    }

    static func ramps(for model: AppModel) -> RampStore {
        if let rampStore { return rampStore }
        let r = RampStore(device: model.device, profiles: store(for: model))
        rampStore = r
        return r
    }

    /// Creates everything (idempotent).
    static func start(_ model: AppModel) {
        _ = ramps(for: model)
        _ = flow(for: model)
    }
}
