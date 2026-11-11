import Foundation

/// The JSON file the profile library exports and imports through the share sheet (§7.6).
/// Import also accepts a bare `[Profile]` array or a single `Profile`.
public struct ProfileLibraryDocument: Sendable, Equatable, Codable {
    public static let kindMarker = "terpy.profiles"
    public static let currentVersion = 1

    public var kind: String
    public var version: Int
    public var exportedAt: Date
    public var profiles: [Profile]
    public var slotSets: [SlotSet]

    public init(exportedAt: Date, profiles: [Profile], slotSets: [SlotSet] = []) {
        self.kind = Self.kindMarker
        self.version = Self.currentVersion
        self.exportedAt = exportedAt
        self.profiles = profiles
        self.slotSets = slotSets
    }

    enum CodingKeys: String, CodingKey { case kind, version, exportedAt, profiles, slotSets }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? Self.kindMarker
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date(timeIntervalSince1970: 0)
        profiles = try c.decode([Profile].self, forKey: .profiles)
        slotSets = try c.decodeIfPresent([SlotSet].self, forKey: .slotSets) ?? []
    }
}

public enum ProfileLibraryError: Error, Sendable, Equatable {
    case notAProfileFile
    case newerVersion(Int)
    case empty
}

/// What an import would add, after clamping each profile to the device (§7.4/§7.6).
public struct ProfileImportResult: Sendable, Equatable {
    public let profiles: [Profile]
    public let slotSets: [SlotSet]
    /// Profiles whose values were clamped, by (new) id.
    public let clampedIds: [String]
    /// Profiles rejected (NaN, empty name …), by their name in the file.
    public let rejectedNames: [String]
}

/// Pure library operations used by the app's `ProfileStore` (search, tags, names, import/export).
public enum ProfileLibraryOps {

    // MARK: Search

    /// Case- and diacritic-insensitive match on name, tags and notes; optional tag and favorites filters.
    public static func filter(_ profiles: [Profile], query: String, tag: String? = nil,
                              favoritesOnly: Bool = false) -> [Profile] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return profiles.filter { p in
            if favoritesOnly && !p.favorite { return false }
            if let tag, !p.tags.contains(where: { same($0, tag) }) { return false }
            guard !q.isEmpty else { return true }
            return contains(p.name, q) || p.tags.contains { contains($0, q) } || contains(p.notes, q)
        }
    }

    /// Every user tag in the library, sorted, without the internal `preset:` markers.
    public static func allTags(_ profiles: [Profile]) -> [String] {
        var seen: [String: String] = [:]
        for p in profiles {
            for t in p.tags where !t.hasPrefix("preset:") {
                let k = t.lowercased()
                if seen[k] == nil { seen[k] = t }
            }
        }
        return seen.values.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Normalizes a tag list: trimmed, non-empty, de-duplicated (case-insensitive), ≤ 24 characters each.
    public static func cleanTags(_ tags: [String]) -> [String] {
        var out: [String] = []
        for raw in tags {
            let t = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
            if t.isEmpty || out.contains(where: { same($0, t) }) { continue }
            out.append(t)
        }
        return out
    }

    // MARK: Names

    /// A name that doesn't collide with `existing` and still fits the device's 16-byte limit:
    /// "Name", "Name 2", "Name 3" … (the base is shortened to make room for the suffix).
    public static func uniqueName(_ base: String, existing: [String], maxBytes: Int = 16) -> String {
        let clean = ProfileName.sanitizedForWrite(base, maxBytes: maxBytes)
        let start = clean.isEmpty ? "Profile" : clean
        let taken = Set(existing.map { $0.lowercased() })
        if !taken.contains(start.lowercased()) { return start }
        var n = 2
        while n < 1000 {
            let suffix = " \(n)"
            let room = max(1, maxBytes - suffix.utf8.count)
            let candidate = ProfileName.sanitizedForWrite(start, maxBytes: room) + suffix
            if !taken.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
        return start
    }

    /// Duplicate with a unique "… copy"-style name that fits the device.
    public static func duplicate(_ p: Profile, existing: [Profile], newId: String = UUID().uuidString, at date: Date) -> Profile {
        var d = p.duplicated(newId: newId, at: date)
        d.name = uniqueName(p.name, existing: existing.map(\.name))
        return d
    }

    // MARK: Order

    /// Moves the items at `offsets` to `destination` (SwiftUI `onMove` semantics), pure.
    public static func move<T>(_ items: [T], fromOffsets offsets: IndexSet, toOffset destination: Int) -> [T] {
        var out = items
        let moving = offsets.sorted().filter { $0 >= 0 && $0 < items.count }.map { items[$0] }
        for i in offsets.sorted(by: >) where i >= 0 && i < out.count { out.remove(at: i) }
        let before = offsets.filter { $0 < destination }.count
        let at = min(max(destination - before, 0), out.count)
        out.insert(contentsOf: moving, at: at)
        return out
    }

    // MARK: Export / import

    public static func export(_ profiles: [Profile], slotSets: [SlotSet] = [], at date: Date) throws -> Data {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return try e.encode(ProfileLibraryDocument(exportedAt: date, profiles: profiles, slotSets: slotSets))
    }

    public static func decode(_ data: Data) throws -> ProfileLibraryDocument {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        if let doc = try? d.decode(ProfileLibraryDocument.self, from: data) {
            guard doc.kind == ProfileLibraryDocument.kindMarker else { throw ProfileLibraryError.notAProfileFile }
            guard doc.version <= ProfileLibraryDocument.currentVersion else { throw ProfileLibraryError.newerVersion(doc.version) }
            return doc
        }
        if let list = try? d.decode([Profile].self, from: data) {
            return ProfileLibraryDocument(exportedAt: Date(timeIntervalSince1970: 0), profiles: list)
        }
        if let one = try? d.decode(Profile.self, from: data) {
            return ProfileLibraryDocument(exportedAt: Date(timeIntervalSince1970: 0), profiles: [one])
        }
        throw ProfileLibraryError.notAProfileFile
    }

    /// Prepares an import: every profile gets a fresh id (no clashes with the library), a unique
    /// name, and values clamped to `limits`; invalid ones are left out. Slot sets are re-pointed at
    /// the new ids (assignments to profiles that didn't import are dropped).
    public static func prepareImport(_ doc: ProfileLibraryDocument, existing: [Profile], limits: ProfileLimits,
                                     at date: Date, makeId: () -> String = { UUID().uuidString }) throws -> ProfileImportResult {
        guard !doc.profiles.isEmpty || !doc.slotSets.isEmpty else { throw ProfileLibraryError.empty }
        var names = existing.map(\.name)
        var idMap: [String: String] = [:]
        var out: [Profile] = []
        var clamped: [String] = []
        var rejected: [String] = []
        for var p in doc.profiles {
            let old = p.id
            p.id = makeId()
            p.name = uniqueName(p.name, existing: names, maxBytes: limits.nameWriteMaxBytes)
            p.usageCount = max(0, p.usageCount)
            p.tags = cleanTags(p.tags)
            p.updatedAt = date
            if let r = p.ramp {
                let v = r.validated(limits: limits)
                p.ramp = v.isValid ? v.curve : nil
            }
            let v = ProfileValidator.validate(p, limits: limits)
            guard v.isValid else { rejected.append(p.name); continue }
            if v.wasClamped { clamped.append(p.id) }
            idMap[old] = p.id
            names.append(v.profile.name)
            out.append(v.profile)
        }
        let sets = doc.slotSets.map { s -> SlotSet in
            SlotSet(id: makeId(), name: s.name,
                    assignments: s.assignments.compactMap { a in idMap[a.profileId].map { SlotSet.Assignment(slot: a.slot, profileId: $0) } })
        }
        return ProfileImportResult(profiles: out, slotSets: sets, clampedIds: clamped, rejectedNames: rejected)
    }

    // MARK: Helpers

    static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    static func contains(_ s: String, _ q: String) -> Bool {
        s.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}

/// Library delete with undo (§7.6): remembers what was removed and where.
public struct ProfileUndoDelete: Sendable, Equatable {
    public let profile: Profile
    public let index: Int
    public init(profile: Profile, index: Int) {
        self.profile = profile
        self.index = index
    }

    /// Puts the profile back at its old position (or the end if the list got shorter).
    public func restore(into profiles: [Profile]) -> [Profile] {
        guard !profiles.contains(where: { $0.id == profile.id }) else { return profiles }
        var out = profiles
        out.insert(profile, at: min(max(index, 0), out.count))
        return out
    }
}
