import Foundation
import Observation
import TerpyKit

/// Where the N4 Progression and N5 House archives live: JSON files under Application Support/Terpy,
/// written atomically (same approach as `CareFile`).
enum RewardsFile {
    static func url(_ name: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Terpy/\(name)")
    }

    static func load(_ name: String) -> Data? { try? Data(contentsOf: url(name)) }

    static func save(_ data: Data, name: String) throws {
        let target = url(name)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func delete(_ name: String) { try? FileManager.default.removeItem(at: url(name)) }
}

/// N4 Progression state: XP and level, the Daily and its streak, weekly quests, stickers and the cosmetic
/// collection (TerpyKit `ProgressionArchive`). Real data is saved to `Progression.json`; Demo mode and
/// screenshot mode work on a separate in-memory copy so virtual matches never touch the real record
/// (same split as `CareStore`).
///
/// This store has no screens. Nothing here starts heat or reads the device; XP is only ever paid by the
/// engine's technique, care and collection rules (§7).
@MainActor
@Observable
final class ProgressionStore {
    static let fileName = "Progression.json"

    private let model: AppModel
    private var real: ProgressionArchive
    private var demo: ProgressionArchive
    /// The file on disk couldn't be read (written by a newer app, or damaged): keep it untouched and
    /// run this launch from memory rather than overwrite it.
    @ObservationIgnored private var persistBlocked = false
    private(set) var saveError: String?
    /// The cosmetic catalog (`Cosmetics.json`, or the embedded defaults).
    let catalog: CosmeticCatalog

    init(model: AppModel) {
        self.model = model
        let catalog = Self.loadCatalog()
        self.catalog = catalog
        demo = ProgressionArchive(catalog: catalog)
        var loaded = ProgressionArchive(catalog: catalog)
        var blocked = false
        if !model.screenshotMode, let data = RewardsFile.load(Self.fileName) {
            do { loaded = try ProgressionArchive.decode(from: data) } catch { blocked = true }
        }
        real = loaded
        persistBlocked = blocked
        if !blocked {
            // Starter items added by an update are free for existing archives too. No XP or cycle
            // event is synthesized and no equipped item changes.
            Self.mergeStarters(into: &real, catalog: catalog)
            real.repairEquipped()
        }
    }

    private static func mergeStarters(into archive: inout ProgressionArchive, catalog: CosmeticCatalog) {
        for item in ProgressionArchive(catalog: catalog).owned where !archive.isOwned(item.id) {
            archive.owned.append(item)
        }
    }

    private static func loadCatalog() -> CosmeticCatalog {
        if let url = Bundle.main.url(forResource: "Cosmetics", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let c = try? JSONDecoder().decode(CosmeticCatalog.self, from: data), !c.items.isEmpty {
            return c
        }
        return .builtIn
    }

    // MARK: Which state

    var isDemo: Bool { model.device.isDemo || model.screenshotMode }

    /// The archive the screens read: the demo copy in Demo mode, else the real one.
    var archive: ProgressionArchive { isDemo ? demo : real }

    /// The real archive, for the backup (never the demo copy).
    var realArchive: ProgressionArchive { real }

    var calendar: Calendar { CareCalendar.gregorian(timeZone: .current) }

    /// Engine context, built fresh per call so the local day, tolerance breaks and roster are current.
    var context: ProgressionContext {
        ProgressionContext(calendar: calendar, breaks: M8Hub.care(model).breaks, catalog: catalog,
                           roster: FaceoffHub.store(for: model).roster,
                           requiredThemeIDs: ThemeID.allCases.map(\.rawValue),
                           clock: SystemClock(), clockOrigin: Date())
    }

    // MARK: Read helpers for the UI

    var xp: Int { archive.xp }
    var level: Int { archive.level }
    /// 0...1 through the current level (1 at the cap).
    var levelProgress: Double { LevelCurve.progress(forXP: archive.xp) }
    /// XP still needed for the next level; nil at the cap.
    var xpToNextLevel: Int? { LevelCurve.xpToNextLevel(forXP: archive.xp) }
    var title: String? { archive.lobbyTitle(catalog: catalog) }
    var owned: [OwnedCosmetic] { archive.owned }
    var ownedIDs: Set<String> { archive.ownedIDs }
    var equipped: EquippedCosmetics { archive.equipped }
    var earnedStickerIDs: Set<String> { archive.earnedStickerIDs }
    var streak: StreakState { archive.streak }
    var quests: QuestBoard { archive.quests }
    var stats: ProgressionStats { archive.stats }
    var dayKey: String { DayKey.key(Date(), calendar: calendar) }
    var isDailyCompletedToday: Bool { archive.daily.isCompleted(dayKey) }
    /// Matches still paid today (match XP and match Terps share the three-a-day limit).
    var paidMatchesLeftToday: Int {
        let counted = archive.dayLedger.dayKey == dayKey ? archive.dayLedger.matchesCounted : 0
        return Swift.max(0, XPRules.paidMatchesPerDay - counted)
    }

    func isOwned(_ id: String) -> Bool { archive.isOwned(id) }

    // MARK: Mutations (each persists the real archive)

    private func mutate<T>(_ body: (inout ProgressionArchive) -> T) -> T {
        if isDemo { return body(&demo) }
        let result = body(&real)
        persist()
        return result
    }

    /// App open / foreground: rotates the quest board, settles the streak (spending freezes).
    @discardableResult
    func appOpened() -> ProgressionResult {
        let ctx = context
        return mutate { $0.refresh(context: ctx) }
    }

    /// A finished Faceoff match (called by `RewardsCoordinator`).
    @discardableResult
    func applyMatch(_ summary: MatchSummary) -> ProgressionResult {
        let ctx = context
        return mutate { $0.applyMatch(summary, context: ctx) }
    }

    /// A logged care action (called by `RewardsCoordinator`).
    @discardableResult
    func applyCare(_ event: CareEvent) -> ProgressionResult {
        let ctx = context
        return mutate { $0.applyCare(event, context: ctx) }
    }

    /// Cosmetics won elsewhere (the capsule machine) join the collection.
    @discardableResult
    func grantCosmetics(_ ids: [String]) -> ProgressionResult {
        let ctx = context
        return mutate { $0.grantCosmetics(ids, context: ctx) }
    }

    /// Record that a theme was tried; pass `ThemeID.rawValue`.
    @discardableResult
    func markThemeTried(_ themeID: String) -> ProgressionResult {
        let ctx = context
        return mutate { $0.markThemeTried(themeID, context: ctx) }
    }

    /// Equip an owned cosmetic. nil when it isn't owned.
    @discardableResult
    func equip(_ id: String) -> ProgressionResult? {
        let ctx = context
        return mutate { $0.equip(id, context: ctx) }
    }

    func unequip(_ kind: CosmeticKind) { mutate { $0.unequip(kind) } }

    // MARK: Backup / reset

    /// A restore wrote this archive: it becomes the real state (saved), and the screens follow it.
    func replaceReal(with archive: ProgressionArchive) {
        var a = archive
        Self.mergeStarters(into: &a, catalog: catalog)
        // Anything the capsule machine already handed out (kept in the wallet backup) must not be lost.
        let won = EconomyHub.existing?.realArchive.ownedCosmeticIDs ?? []
        if !won.isEmpty { a.grantCosmetics(Array(won), context: context) }
        a.repairEquipped()
        real = a
        persistBlocked = false
        persist()
    }

    /// Re-read the file after something else wrote it.
    func reload() {
        guard !model.screenshotMode else { return }
        if let data = RewardsFile.load(Self.fileName), let a = try? ProgressionArchive.decode(from: data) {
            real = a
            Self.mergeStarters(into: &real, catalog: catalog)
            real.repairEquipped()
            persistBlocked = false
        } else if RewardsFile.load(Self.fileName) == nil {
            real = ProgressionArchive(catalog: catalog)
            persistBlocked = false
        }
    }

    /// Reset app data: back to level 0 with the starter cosmetics.
    func resetAll() {
        demo = ProgressionArchive(catalog: catalog)
        real = ProgressionArchive(catalog: catalog)
        persistBlocked = false
        RewardsFile.delete(Self.fileName)
    }

    private func persist() {
        guard !model.screenshotMode, !persistBlocked else { return }
        do {
            try RewardsFile.save(try real.encoded(), name: Self.fileName)
            saveError = nil
        } catch {
            saveError = "Couldn't save progression: \(error.localizedDescription)"
        }
    }
}

/// The app's single `ProgressionStore` (created on first use).
@MainActor
enum ProgressionHub {
    private static var shared: ProgressionStore?
    /// The store if it has been created (doesn't create one).
    static var existing: ProgressionStore? { shared }

    static func store(for model: AppModel) -> ProgressionStore {
        if let shared { return shared }
        let s = ProgressionStore(model: model)
        shared = s
        return s
    }
}
