# M8 core — Care, Persistence, Stats (pure logic) — handoff

Branch `claude/m8-core-cfd1fa` · 2026-11-11 · Sources read: `TERPY_MASTER_PROMPT.md` §5.2, §6.7, §7.3, §7.9, §7.10, §11, §12; `docs/research/02-puffco-official-protocol.md` (§3–6 path table, device care); `docs/research/03-minceware-and-puffsn0w.md` §B (fault codes 0–17); `docs/handoff/M7-core.md`. Vault not read (self-contained package work).

## Status

**Done, pure-logic core only.** `cd Packages/TerpyKit && swift test` → **284 tests, 0 failures** (Swift 6.4.2, Windows, fresh shell). 43 of them are new (`M8CareTests` 22, `M8PersistenceTests` 11, `M8StatsTests` 10). No warnings in the new folders. Not built: the SwiftData models, the Settings/Care/Stats screens, `UNUserNotificationCenter` wiring, the Files-folder auto-backup and the BLE reads/writes (they belong to M8 integration in the app).

Only new files. Nothing in `Protocol/`, `Device/`, `Mock/`, `Util/`, `Profiles/`, `Heat/`, `Lighting/`, `Faceoff/`, `Package.swift`, `docs/STATUS.md` or `docs/DECISIONS.md` was touched.

| File | Contents |
|---|---|
| `Care/CareCalendar.swift` | Calendar helpers. Each takes an explicit `Calendar`: `dayKey` (`yyyy-MM-dd`), `daysBetween`, `addingDays`, `at(hour:)`, and `gregorian(timeZone:)` with Monday-first weeks |
| `Care/CareModels.swift` | `CleaningReminderRule` (dabs and/or days, clamped 1–500 / 1–90), `CleaningBaseline` → `CleaningReminderStatus`, `CarePartKind`, `TrackedPart`, `MaintenanceAction`, `MaintenanceLogEntry`, `CareState` (aggregate; `record(_:)` applies side effects) |
| `Care/BatteryCare.swift` | `BatteryLevelSample`, `BatteryLevelHistory` (validates and thins input; capped at 2 000 samples / 60 days; `chargedPercent`, `chargeSessions`), `BatteryCareTips` |
| `Care/DeviceSettingsModels.swift` | `DeviceSettingWrite` (path + bytes + flags + read-back rule), `DeviceSettingError`, `ChargeLimitSetting` 80/90/100 (f32), `LowBatteryWarningSetting` 10/15/20 (f32, api ≥ "AV"), `FirmwareSeriesOrder`, `ClockSyncPolicy` (≥ 60 s), `DeviceNameRule` (≤ 16 UTF-8 bytes), `OdometerReading` + trip reset writes, `DeviceSettingsSnapshot` |
| `Care/FaultLog.swift` | `FaultLogCode` 0–17 (title, severity, fix), `FaultLogEntry` `[epoch u32 LE][code u8]`, `FaultLogDecoder` (single, packed buffer, padding skip, recent 20, counts) |
| `Care/WarmQtipPlanner.swift` | `WarmQtipPlanner` state machine → `WarmQtipCue`s. It has no start-heat cue at all |
| `Care/ReminderScheduler.swift` | `LocalNotificationRequest` (framework-free), `ReminderPreferences`, `ReminderScheduler.plan(_:)` (cleaning due/projection, part replacement, signing expiry) |
| `Persistence/SessionHistory.swift` | `SessionHistoryRecord` (+ telemetry points); `counted` comes from `SessionQualityGate` (≥ 20 s and ≥ 450 °F); care cycles never count |
| `Persistence/SettingsSnapshot.swift` | `TerpySettingsSnapshot`: every §7.10 App setting plus the device snapshot. Bad or missing fields decode to defaults; temperature caps are clamped |
| `Persistence/BackupDocument.swift` | `DeviceSlotBackup`, `FaceoffBackup`, `TerpyBackup` (v1), `BackupError`, `BackupMigration`, `BackupCodec` (version probe, migration path, decode), `TerpyISO8601` |
| `Persistence/RestorePreview.swift` | `RestoreMode` (replace/merge), `CollectionDiff`, `SettingChange`, `RestorePreview` (+ `lines`), `RestorePlanner.preview/apply` |
| `Persistence/Repositories.swift` | Repository protocols, `TerpyDataStore` typealias, `BackupService.snapshot/restore`, `InMemoryTerpyStore` actor |
| `Stats/StatsAggregator.swift` | `StatsAggregator`: summary, day/week/month buckets (empty ones included), profile usage, best Rip Scores, heat map (levels 0–4), recent pace, faceoff records per bot |
| `Stats/PacingStats.swift` | `ToleranceBreak`, `PacingSummary`, `ToleranceBreakSummary`, `PacingStats` (returns nil unless enabled; a banned-word list for neutral copy) |
| `Stats/Export.swift` | `CSVWriter` (RFC 4180, CRLF, formula guard), `TerpyExport` (sessions/maintenance/daily CSV, sessions JSON, backup JSON) |
| `Tests/TerpyKitTests/M8CareTests.swift`, `M8DataTests.swift` | All of the above, including an exact backup round-trip, the migration framework, a store → encode → fresh store restore, time-zone cases and a Warm Q-tip fuzz |

## How the app uses it (integration sketch)

1. **SwiftData:** one `@Model` per collection that maps to and from the TerpyKit value types. One `@MainActor` store class conforms to `TerpyDataStore`. Backup and restore are then `BackupService.snapshot(of:at:)` and `BackupService.restore(_:into:mode:now:)`.
2. **Backup file:** `BackupCodec.standard.encode(...)` → write `TerpyBackup.suggestedFileName(...)`. **Restore:** `decode` → `RestorePlanner.preview(current: snapshot, incoming:, mode:)` → show `preview.lines` → on confirm, `BackupService.restore`.
3. **Sessions:** the M4 recorder builds a `SessionHistoryRecord(…, isCare: preset.countsTowardStats == false)`. The gate runs in `init`.
4. **Reminders:** after every session, log entry or settings change, the app removes the pending `ReminderScheduler.identifiers(care:)` and adds `ReminderScheduler.plan(...)`. Pass `dabsPerDay: StatsAggregator(...).recentDabsPerDay(now:)`.
5. **Device settings:** send `ChargeLimitSetting.x.write`, `LowBatteryWarningSetting.x.write`, `DeviceNameRule.write(for:)` and `OdometerReading.tripResetWrites` through the write queue, read back, then check `write.accepts(readBack:)`. On connect: `ClockSyncPolicy().decide(deviceBytes:phoneNow:)`.
6. **Fault log:** read `/p/logv/flt/*` (the select/curr/entr protocol is M8 BLE work) → `FaultLogDecoder.decodeEntries` → `recent(…)`.
7. **Warm Q-tip:** `begin` → render cues. Feed `observe(WarmQtipObservation(time: clock.now, state:, chamberTempF:))` from the telemetry stream. `offerStart` only shows a button wired to the normal interlocked Start. On `swabDone`, record `MaintenanceLogEntry(action: .qtipClean)`.

## Decisions made here (for whoever owns `docs/DECISIONS.md`)

- **Backup dates are Apple reference-date numbers** (`.deferredToDate`), so they round-trip bit-exactly. ISO 8601 drops sub-second precision, which would mark every session "changed" in a restore preview. ISO strings are still accepted on read. CSV and JSON *exports* use ISO 8601.
- **Migrations run on the raw JSON tree** (`[String: Any]`), one step per version, only when the file is older than the app. A current-version file never goes through `JSONSerialization`, so no precision is lost. Newer files are refused (`newerVersion`). `BackupCodec.standard` has no migrations yet (v1 is current). The tests prove the framework with a synthetic v1 → v3 codec.
- **Tolerant decoding everywhere.** Every backup section is optional on decode, and settings fall back field by field (an unknown enum value becomes the default), so an old or hand-edited file still restores.
- **Replace-mode restore always keeps local first-connect slot backups.** They are the only path back to the factory slots (§7.10 "restore original profiles"). Merge mode: the backup wins on an ID clash and nothing is removed. The newer cleaning baseline is kept, and battery samples are unioned by timestamp.
- **The restore preview diffs current → result of apply**, not current → backup, so it shows exactly what applying will do.
- **Only counted, non-care sessions feed stats.** The summary reports not-counted and care sessions separately.
- **Cleaning-reminder baseline:** a cleaning action resets it only for the device in general or for a chamber/atomizer part, never for a carb cap or glass. A back-filled older entry never moves it backwards. `partReplaced` re-installs the part.
- **Reminder delivery** goes out at a local hour (default 10:00). Dab-count rules are projected from recent pace when one is given; otherwise they fire at the next re-plan once reached. Signing-expiry warnings come 2 days before by default.
- **Warm Q-tip "right moment"** = after the owner-started cycle ends, while the chamber is warm. The window closes below 150 °F or after 90 s, with an optional max-temp gate. All [UNCONFIRMED].
- **Pacing and breaks** return nil unless switched on. Copy is facts only, and tests scan it against `PacingStats.bannedWords`.
- **Heat-map level** = ceil(4 × dabs ÷ busiest day in range).
- **Odometer decode:** u32 by default. A u32 above 10 M that is a sane float32 is read as the float (§6.7 notes a float variant).

## Likeliest mistakes (check these first)

1. **The fault-code fixes are mine, not Puffco's** [UNCONFIRMED]. The research gives names only, and `fixConfirmed` is `false` for all 18. Check them against Puffco's support pages before shipping. Code names and numbering come from MinceWare via report 03 and are not verified on the Proxy.
2. **Fault-entry byte order and layout** (`[u32 LE][u8]`, 5-byte stride for packed reads) are an assumption [UNCONFIRMED]. The `/p/logv/flt/{begn,end,sel,curr,entr}` cursor protocol is not modelled here.
3. **Low-battery warning gate:** `FirmwareSeriesOrder` compares letter codes by length, then lexically ("AV" ≤ "AZ" < "BA" < "ABC"). If Puffco's api-series ordering differs, the row hides or shows wrongly.
4. **The charge limit on the device can be 50–100** (the official app allows it). `decode` returns `option == nil` plus `nearest` for values Terpy doesn't offer. Don't write `nearest` back without the owner choosing.
5. **Backups aren't byte-deterministic.** M6's `PhaseLighting` encodes its `[LightingPhase: …]` dictionary as a key/value array in hash order. Value equality holds; byte diffs between two backups are noisy. A fix belongs in `Lighting/` (owner: M6), e.g. a `CodingKeyRepresentable` key or a custom encode.
6. **Time zones:** every API takes a `Calendar`. Pass the phone's (`CareCalendar.gregorian(timeZone: .current)`), never a UTC one, or late-evening sessions land on the wrong day.
7. **`SessionHistoryRecord` may overlap M4's recorder type.** M4 isn't on `main` yet. If M4 adds its own session model, map it into this one rather than keeping two persisted shapes.
8. **`InMemoryTerpyStore` keeps insertion order.** A real SwiftData store must return profiles, presets and the rest in a stable order, or restore round-trip comparisons (and the preview) will report false changes.

## Close-out

- Verified: `swift test` on Windows, fresh shell, 284/284. Not run: the Linux Swift 6.0 CI job. The code avoids newer APIs and uses no `String(format:)` integer specifiers; only `%.Nf` for doubles.
- Device safety (§12.1): nothing here starts heat. Warm Q-tip has no start cue. Temperature caps clamp to `HeatLimits` (≤ 590 °F). Every device write carries a read-back rule. The trip reset never touches the lifetime odometer.
- Next: the M8 app integration (SwiftData models + `TerpyDataStore` conformance, the Settings/Care/Stats screens, notification wiring, fault-log BLE reads), then on-device checks of the [UNCONFIRMED] items above at the final live test.
