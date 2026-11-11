import XCTest
@testable import TerpyKit

/// UTC calendar and fixed dates for M8 tests.
let m8UTC = CareCalendar.gregorian(timeZone: TimeZone(secondsFromGMT: 0)!)

/// 2026-11-02 00:00:00 UTC (a Monday).
let m8Monday = Date(timeIntervalSince1970: 1_793_577_600)

func m8Day(_ d: Int, hour: Double = 12) -> Date {
    m8Monday.addingTimeInterval(Double(d) * 86_400 + hour * 3600)
}

final class M8CareTests: XCTestCase {

    // MARK: Cleaning reminders

    func testMondayFixtureIsMonday() {
        XCTAssertEqual(CareCalendar.dayKey(m8Monday, calendar: m8UTC), "2026-11-02")
        XCTAssertEqual(m8UTC.component(.weekday, from: m8Monday), 2)
    }

    func testReminderRuleClampsAndOff() {
        let r = CleaningReminderRule(everyDabs: 0, everyDays: 1_000)
        XCTAssertEqual(r.everyDabs, 1)
        XCTAssertEqual(r.everyDays, 90)
        XCTAssertFalse(CleaningReminderRule.off.isEnabled)
        XCTAssertNil(CareState(reminderRule: .off).reminderStatus(now: m8Day(3), dabCount: 50, calendar: m8UTC))
        let decoded = try! JSONDecoder().decode(CleaningReminderRule.self, from: Data(#"{"everyDabs":-5}"#.utf8))
        XCTAssertEqual(decoded.everyDabs, 1)
        XCTAssertNil(decoded.everyDays)
    }

    func testReminderByDabs() {
        let base = CleaningBaseline(lastCleanedAt: m8Day(0), dabCountAtCleaning: 100)
        let rule = CleaningReminderRule(everyDabs: 20, everyDays: nil)
        let s1 = base.status(rule: rule, now: m8Day(1), dabCount: 110, calendar: m8UTC)
        XCTAssertFalse(s1.isDue)
        XCTAssertEqual(s1.dabsRemaining, 10)
        XCTAssertEqual(s1.progress, 0.5, accuracy: 1e-9)
        XCTAssertNil(s1.daysRemaining)
        let s2 = base.status(rule: rule, now: m8Day(1), dabCount: 120, calendar: m8UTC)
        XCTAssertTrue(s2.isDue)
        XCTAssertEqual(s2.dueBecause, [.dabCount])
        XCTAssertEqual(s2.dabsRemaining, 0)
    }

    func testReminderByDaysAndBothWhicheverFirst() {
        let base = CleaningBaseline(lastCleanedAt: m8Day(0, hour: 23), dabCountAtCleaning: 0)
        let rule = CleaningReminderRule(everyDabs: 50, everyDays: 7)
        let s = base.status(rule: rule, now: m8Day(6, hour: 1), dabCount: 10, calendar: m8UTC)
        XCTAssertFalse(s.isDue)
        XCTAssertEqual(s.daysSinceCleaning, 6)
        XCTAssertEqual(s.daysRemaining, 1)
        XCTAssertEqual(s.dueDateByDays, m8Day(7, hour: 0))
        let due = base.status(rule: rule, now: m8Day(7, hour: 0.5), dabCount: 10, calendar: m8UTC)
        XCTAssertTrue(due.isDue)
        XCTAssertEqual(due.dueBecause, [.days])
        let both = base.status(rule: rule, now: m8Day(8), dabCount: 60, calendar: m8UTC)
        XCTAssertEqual(both.dueBecause, [.dabCount, .days])
        XCTAssertEqual(both.progress, 1)
    }

    func testReminderCountsFromFirstUseWithoutBaseline() {
        let care = CareState(reminderRule: CleaningReminderRule(everyDabs: 5, everyDays: nil))
        let s = care.reminderStatus(now: m8Day(2), dabCount: 6, calendar: m8UTC, firstUseAt: m8Day(0))
        XCTAssertEqual(s?.isDue, true)
    }

    // MARK: Parts and maintenance log

    func testRecordingCleaningResetsBaselineAndPart() {
        let chamber = TrackedPart(id: "ch", kind: .chamber, installedAt: m8Day(0), dabCountAtInstall: 0)
        let cap = TrackedPart(id: "cap", kind: .carbCap, installedAt: m8Day(0), dabCountAtInstall: 0, replaceAfterDabs: 100)
        var care = CareState(parts: [chamber, cap])

        care.record(MaintenanceLogEntry(id: "e1", date: m8Day(1), action: .cleaned, partID: "cap", dabCount: 10))
        XCTAssertNil(care.cleaningBaseline, "cleaning a carb cap doesn't clean the chamber")
        XCTAssertEqual(care.parts[1].dabsSinceCleaning(currentDabCount: 15), 5)

        care.record(MaintenanceLogEntry(id: "e2", date: m8Day(2), action: .qtipClean, partID: "ch", dabCount: 20))
        XCTAssertEqual(care.cleaningBaseline, CleaningBaseline(lastCleanedAt: m8Day(2), dabCountAtCleaning: 20))
        XCTAssertEqual(care.parts[0].dabsSinceCleaning(currentDabCount: 26), 6)
        XCTAssertEqual(care.parts[0].dabsSinceInstall(currentDabCount: 26), 26)

        // Back-filled older entry: logged, but the baseline doesn't move backwards.
        care.record(MaintenanceLogEntry(id: "e0", date: m8Day(0, hour: 18), action: .isoSoak, dabCount: 3))
        XCTAssertEqual(care.cleaningBaseline?.lastCleanedAt, m8Day(2))
        XCTAssertEqual(care.log.map(\.id), ["e0", "e1", "e2"], "log stays in date order")

        // Inspection isn't cleaning.
        care.record(MaintenanceLogEntry(id: "e3", date: m8Day(3), action: .inspected, dabCount: 30))
        XCTAssertEqual(care.cleaningBaseline?.lastCleanedAt, m8Day(2))

        // Replacing re-installs.
        XCTAssertTrue(care.parts[1].isReplacementSuggested(currentDabCount: 100))
        care.record(MaintenanceLogEntry(id: "e4", date: m8Day(4), action: .partReplaced, partID: "cap", dabCount: 100))
        XCTAssertEqual(care.parts[1].dabsSinceInstall(currentDabCount: 105), 5)
        XCTAssertFalse(care.parts[1].isReplacementSuggested(currentDabCount: 105))
        XCTAssertNil(care.parts[1].lastCleanedAt)
        XCTAssertEqual(care.entries(forPart: "cap").map(\.id), ["e1", "e4"])
    }

    // MARK: Battery

    func testBatteryHistoryValidationThinningAndPruning() {
        var h = BatteryLevelHistory(maxSamples: 10, maxAge: 86_400, minInterval: 600)
        XCTAssertFalse(h.append(BatteryLevelSample(date: m8Day(0), percent: .nan, charging: false)))
        XCTAssertFalse(h.append(BatteryLevelSample(date: m8Day(0), percent: 101, charging: false)))
        XCTAssertTrue(h.append(BatteryLevelSample(date: m8Day(0), percent: 80, charging: false)))
        XCTAssertFalse(h.append(BatteryLevelSample(date: m8Day(0).addingTimeInterval(60), percent: 80.2, charging: false)), "same level within 10 min is dropped")
        XCTAssertTrue(h.append(BatteryLevelSample(date: m8Day(0).addingTimeInterval(120), percent: 79, charging: false)))
        XCTAssertFalse(h.append(BatteryLevelSample(date: m8Day(0).addingTimeInterval(60), percent: 50, charging: false)), "out of order is rejected")
        for i in 0..<20 {
            h.append(BatteryLevelSample(date: m8Day(0).addingTimeInterval(Double(200 + i * 700)), percent: Double(i), charging: false))
        }
        XCTAssertEqual(h.samples.count, 10)
        h.append(BatteryLevelSample(date: m8Day(3), percent: 50, charging: true))
        XCTAssertEqual(h.samples.count, 1, "older than maxAge is pruned")
    }

    func testBatteryChargeAccounting() {
        var h = BatteryLevelHistory(minInterval: 0)
        let pts: [(Double, Bool)] = [(20, false), (30, true), (60, true), (55, false), (50, false), (70, true), (90, true)]
        for (i, p) in pts.enumerated() { h.append(BatteryLevelSample(date: m8Day(0).addingTimeInterval(Double(i) * 1000), percent: p.0, charging: p.1)) }
        XCTAssertEqual(h.chargedPercent(since: m8Day(-1)), 10 + 30 + 20 + 20, accuracy: 1e-9)
        XCTAssertEqual(h.chargeSessions(since: m8Day(-1)), 2)
    }

    func testBatteryTips() {
        var h = BatteryLevelHistory(minInterval: 0)
        h.append(BatteryLevelSample(date: m8Day(0), percent: 8, charging: false))
        let tips = BatteryCareTips.tips(chargeLimit: .full, history: h, now: m8Day(1))
        XCTAssertTrue(tips.contains { $0.contains("80–90%") })
        XCTAssertTrue(tips.contains { $0.contains("below 10%") })
        XCTAssertTrue(tips.contains { $0.contains("12%") })
        XCTAssertEqual(BatteryCareTips.tips(chargeLimit: .eighty, history: BatteryLevelHistory(), now: m8Day(1)), ["Battery looks fine. Nothing to do."])
    }

    // MARK: Warm Q-tip

    private func obs(_ t: Double, _ raw: UInt8?, _ temp: Double?) -> WarmQtipObservation {
        WarmQtipObservation(time: t, state: raw.map(OperatingState.init(raw:)), chamberTempF: temp)
    }

    func testWarmQtipHappyPath() {
        var p = WarmQtipPlanner()
        let intro = p.begin(at: 0)
        XCTAssertTrue(intro.contains(.offerStart(presetID: "warm-qtip")))
        XCTAssertEqual(p.phase, .waitingForStart)
        // Idle readings never advance it — only an owner-started cycle does.
        XCTAssertEqual(p.observe(obs(5, 0, 75)), [])
        XCTAssertEqual(p.phase, .waitingForStart)
        XCTAssertTrue(p.observe(obs(10, 7, 120)).contains(.offerStop))
        XCTAssertEqual(p.phase, .warming)
        XCTAssertEqual(p.observe(obs(20, 10, 350)), [])
        let swab = p.observe(obs(32, 11, 340))
        XCTAssertTrue(swab.contains(.haptic))
        XCTAssertEqual(p.phase, .swabbing)
        XCTAssertEqual(p.observe(obs(40, 11, 250)), [])
        let end = p.observe(obs(60, 0, 140))
        XCTAssertEqual(p.phase, .finished)
        XCTAssertEqual(end.count, 1)
    }

    func testWarmQtipSwabDoneCancelErrorTimeoutAndMaxTemp() {
        var p = WarmQtipPlanner()
        _ = p.begin(at: 0)
        _ = p.observe(obs(1, 7, 100))
        _ = p.observe(obs(30, 11, 340))
        XCTAssertEqual(p.swabDone().count, 1)
        XCTAssertEqual(p.phase, .finished)
        XCTAssertEqual(p.swabDone(), [])

        var c = WarmQtipPlanner()
        _ = c.begin(at: 0)
        XCTAssertEqual(c.cancel().count, 1)
        XCTAssertEqual(c.phase, .cancelled)
        XCTAssertEqual(c.observe(obs(5, 7, 200)), [], "a cancelled assist ignores later heat")

        var e = WarmQtipPlanner()
        _ = e.begin(at: 0)
        _ = e.observe(obs(1, 8, 300))
        XCTAssertEqual(e.observe(obs(2, 12, 300)).count, 1)
        XCTAssertEqual(e.phase, .aborted)

        var t = WarmQtipPlanner()
        _ = t.begin(at: 0)
        _ = t.observe(obs(301, 0, 70))
        XCTAssertEqual(t.phase, .cancelled)

        var cfg = WarmQtipPlanner.Config()
        cfg.swabMaxTempF = 300
        cfg.promptDelayAfterCycleEndS = 3
        var m = WarmQtipPlanner(config: cfg)
        _ = m.begin(at: 0)
        _ = m.observe(obs(1, 7, 100))
        XCTAssertEqual(m.observe(obs(30, 11, 340)), [])
        XCTAssertEqual(m.phase, .waitingToSwab)
        XCTAssertEqual(m.observe(obs(32, 11, 290)), [], "delay not yet elapsed")
        XCTAssertTrue(m.observe(obs(33, 11, 285)).contains(.haptic))
    }

    func testWarmQtipNeverAdvancesWithoutOwnerHeatAcrossRandomInputs() {
        var rng = SeededRNG(seed: 42)
        for _ in 0..<200 {
            var p = WarmQtipPlanner()
            _ = p.begin(at: 0)
            var t = 0.0
            var sawHeating = false
            for _ in 0..<40 {
                t += Double.random(in: 0.2...20, using: &rng)
                let raw = [0, 1, 3, 5, 6, 11, 13, 4][Int.random(in: 0..<8, using: &rng)]
                let cues = p.observe(obs(t, UInt8(raw), Double.random(in: 60...400, using: &rng)))
                XCTAssertFalse(cues.contains(.haptic) && !sawHeating)
                sawHeating = sawHeating || OperatingState(raw: UInt8(raw)).isHeating
            }
            XCTAssertTrue(p.phase == .waitingForStart || p.phase == .cancelled, "no heating state observed → never warming/swabbing")
        }
    }

    // MARK: Reminder scheduler

    func testSchedulerDueNowAndDatedWithProjection() {
        let rule = CleaningReminderRule(everyDabs: 20, everyDays: 7)
        let care = CareState(reminderRule: rule, cleaningBaseline: CleaningBaseline(lastCleanedAt: m8Day(0), dabCountAtCleaning: 0))

        let due = ReminderScheduler.plan(.init(now: m8Day(2), calendar: m8UTC, care: care, dabCount: 25))
        XCTAssertEqual(due.count, 1)
        XCTAssertEqual(due[0].identifier, ReminderScheduler.cleaningID)
        XCTAssertEqual(due[0].trigger, .now)
        XCTAssertTrue(due[0].body.contains("25 dabs"))

        // Days rule only → 10:00 local on day 7.
        let dated = ReminderScheduler.plan(.init(now: m8Day(2), calendar: m8UTC, care: care, dabCount: 5))
        XCTAssertEqual(dated.first?.trigger, .at(m8Day(7, hour: 10)))

        // Pace of 5/day: 15 left → 3 days → day 5 at 10:00, earlier than day 7.
        let proj = ReminderScheduler.plan(.init(now: m8Day(2), calendar: m8UTC, care: care, dabCount: 5, dabsPerDay: 5))
        XCTAssertEqual(proj.first?.trigger, .at(m8Day(5, hour: 10)))

        // Pace projects to today but 10:00 has passed → tomorrow 10:00.
        let late = ReminderScheduler.plan(.init(now: m8Day(2, hour: 15), calendar: m8UTC, care: care, dabCount: 19, dabsPerDay: 50))
        XCTAssertEqual(late.first?.trigger, .at(m8Day(3, hour: 10)))

        var prefs = ReminderPreferences()
        prefs.cleaningDue = false
        XCTAssertTrue(ReminderScheduler.plan(.init(now: m8Day(2), calendar: m8UTC, care: care, dabCount: 25, preferences: prefs)).isEmpty)
    }

    func testSchedulerHonorsTimeZone() {
        let tz = CareCalendar.gregorian(timeZone: TimeZone(secondsFromGMT: -5 * 3600)!)
        let care = CareState(reminderRule: CleaningReminderRule(everyDabs: nil, everyDays: 1),
                             cleaningBaseline: CleaningBaseline(lastCleanedAt: m8Day(1, hour: 12), dabCountAtCleaning: 0))
        let r = ReminderScheduler.plan(.init(now: m8Day(1, hour: 13), calendar: tz, care: care, dabCount: 0))
        // Local day 1 (UTC−5) → due local day 2 at 10:00 local = 15:00 UTC.
        XCTAssertEqual(r.first?.trigger, .at(m8Day(2, hour: 15)))
    }

    func testSchedulerPartsAndSigning() {
        let part = TrackedPart(id: "glass1", kind: .glass, label: "Recycler", installedAt: m8Day(0), dabCountAtInstall: 0, replaceAfterDabs: 10)
        let care = CareState(reminderRule: .off, parts: [part])
        let reqs = ReminderScheduler.plan(.init(now: m8Day(1), calendar: m8UTC, care: care, dabCount: 12,
                                                signingExpiresAt: m8Day(6, hour: 9)))
        XCTAssertEqual(reqs.map(\.identifier), ["terpy.care.part.glass1", ReminderScheduler.signingID])
        XCTAssertTrue(reqs[0].body.contains("Recycler has 12 dabs"))
        XCTAssertEqual(reqs[1].trigger, .at(m8Day(4, hour: 10)))
        let soon = ReminderScheduler.plan(.init(now: m8Day(5), calendar: m8UTC, care: care, dabCount: 0, signingExpiresAt: m8Day(6, hour: 9)))
        XCTAssertEqual(soon.last?.trigger, .now)
        XCTAssertTrue(ReminderScheduler.plan(.init(now: m8Day(7), calendar: m8UTC, care: care, dabCount: 0, signingExpiresAt: m8Day(6))).isEmpty)
        XCTAssertEqual(ReminderScheduler.identifiers(care: care), [ReminderScheduler.cleaningID, ReminderScheduler.signingID, "terpy.care.part.glass1"])
    }

    // MARK: Fault log

    func testFaultCodesComplete() {
        XCTAssertEqual(FaultLogCode.allCases.count, 18)
        XCTAssertEqual(FaultLogCode.allCases.map(\.rawValue), Array(0...17).map { UInt8($0) })
        for c in FaultLogCode.allCases {
            XCTAssertFalse(c.title.isEmpty)
            XCTAssertFalse(c.fix.isEmpty)
            XCTAssertFalse(c.fixConfirmed, "no fix text is confirmed by the research")
        }
        XCTAssertEqual(FaultLogCode(rawValue: 8), .safetyThermalLimit)
        XCTAssertEqual(FaultLogCode.safetyThermalLimit.severity, .serious)
        XCTAssertEqual(FaultLogCode.clockAdjustment.severity, .info)
    }

    func testFaultEntryDecoding() {
        let epoch: UInt32 = 1_793_577_600
        let one = LE.u32(epoch) + [8]
        let e = FaultLogDecoder.decodeEntry(one)
        XCTAssertEqual(e, FaultLogEntry(epochSeconds: epoch, rawCode: 8))
        XCTAssertEqual(e?.code, .safetyThermalLimit)
        XCTAssertEqual(e?.date, m8Monday)
        XCTAssertFalse(e?.clockLikelyUnset ?? true)
        XCTAssertNil(FaultLogDecoder.decodeEntry([1, 2, 3, 4]))

        // Built in steps: one long `+` chain times out the Swift 6.0 type-checker on CI.
        var buf: [UInt8] = LE.u32(100)
        buf += [13]
        buf += [0, 0, 0, 0, 0]
        buf += LE.u32(epoch + 50)
        buf += [42]
        buf += [0xFF, 0xFF, 0xFF, 0xFF, 0xFF]
        buf += LE.u32(epoch)
        buf += [0]
        buf += [9, 9]
        let all = FaultLogDecoder.decodeEntries(buf)
        XCTAssertEqual(all.count, 3)
        XCTAssertTrue(all[0].clockLikelyUnset)
        XCTAssertNil(all[1].code)
        XCTAssertEqual(all[1].title, "Unknown fault (42)")
        XCTAssertEqual(FaultLogDecoder.recent(all, limit: 2).map(\.rawCode), [42, 0])
        XCTAssertEqual(FaultLogDecoder.counts(all + [all[2]])[0], 2)
    }

    // MARK: Device settings

    func testChargeLimit() throws {
        XCTAssertEqual(ChargeLimitSetting.eighty.write.bytes, LE.f32(80))
        XCTAssertEqual(ChargeLimitSetting.eighty.write.path, "/u/bat/msoc")
        XCTAssertThrowsError(try ChargeLimitSetting(percent: 85))
        XCTAssertThrowsError(try ChargeLimitSetting(percent: .nan))
        XCTAssertEqual(try ChargeLimitSetting(percent: 90.2), .ninety)
        let d = ChargeLimitSetting.decode(LE.f32(95))
        XCTAssertEqual(d?.percent, 95)
        XCTAssertNil(d?.option)
        XCTAssertNotNil(d?.nearest)
        XCTAssertEqual(ChargeLimitSetting.decode(LE.f32(100))?.option, .full)
        XCTAssertNil(ChargeLimitSetting.decode(LE.f32(.nan)))
        XCTAssertNil(ChargeLimitSetting.decode([1, 2]))
        let w = ChargeLimitSetting.ninety.write
        XCTAssertTrue(w.accepts(readBack: LE.f32(90.3)))
        XCTAssertFalse(w.accepts(readBack: LE.f32(91)))
    }

    func testLowBatteryWarning() throws {
        XCTAssertEqual(LowBatteryWarningSetting.fifteen.write.bytes, LE.f32(15))
        XCTAssertEqual(LowBatteryWarningSetting.fifteen.write.path, "/u/app/lbws")
        XCTAssertThrowsError(try LowBatteryWarningSetting(percent: 5))
        XCTAssertEqual(LowBatteryWarningSetting.decode(LE.f32(20))?.option, .twenty)
        XCTAssertTrue(LowBatteryWarningSetting.isSupported(apiSeries: "AV"))
        XCTAssertTrue(LowBatteryWarningSetting.isSupported(apiSeries: "AZ"))
        XCTAssertTrue(LowBatteryWarningSetting.isSupported(apiSeries: "BA"))
        XCTAssertTrue(LowBatteryWarningSetting.isSupported(apiSeries: "ABC"))
        XCTAssertFalse(LowBatteryWarningSetting.isSupported(apiSeries: "AU"))
        XCTAssertFalse(LowBatteryWarningSetting.isSupported(apiSeries: "Z"))
        XCTAssertFalse(LowBatteryWarningSetting.isSupported(apiSeries: nil))
    }

    func testClockSync() throws {
        let policy = ClockSyncPolicy()
        let now = m8Day(0)
        let t = UInt32(now.timeIntervalSince1970)
        if case .inSync(let d) = try policy.decide(deviceBytes: LE.u32(t - 59), phoneNow: now) { XCTAssertEqual(d, -59) } else { XCTFail() }
        guard case .sync(let drift, let w) = try policy.decide(deviceBytes: LE.u32(t + 60), phoneNow: now) else { return XCTFail() }
        XCTAssertEqual(drift, 60)
        XCTAssertEqual(w.bytes, LE.u32(t))
        XCTAssertEqual(w.path, "/p/sys/time")
        XCTAssertTrue(w.accepts(readBack: LE.u32(t + 3)))
        XCTAssertFalse(w.accepts(readBack: LE.u32(t + 30)))
        guard case .sync(nil, _) = try policy.decide(deviceBytes: nil, phoneNow: now) else { return XCTFail() }
        guard case .sync(nil, _) = try policy.decide(deviceBytes: [1], phoneNow: now) else { return XCTFail() }
        XCTAssertThrowsError(try policy.decide(deviceBytes: nil, phoneNow: Date(timeIntervalSince1970: 1_000)))
    }

    func testDeviceName() throws {
        XCTAssertEqual(DeviceNameRule.sanitize("  My Proxy Is The Best One  "), "My Proxy Is The")
        XCTAssertEqual(DeviceNameRule.sanitize("Proxy\u{0007}\nName"), "ProxyName")
        let emoji = "ABCDEFGHIJKLMNO😀"
        XCTAssertEqual(DeviceNameRule.sanitize(emoji), "ABCDEFGHIJKLMNO", "never splits a 4-byte emoji")
        XCTAssertEqual(DeviceNameRule.sanitize("Café Café Café!!"), "Café Café Caf", "é is 2 bytes: 17 would overflow")
        XCTAssertLessThanOrEqual(DeviceNameRule.sanitize("ééééééééééééééééé").utf8.count, 16)
        XCTAssertThrowsError(try DeviceNameRule.write(for: "   "))
        let (name, w) = try DeviceNameRule.write(for: "Terpy")
        XCTAssertEqual(name, "Terpy")
        XCTAssertEqual(w.bytes, Array("Terpy".utf8))
        XCTAssertEqual(w.flags, [.truncate])
        XCTAssertEqual(w.path, "/u/sys/name")
        XCTAssertTrue(w.accepts(readBack: Array("Terpy".utf8)))
        XCTAssertFalse(w.accepts(readBack: Array("Terp".utf8)))
        XCTAssertTrue(DeviceNameRule.wouldChange(" x"))
        XCTAssertFalse(DeviceNameRule.wouldChange("x"))
    }

    func testOdometerAndTripReset() {
        XCTAssertEqual(OdometerReading.decodeCounter(LE.u32(1234)), 1234)
        XCTAssertEqual(OdometerReading.decodeCounter(LE.f32(1234)), 1234, "float32 firmware variant")
        XCTAssertNil(OdometerReading.decodeCounter([1, 2, 3]))
        let w = OdometerReading.tripResetWrites
        XCTAssertEqual(w.map(\.path), ["/p/app/odom/1/nc", "/p/app/odom/1/tm"])
        XCTAssertTrue(w.allSatisfy { $0.bytes == [0, 0, 0, 0] })
        XCTAssertFalse(w.map(\.path).contains("/p/app/odom/0/nc"), "lifetime odometer is read-only")
    }
}
