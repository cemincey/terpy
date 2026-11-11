import Foundation

// Compiled into BOTH the app and the TerpyWidgets extension (project.yml).

/// Finds the shared App Group container at runtime (§4).
///
/// Sideload tools rewrite App Group IDs (Sideloadly/AltStore/SideStore append a team ID or
/// re-register the group), so a hard-coded ID would silently miss. Candidates, in order:
/// 1. `com.apple.security.application-groups` from this bundle's `embedded.mobileprovision`
///    (what the signer actually granted),
/// 2. `ALTAppGroups` (AltStore/SideStore write the rewritten IDs here),
/// 3. `TerpyAppGroupID` from Info.plist (the ID we asked for; set in Config/*-Info.plist).
/// The first one whose container exists and is writable wins. No container → `nil`, and callers
/// degrade: the app keeps working, widgets show a "Open Terpy" placeholder.
enum AppGroup {
    static let infoPlistKey = "TerpyAppGroupID"

    /// Resolved once per process.
    private static let resolved: (id: String, url: URL)? = resolveWithID()

    /// `<group container>/Library/Application Support/Terpy`, or nil when there is no usable group.
    static var containerURL: URL? { resolved?.url }

    static var isAvailable: Bool { resolved != nil }

    /// The group ID that resolved (for Settings / diagnostics), or nil.
    static var resolvedID: String? { resolved?.id }

    static func candidates(bundle: Bundle = .main) -> [String] {
        var out: [String] = []
        if let profile = ProvisioningProfile.load(bundle: bundle) { out += profile.appGroups }
        if let alt = bundle.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] { out += alt }
        if let id = bundle.object(forInfoDictionaryKey: infoPlistKey) as? String,
           !id.isEmpty, !id.contains("$(") { out.append(id) }
        var seen = Set<String>()
        return out.filter { !$0.contains("*") && seen.insert($0).inserted }
    }

    private static func resolveWithID() -> (id: String, url: URL)? {
        let fm = FileManager.default
        for id in candidates() {
            guard let url = fm.containerURL(forSecurityApplicationGroupIdentifier: id) else { continue }
            let dir = url.appendingPathComponent("Library/Application Support/Terpy", isDirectory: true)
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                return (id, dir)
            } catch {
                continue
            }
        }
        return nil
    }
}

/// The parts of `embedded.mobileprovision` Terpy cares about: signing expiry (§4: "Signing
/// expires in N days") and the App Groups the signer granted.
///
/// The file is a CMS (PKCS#7) envelope around an XML plist; we cut the plist out by its
/// `<?xml` … `</plist>` markers instead of verifying the signature (we only read it).
struct ProvisioningProfile: Sendable, Equatable {
    var name: String?
    var teamName: String?
    var creationDate: Date?
    var expirationDate: Date?
    var appGroups: [String]
    var bundleIdentifier: String?

    static func load(bundle: Bundle = .main) -> ProvisioningProfile? {
        let url = bundle.bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return parse(data)
    }

    static func parse(_ data: Data) -> ProvisioningProfile? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return nil }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: xml, format: nil) as? [String: Any]
        else { return nil }
        let ents = plist["Entitlements"] as? [String: Any] ?? [:]
        let appID = ents["application-identifier"] as? String
        let prefix = (plist["ApplicationIdentifierPrefix"] as? [String])?.first
        var bundleID: String? = appID
        if let appID, let prefix, appID.hasPrefix(prefix + ".") { bundleID = String(appID.dropFirst(prefix.count + 1)) }
        return ProvisioningProfile(
            name: plist["Name"] as? String,
            teamName: plist["TeamName"] as? String,
            creationDate: plist["CreationDate"] as? Date,
            expirationDate: plist["ExpirationDate"] as? Date,
            appGroups: ents["com.apple.security.application-groups"] as? [String] ?? [],
            bundleIdentifier: bundleID
        )
    }

    /// Whole days left (floor), negative once expired.
    func daysLeft(now: Date = Date()) -> Int? {
        guard let expirationDate else { return nil }
        return Int((expirationDate.timeIntervalSince(now) / 86_400).rounded(.down))
    }
}
