import XCTest
@testable import TerpyKit

/// A counted session on local day `d` (UTC fixtures).
func m8Session(_ id: String, day d: Int, hour: Double = 12, profile: String = "Flavor", profileID: String? = "p-flavor",
               target: Double = 500, peak: Double = 505, duration: Double = 45, rip: Double? = nil, care: Bool = false) -> SessionHistoryRecord {
    SessionHistoryRecord(id: id, startedAt: m8Day(d, hour: hour), durationS: duration, profileID: profileID, profileName: profile,
                         targetTempF: target, peakTempF: peak, ripScore: rip, isCare: care)
}

/// A backup that exercises every section, with sub-second dates (exact round-trip check).
func m8FullBackup() -> TerpyBackup {
    let created = Date(timeIntervalSinceReferenceDate: 815_000_000.123_456_7)
    let ramp = BuiltInPresets.all.compactMap(\.ramp).first
    let profiles = [
        Profile(id: "p-flavor", name: "Flavor", tempF: 480, timeS: 45, colorBytes: [0xA1, 0x01, 0x02], boostTempF: 10, boostTimeS: 15,
                ramp: ramp, lightingPresetId: "look-ember", tags: ["daily"], notes: "go slow, \"really\"", favorite: true,
                usageCount: 7, createdAt: created, updatedAt: created.addingTimeInterval(0.5)),
        Profile(id: "p-hot", name: "Hot", tempF: 560, timeS: 30),
    ]
    var userPreset = BuiltInPresets.all[0]
    userPreset.id = "user-1"
    userPreset.name = "My preset"
    var rating = TerpRating(rating: 1000)
    rating.apply(delta: 37.5, dayKey: "2026-11-10", counted: true)
    var care = CareState(reminderRule: CleaningReminderRule(everyDabs: 25, everyDays: nil),
                         parts: [TrackedPart(id: "ch", kind: .chamber, installedAt: created, dabCountAtInstall: 3)])
    care.record(MaintenanceLogEntry(id: "m1", date: created.addingTimeInterval(3600.25), action: .qtipClean, partID: "ch", note: "warm", dabCount: 10))
    var battery = BatteryLevelHistory(minInterval: 0)
    battery.append(BatteryLevelSample(date: created, percent: 81.5, charging: false))
    battery.append(BatteryLevelSample(date: created.addingTimeInterval(900.75), percent: 85, charging: true))
    care.battery = battery
    var settings = TerpySettingsSnapshot()
    settings.themeID = "tagged"
    settings.tempUnit = .celsius
    settings.pacingEnabled = true
    settings.device = DeviceSettingsSnapshot(deviceName: "Proxy", chargeLimit: .ninety, lowBatteryWarning: .fifteen, stealth: true)
    let slot = SlotSnapshot(slot: 0, values: SlotValues(name: "Factory", tempF: 485, timeS: 45, colorBytes: [0xA0]),
                            raw: [.name: Array("Factory".utf8), .temp: LE.f32(251.6667), .color: [0xA0]], capturedAt: created)
    var session = m8Session("s1", day: 0, rip: 87.25)
    session.telemetry = [.init(t: 0, tempF: 300), .init(t: 1.5, tempF: 480.125, draw: 0.42)]
    session.batteryStartPercent = 80
    session.batteryEndPercent = 77.5
    return TerpyBackup(createdAt: created, appVersion: "1.2.3", profiles: profiles, presets: [userPreset],
                       lightingPresets: Array(LightingPreset.builtIns.prefix(2)),
                       slotSets: [SlotSet(id: "set-daily", name: "Daily", assignments: [.init(slot: 0, profileId: "p-flavor")])],
                       sessions: [session, m8Session("s2", day: 1, duration: 10)],
                       faceoff: FaceoffBackup(rating: rating, progress: FaceoffProgress(), drawPeaks: [0.8, 0.91]),
                       settings: settings, care: care,
                       deviceSlotBackups: [DeviceSlotBackup(id: "b1", deviceID: "UUID-1", deviceName: "Proxy", kind: .firstConnect, capturedAt: created, slots: [slot])],
                       toleranceBreaks: [ToleranceBreak(id: "t1", startedAt: created, plannedDays: 7)])
}

final class M8PersistenceTests: XCTestCase {

    // MARK: Session record + quality gate

    func testSessionQualityGateAndCare() {
        XCTAssertTrue(m8Session("a", day: 0).counted)
        let short = m8Session("b", day: 0, duration: 15)
        XCTAssertFalse(short.counted)
        XCTAssertEqual(short.notCountedReasons, [.tooShort])
        let cool = m8Session("c", day: 0, peak: 440)
        XCTAssertEqual(cool.notCountedReasons, [.tooCool])
        let care = m8Session("d", day: 0, care: true)
        XCTAssertFalse(care.counted, "care cycles never count")
        XCTAssertEqual(care.notCountedReasons, [])
        var s = m8Session("e", day: 0)
        s.batteryStartPercent = 60
        s.batteryEndPercent = 55
        XCTAssertEqual(s.batteryUsedPercent, 5)
        XCTAssertEqual(s.endedAt, m8Day(0).addingTimeInterval(45))
    }

    func testSessionDecodeIsTolerantAndNeverCountsCare() throws {
        let json = #"{"id":"x","startedAt":0,"durationS":40,"targetTempF":500,"peakTempF":510,"isCare":true,"counted":true,"source":"spaceship"}"#
        let s = try BackupCodec.makeDecoder().decode(SessionHistoryRecord.self, from: Data(json.utf8))
        XCTAssertFalse(s.counted)
        XCTAssertEqual(s.source, .unknown)
        XCTAssertEqual(s.profileName, "")
        XCTAssertEqual(s.telemetry, [])
    }

    // MARK: Backup round trip

    func testBackupRoundTripIsExact() throws {
        let b = m8FullBackup()
        let data = try BackupCodec.standard.encode(b)
        let back = try BackupCodec.standard.decode(data)
        XCTAssertEqual(back, b)
        XCTAssertEqual(back.createdAt.timeIntervalSinceReferenceDate, b.createdAt.timeIntervalSinceReferenceDate, "sub-second dates survive")
        XCTAssertEqual(back.deviceSlotBackups[0].slots[0].raw[.temp], LE.f32(251.6667), "slot bytes are byte-exact")
        // Not byte-deterministic: M6's `PhaseLighting` encodes a `[LightingPhase: …]` dictionary as a
        // key/value array in hash order. Value equality after a second round trip is what matters.
        XCTAssertEqual(try BackupCodec.standard.decode(try BackupCodec.standard.encode(back)), b)
        XCTAssertEqual(try BackupCodec.standard.version(of: data), TerpyBackup.currentSchemaVersion)
        XCTAssertEqual(b.summary["sessions"], 2)
        XCTAssertEqual(TerpyBackup.suggestedFileName(at: m8Day(9), calendar: m8UTC), "Terpy-Backup-2026-11-11.json")
    }

    func testBackupRejectsForeignNewerAndOld() {
        XCTAssertThrowsError(try BackupCodec.standard.decode(Data("[1,2]".utf8))) { XCTAssertEqual($0 as? BackupError, .notABackup) }
        XCTAssertThrowsError(try BackupCodec.standard.decode(Data(#"{"kind":"other","schemaVersion":1}"#.utf8))) {
            XCTAssertEqual($0 as? BackupError, .notABackup)
        }
        XCTAssertThrowsError(try BackupCodec.standard.decode(Data(#"{"kind":"terpy.backup","schemaVersion":9,"createdAt":0}"#.utf8))) {
            XCTAssertEqual($0 as? BackupError, .newerVersion(found: 9, supported: TerpyBackup.currentSchemaVersion))
        }
        XCTAssertThrowsError(try BackupCodec.standard.decode(Data(#"{"kind":"terpy.backup","schemaVersion":0,"createdAt":0}"#.utf8))) {
            XCTAssertEqual($0 as? BackupError, .unsupportedVersion(0))
        }
        XCTAssertThrowsError(try BackupCodec.standard.decode(Data(#"{"kind":"terpy.backup","schemaVersion":1,"createdAt":0,"profiles":[{"id":3}]}"#.utf8))) {
            guard case .corrupt? = $0 as? BackupError else { return XCTFail("\($0)") }
        }
    }

    func testMinimalBackupDecodesWithDefaultsAndISODates() throws {
        let json = #"{"kind":"terpy.backup","schemaVersion":1,"createdAt":"2026-11-11T10:00:00Z"}"#
        let b = try BackupCodec.standard.decode(Data(json.utf8))
        XCTAssertEqual(b.createdAt, Date(timeIntervalSince1970: 1_794_391_200 - 0))
        XCTAssertEqual(b.profiles, [])
        XCTAssertEqual(b.settings, TerpySettingsSnapshot())
        XCTAssertEqual(b.care, CareState())
        XCTAssertEqual(b.appVersion, "unknown")
    }

    func testMigrationFramework() throws {
        // A future v3 app: v1 called profiles "library"; v2 added "toleranceBreaks" under a different name.
        let codec = BackupCodec(currentVersion: 3, migrations: [
            BackupMigration(fromVersion: 2, note: "rename breaks") { tree in
                if let b = tree.removeValue(forKey: "breaks") { tree["toleranceBreaks"] = b }
            },
            BackupMigration(fromVersion: 1, note: "library → profiles") { tree in
                if let lib = tree.removeValue(forKey: "library") { tree["profiles"] = lib }
                tree["breaks"] = [[String: Any]]()
            },
        ])
        XCTAssertEqual(try codec.migrationPath(from: 1).map(\.fromVersion), [1, 2])
        XCTAssertEqual(try codec.migrationPath(from: 3).count, 0)
        let v1 = #"{"kind":"terpy.backup","schemaVersion":1,"createdAt":0,"library":[{"id":"p1","name":"Old","tempF":500,"timeS":40,"colorBytes":[],"boostTempF":0,"boostTimeS":0,"tags":[],"notes":"","favorite":false,"usageCount":0,"createdAt":0,"updatedAt":0}]}"#
        let b = try codec.decode(Data(v1.utf8))
        XCTAssertEqual(b.profiles.map(\.name), ["Old"])
        XCTAssertEqual(b.toleranceBreaks, [])

        let gap = BackupCodec(currentVersion: 3, migrations: [BackupMigration(fromVersion: 1, note: "only 1→2") { _ in }])
        XCTAssertThrowsError(try gap.decode(Data(v1.utf8))) { XCTAssertEqual($0 as? BackupError, .missingMigration(from: 2)) }

        let failing = BackupCodec(currentVersion: 2, migrations: [BackupMigration(fromVersion: 1, note: "fails") { _ in
            throw BackupError.corrupt("step failed")
        }])
        XCTAssertThrowsError(try failing.decode(Data(v1.utf8))) { XCTAssertEqual($0 as? BackupError, .corrupt("step failed")) }

        // Encoding with a newer codec stamps its version.
        let encoded = try codec.encode(b)
        XCTAssertEqual(try codec.version(of: encoded), 3)
    }

    func testSettingsDecodeToleratesBadValuesAndClampsCaps() throws {
        let json = #"{"haptics":"rumble","neverExceedF":700,"warnAboveF":650,"themeID":"soft-clay","reminders":{"cleaningDue":false,"partReplacement":true,"signingExpiry":true,"deliveryHour":30,"signingLeadDays":2}}"#
        let s = try JSONDecoder().decode(TerpySettingsSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(s.haptics, .subtle, "unknown enum value falls back to the default")
        XCTAssertEqual(s.themeID, "soft-clay")
        XCTAssertEqual(s.neverExceedF, 590)
        XCTAssertEqual(s.warnAboveF, 590)
        XCTAssertEqual(s.reminders.cleaningDue, false)
        XCTAssertFalse(s.pacingEnabled, "pacing is off by default")
        XCTAssertFalse(s.toleranceBreakEnabled)
    }

    // MARK: Restore preview

    func testRestorePreviewReplace() {
        var current = m8FullBackup()
        let incoming = m8FullBackup()
        current.profiles[1].name = "Hotter"                       // changed
        current.profiles.append(Profile(id: "p-local", name: "Local", tempF: 500, timeS: 40))  // removed by replace
        current.sessions.removeLast()                              // s2 added
        current.deviceSlotBackups.append(DeviceSlotBackup(id: "b-local", deviceID: "UUID-2", kind: .firstConnect, capturedAt: m8Day(0), slots: []))
        current.deviceSlotBackups.append(DeviceSlotBackup(id: "b-tmp", deviceID: "UUID-2", kind: .beforeWrite, capturedAt: m8Day(0), slots: []))
        current.settings.tempUnit = .fahrenheit
        current.settings.device.chargeLimit = .full

        let p = RestorePlanner.preview(current: current, incoming: incoming, mode: .replace)
        XCTAssertEqual(p.profiles.changed, ["p-hot"])
        XCTAssertEqual(p.profiles.removed, ["p-local"])
        XCTAssertEqual(p.profiles.unchanged, 1)
        XCTAssertEqual(p.sessions.added, ["s2"])
        XCTAssertEqual(p.deviceSlotBackups.removed, ["b-tmp"], "first-connect backups are always kept")
        XCTAssertEqual(p.settings, [SettingChange(key: "device.chargeLimit", from: "100", to: "90"),
                                    SettingChange(key: "tempUnit", from: "F", to: "C")])
        XCTAssertTrue(p.hasChanges)
        XCTAssertTrue(p.lines.contains("Profiles: 1 changed, 1 removed"))
        XCTAssertTrue(p.lines.contains("Settings: 2 changed"))

        let applied = RestorePlanner.apply(current: current, incoming: incoming, mode: .replace)
        XCTAssertEqual(applied.deviceSlotBackups.map(\.id), ["b1", "b-local"])
        XCTAssertEqual(applied.profiles, incoming.profiles)
    }

    func testRestorePreviewMergeKeepsLocalOnly() {
        var current = m8FullBackup()
        current.profiles.append(Profile(id: "p-local", name: "Local", tempF: 500, timeS: 40))
        current.sessions.append(m8Session("s-local", day: 5))
        current.care.record(MaintenanceLogEntry(id: "m-new", date: Date(timeIntervalSinceReferenceDate: 815_007_200), action: .cleaned, dabCount: 50))
        current.care.battery.append(BatteryLevelSample(date: Date(timeIntervalSinceReferenceDate: 815_007_200), percent: 40, charging: false))
        let incoming = m8FullBackup()

        let p = RestorePlanner.preview(current: current, incoming: incoming, mode: .merge)
        XCTAssertEqual(p.profiles.removed, [])
        XCTAssertEqual(p.sessions.removed, [])
        XCTAssertFalse(p.reminderRuleChanged, "merge keeps the newer local cleaning baseline")
        let applied = RestorePlanner.apply(current: current, incoming: incoming, mode: .merge)
        XCTAssertEqual(applied.profiles.map(\.id), ["p-flavor", "p-hot", "p-local"])
        XCTAssertEqual(applied.sessions.map(\.id), ["s1", "s2", "s-local"])
        XCTAssertEqual(applied.care.log.map(\.id), ["m1", "m-new"])
        XCTAssertEqual(applied.care.battery.samples.count, 3)
        XCTAssertEqual(p.batterySamplesFrom, 3)
        XCTAssertEqual(p.batterySamplesTo, 3)
    }

    func testIdenticalRestoreHasNoChanges() {
        let p = RestorePlanner.preview(current: m8FullBackup(), incoming: m8FullBackup(), mode: .replace)
        XCTAssertFalse(p.hasChanges)
        XCTAssertEqual(p.lines, ["Nothing would change."])
    }

    // MARK: Repositories + service

    func testBackupServiceRoundTripThroughStores() async throws {
        let source = InMemoryTerpyStore()
        let b = m8FullBackup()
        try await BackupService.restore(b, into: source, mode: .replace, now: m8Day(9))
        let snap = try await BackupService.snapshot(of: source, at: b.createdAt, appVersion: b.appVersion)
        XCTAssertEqual(snap, b)

        // "Delete app → reinstall → restore": encode, decode, restore into a fresh store.
        let data = try BackupCodec.standard.encode(snap)
        let fresh = InMemoryTerpyStore()
        try await fresh.saveProfile(Profile(id: "junk", name: "Junk", tempF: 500, timeS: 40))
        let preview = try await BackupService.restore(try BackupCodec.standard.decode(data), into: fresh, mode: .replace, now: m8Day(9))
        XCTAssertEqual(preview.profiles.removed, ["junk"])
        let after = try await BackupService.snapshot(of: fresh, at: b.createdAt, appVersion: b.appVersion)
        XCTAssertEqual(after, b)

        let range = try await fresh.sessions(from: m8Day(1, hour: 0), to: nil)
        XCTAssertEqual(range.map(\.id), ["s2"])
    }
}

final class M8StatsTests: XCTestCase {

    func sample() -> [SessionHistoryRecord] {
        [
            m8Session("a", day: 0, hour: 9, profile: "Flavor", target: 480, peak: 485, rip: 70),
            m8Session("b", day: 0, hour: 20, profile: "Flavor", target: 500, peak: 505, rip: 91),
            m8Session("c", day: 2, profile: "Hot", profileID: "p-hot", target: 560, peak: 565, duration: 30, rip: 88),
            m8Session("d", day: 8, profile: "Flavor", target: 520, peak: 525, rip: 91),
            m8Session("short", day: 1, duration: 10, rip: 99),
            m8Session("cool", day: 1, peak: 420),
            m8Session("qtip", day: 1, care: true),
        ]
    }

    func testSummaryCountsOnlyCountedSessions() {
        let s = StatsAggregator(sessions: sample(), calendar: m8UTC).summary()
        XCTAssertEqual(s.countedSessions, 4)
        XCTAssertEqual(s.notCountedSessions, 2)
        XCTAssertEqual(s.careSessions, 1)
        XCTAssertEqual(s.totalHeatSeconds, 45 * 3 + 30)
        XCTAssertEqual(s.averageTargetTempF!, (480 + 500 + 560 + 520) / 4.0, accuracy: 1e-9)
        XCTAssertEqual(s.averageRipScore!, (70 + 91 + 88 + 91) / 4.0, accuracy: 1e-9)
        XCTAssertEqual(s.activeDays, 3)
        let week1 = StatsAggregator(sessions: sample(), calendar: m8UTC).summary(in: m8Day(0, hour: 0)..<m8Day(7, hour: 0))
        XCTAssertEqual(week1.countedSessions, 3)
    }

    func testDayWeekMonthBuckets() {
        let st = StatsAggregator(sessions: sample(), calendar: m8UTC)
        let days = st.buckets(.day, from: m8Day(0), to: m8Day(3))
        XCTAssertEqual(days.map(\.key), ["2026-11-02", "2026-11-03", "2026-11-04", "2026-11-05"])
        XCTAssertEqual(days.map(\.dabs), [2, 0, 1, 0])
        XCTAssertEqual(days[0].averagePeakTempF!, 495, accuracy: 1e-9)
        XCTAssertNil(days[1].averagePeakTempF)

        let weeks = st.buckets(.week, from: m8Day(0), to: m8Day(8))
        XCTAssertEqual(weeks.map(\.key), ["2026-11-02", "2026-11-09"], "weeks start Monday")
        XCTAssertEqual(weeks.map(\.dabs), [3, 1])
        XCTAssertEqual(weeks[0].heatSeconds, 120)

        let months = st.buckets(.month, from: m8Day(-5), to: m8Day(8))
        XCTAssertEqual(months.map(\.key), ["2026-10-01", "2026-11-01"])
        XCTAssertEqual(months.map(\.dabs), [0, 4])
        XCTAssertEqual(st.buckets(.day, from: m8Day(3), to: m8Day(0)), [])
    }

    func testTimeZoneMovesLateSessionToNextLocalDay() {
        let late = [m8Session("late", day: 0, hour: 23.5)]
        let plus2 = CareCalendar.gregorian(timeZone: TimeZone(secondsFromGMT: 7200)!)
        let utcDays = StatsAggregator(sessions: late, calendar: m8UTC).buckets(.day, from: m8Day(0), to: m8Day(1))
        let localDays = StatsAggregator(sessions: late, calendar: plus2).buckets(.day, from: m8Day(0), to: m8Day(1))
        XCTAssertEqual(utcDays.map(\.dabs), [1, 0])
        XCTAssertEqual(localDays.map(\.dabs), [0, 1])
    }

    func testProfileUsageBestScoresHeatMapAndPace() {
        let st = StatsAggregator(sessions: sample(), calendar: m8UTC)
        let usage = st.profileUsage()
        XCTAssertEqual(usage.map(\.name), ["Flavor", "Hot"])
        XCTAssertEqual(usage.map(\.dabs), [3, 1])
        XCTAssertEqual(usage[0].share, 0.75, accuracy: 1e-9)

        let best = st.bestRipScores(limit: 3)
        XCTAssertEqual(best.map(\.id), ["b", "d", "c"], "ties: earlier first; not-counted 99 excluded")

        let map = st.heatMap(from: m8Day(0), to: m8Day(2))
        XCTAssertEqual(map.map(\.level), [4, 0, 2])
        XCTAssertEqual(map.map(\.dayKey), ["2026-11-02", "2026-11-03", "2026-11-04"])

        XCTAssertEqual(st.recentDabsPerDay(now: m8Day(8), days: 7), 2.0 / 7.0, accuracy: 1e-9)
        XCTAssertEqual(st.recentDabsPerDay(now: m8Day(8), days: 14), 4.0 / 14.0, accuracy: 1e-9)
    }

    func testFaceoffRecordsOrder() {
        // Records are filled by FaceoffProgress.record(match); an empty one yields no rows.
        XCTAssertEqual(StatsAggregator.faceoffRecords(FaceoffProgress()).count, 0)
    }

    func testPacingAndBreaksAreOffByDefaultAndNeutral() {
        let st = StatsAggregator(sessions: sample(), calendar: m8UTC)
        XCTAssertNil(PacingStats.pacing(st, now: m8Day(8), enabled: false))
        XCTAssertNil(PacingStats.breaks([], now: m8Day(8), calendar: m8UTC, enabled: false))

        let p = PacingStats.pacing(st, now: m8Day(8, hour: 18), enabled: true)!
        XCTAssertEqual(p.today, 1)
        XCTAssertEqual(p.yesterday, 0)
        XCTAssertEqual(p.daysSinceLastSession, 0)
        XCTAssertEqual(p.lines[0], "Today: 1 session")

        let p2 = PacingStats.pacing(st, now: m8Day(5), enabled: true)!
        XCTAssertEqual(p2.today, 0)
        XCTAssertEqual(p2.daysSinceLastSession, 3)
        XCTAssertTrue(p2.lines.contains("Last session: 3 days ago"))

        let breaks = [ToleranceBreak(id: "1", startedAt: m8Day(-20), endedAt: m8Day(-10)),
                      ToleranceBreak(id: "2", startedAt: m8Day(-40), endedAt: m8Day(-37)),
                      ToleranceBreak(id: "3", startedAt: m8Day(5), plannedDays: 14)]
        let b = PacingStats.breaks(breaks, now: m8Day(8), calendar: m8UTC, enabled: true)!
        XCTAssertEqual(b.current?.id, "3")
        XCTAssertEqual(b.currentDays, 3)
        XCTAssertEqual(b.completedBreaks, 2)
        XCTAssertEqual(b.longestDays, 10)
        XCTAssertEqual(b.totalBreakDays, 16)
        XCTAssertEqual(b.lines.first, "Break: day 3 of 14")

        let all = (p.lines + p2.lines + b.lines + PacingStats.breaks([], now: m8Day(0), calendar: m8UTC, enabled: true)!.lines)
            .joined(separator: " ").lowercased()
        for w in PacingStats.bannedWords { XCTAssertFalse(all.contains(w), "pacing copy must stay neutral: \(w)") }
    }

    // MARK: Export

    func testCSVEscapingAndFormulaGuard() {
        XCTAssertEqual(CSVWriter.escape("plain"), "plain")
        XCTAssertEqual(CSVWriter.escape("a,b"), "\"a,b\"")
        XCTAssertEqual(CSVWriter.escape("say \"hi\""), "\"say \"\"hi\"\"\"")
        XCTAssertEqual(CSVWriter.escape("two\nlines"), "\"two\nlines\"")
        XCTAssertEqual(CSVWriter.render(.text("=SUM(A1)")), "'=SUM(A1)")
        XCTAssertEqual(CSVWriter.render(.text("@x")), "'@x")
        XCTAssertEqual(CSVWriter.render(.number(-3.26, decimals: 1)), "-3.3", "numbers are not formula-guarded")
        XCTAssertEqual(CSVWriter.render(.number(.nan, decimals: 1)), "")
        XCTAssertEqual(CSVWriter.render(.number(nil, decimals: 1)), "")
        XCTAssertEqual(CSVWriter.render(.number(1234.5, decimals: 1)), "1234.5", "no locale grouping")
        XCTAssertEqual(CSVWriter.render(.date(Date(timeIntervalSince1970: 0))), "1970-01-01T00:00:00Z")
        XCTAssertEqual(CSVWriter.document(header: ["a", "b"], rows: [[.integer(1), .bool(true)]]), "a,b\r\n1,true\r\n")
    }

    func testSessionsCSV() {
        var s = m8Session("s1", day: 0, profile: "Flavor, \"best\"", rip: 87.24)
        s.notes = "line1\nline2"
        let csv = TerpyExport.sessionsCSV([m8Session("s0", day: 1, duration: 10), s])
        let lines = csv.components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], TerpyExport.sessionHeader.joined(separator: ","))
        XCTAssertTrue(lines[1].hasPrefix("s1,2026-11-02T12:00:00Z,45.0,,terpy,p-flavor,\"Flavor, \"\"best\"\"\",,500,505.0,,0,0,87.2"), lines[1])
        XCTAssertTrue(lines[1].hasSuffix(",true,,false,,,,,\"line1\nline2\""), lines[1])
        XCTAssertTrue(lines[2].contains(",false,tooShort,false,"), lines[2])
        XCTAssertEqual(lines.last, "")
        XCTAssertEqual(TerpyExport.sessionHeader.count, 22)
    }

    func testMaintenanceAndDailyCSV() {
        var care = CareState(parts: [TrackedPart(id: "ch", kind: .chamber, installedAt: m8Day(0), dabCountAtInstall: 0)])
        care.record(MaintenanceLogEntry(id: "e1", date: m8Day(1), action: .isoSoak, partID: "ch", note: "overnight", dabCount: 12))
        XCTAssertEqual(TerpyExport.maintenanceCSV(care),
                       "id,date,action,part_id,part_label,dab_count,note\r\ne1,2026-11-03T12:00:00Z,isoSoak,ch,Chamber,12,overnight\r\n")
        let daily = StatsAggregator(sessions: [m8Session("a", day: 0)], calendar: m8UTC).buckets(.day, from: m8Day(0), to: m8Day(1))
        XCTAssertEqual(TerpyExport.dailyCSV(daily), "day,dabs,heat_time_s,average_peak_temp_f\r\n2026-11-02,1,45,505.0\r\n2026-11-03,0,0,\r\n")
    }

    func testJSONExports() throws {
        var s = m8Session("s1", day: 0)
        s.telemetry = [.init(t: 0, tempF: 300)]
        let data = try TerpyExport.sessionsJSON([s])
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"startedAt\" : \"2026-11-02T12:00:00Z\""), text)
        let tree = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let first = (tree?["sessions"] as? [[String: Any]])?.first
        XCTAssertEqual((first?["telemetry"] as? [Any])?.count, 0, "telemetry is stripped by default")
        XCTAssertTrue(text.contains("\"kind\" : \"terpy.sessions\""))
        let withT = String(decoding: try TerpyExport.sessionsJSON([s], includeTelemetry: true), as: UTF8.self)
        XCTAssertTrue(withT.contains("\"tempF\" : 300"))

        let b = m8FullBackup()
        XCTAssertEqual(try BackupCodec.standard.decode(try TerpyExport.backupJSON(b)), b)
    }
}
