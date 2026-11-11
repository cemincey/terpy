import Foundation
import TerpyKit

/// Care data on disk (§7.10 Care): reminder rule + baseline, parts, maintenance log, battery
/// history, and tolerance breaks, as one JSON file in Application Support/Terpy/Care.json.
/// Small and append-mostly, so a file beats a SwiftData container here; it is in every backup.
struct CareFileContents: Codable, Equatable {
    var care = CareState()
    var breaks: [ToleranceBreak] = []

    init(care: CareState = CareState(), breaks: [ToleranceBreak] = []) {
        self.care = care
        self.breaks = breaks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        care = (try? c.decodeIfPresent(CareState.self, forKey: .care)) ?? CareState()
        breaks = (try? c.decodeIfPresent([ToleranceBreak].self, forKey: .breaks)) ?? []
    }
}

enum CareFile {
    static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Terpy/Care.json")
    }

    static func load() -> CareFileContents {
        guard let data = try? Data(contentsOf: url) else { return CareFileContents() }
        return (try? BackupCodec.makeDecoder().decode(CareFileContents.self, from: data)) ?? CareFileContents()
    }

    static func save(_ contents: CareFileContents) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try BackupCodec.makeEncoder().encode(contents)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func delete() { try? FileManager.default.removeItem(at: url) }
}
