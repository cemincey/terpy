# M5 core: profiles, presets, slot sync, ramps (handoff)

Branch `claude/m5-core-78f222`, built 2026-11-10. This is pure logic in `Packages/TerpyKit`. No device I/O, no UI.
Verified with `swift test` on Windows (Swift 6.4.2): **82 tests, 0 failures** (59 new M5 tests plus the existing ones). No compiler warnings in M5 files.

## What exists

| File | What it holds |
|---|---|
| `Profiles/ProfileLimits.swift` | `ProfileLimits`: min/max/warn °F, time, boost, hot-chamber 480, name 16/32 bytes, 4 slots. Corrects itself so max stays ≤ 590 and below the 600 cutoff. `rampCeilingF` = min(warn, max, 590). |
| `Profiles/Profile.swift` | `Profile` (every §7.6 field), `isTerpyEnhanced`, duplicate, usage. `ProfileName`: sanitize for write (≤16 UTF-8 bytes, never splits a character, strips control chars) and decode on read (≤32 bytes, stops at NUL). |
| `Profiles/ProfileValidation.swift` | `ProfileValidator.validate`: clamps, and lists each clamp in `adjustments` (field, reason, requested → applied). NaN or ∞, an empty name, or a malformed color goes in `errors`, which blocks writes. Values above warn go in `warnings`. |
| `Profiles/Presets.swift` | `Preset` (Appendix B shape plus `usesDeviceMinimum` and `intent`). `BuiltInPresets.json` holds the eight §7.4 presets as a JSON string literal. `makeProfile(limits:)` returns a clamped `ProfileValidation`. |
| `Profiles/SlotSync.swift` | `SlotField` (write order temp → time → name → color → boost temp → boost time; `deviceKey` = `name/temp/time/colr/btmp/btim`), `SlotValues`, `SlotSnapshot` (decoded + raw bytes), `SlotVerifyRule` (±0.6 °C, ±0.5 s, exact), and `SlotSyncPlanner.plan` / `restorePlan`, which produce the diff, backup, ordered steps, rollback steps, interlocks, and clamps. |
| `Profiles/SlotSyncExecutor.swift` | `protocol SlotIO` (write a step, read back logical or raw). `SlotSyncExecutor.execute` writes, reads back and verifies each field, retries a failed write once, and stops at the first failure. The report's `rollbackSteps` hold only the attempted fields; `rollback(_:)` runs them when the user accepts. |
| `Profiles/SlotSets.swift` | `SlotSet`, `SlotSetPlanner.plan` (one combined diff; problems for duplicate or out-of-range slots and missing profiles or snapshots), `execute` (stops after the first failed slot). |
| `Heat/RampCurve.swift` | `RampCurve` / `RampKeyframe` (encoded as `[s, °F]`) / `RampBoost`, with step, linear, ease-in and ease-out. `snapped()` snaps to 5 °F / 1 s. `validated(limits:)` sorts, clamps to [min, ramp ceiling] and [0, maxTime], caps at 16 keyframes, and drops bad boosts. |
| `Heat/RampShape.swift` | MinceWare parametric shapes (terp, rise, banger, finish, match × 6, custom) and `ParametricRamp.targetF` = clamp(round(base + intensity·offset), min, ceiling), with intensity 0.5–1.5. |
| `Heat/RampPacer.swift` | `RampPacing` (floors of 0.6 s and 2 °F; standard 1.5 s; safe 1.2 s / 3 °F) and `RampPacer`. |
| `Heat/RampGovernor.swift` | `RampGovernor` state machine: live → boostOffset → none. `RampGovernorMemory` (preferred mode, learned tmpo caps of +15 / −60 that only tighten, safeMode) is Codable for per-device persistence. |
| `Heat/RampEngine.swift` | `RampSource` (curve or parametric), `RampSafety.clamp` (the last-line clamp), `RampEngine.schedule` (preview), the live `RampEngine.tick` / `didPerform` / `linkLost` / `cancel` / `drainOutbox`, `protocol RampSink`, and `step(_:sink:)`. |

## Integration (M5 proper) — what to wire

1. **SlotIO adapter** over M1's session: map `SlotField.deviceKey` to M1's `ProfileField`, and write `/u/app/hc/N/<key>`.
   - Logical temps arrive in °F; convert to °C in the *detected* format (f32 or i10).
   - Time goes in the learned unit. Never write a time in an unproven unit (§6.6), so throw instead.
   - Name: writeShort with **truncate**.
   - Color: CBOR with truncate.
   - `.raw` steps go byte-for-byte.
   - `readBack(raw: true)` must return `.bytes`. Logical read-back returns `.tempF`, `.tempDeltaF`, `.seconds`, `.text` or `.bytes`.
2. **Before any slot write:** persist `plan.backup` (and the first-connect byte-exact backup of all 4 slots). Show `plan.changes` as the diff and `plan.adjustments` as "clamped" badges. Run only if `plan.canExecute`. On failure, *offer* `SlotSyncExecutor.rollback(report)`; never run it automatically.
3. **`SlotWriteContext`:** set `isHeating` = state ∈ {preheat, active, ready, fade}, and `chamberF` = the latest chamber temperature. An unknown chamber temperature blocks the write (deliberate).
4. **RampSink adapter:** `writeLiveTarget` → `/p/app/thc/temp` (detected format, °F→°C); `writeBoostOffset` → `/p/app/tmpo` (°F delta → °C delta); `requestBoost` → `/p/app/mc` ← 9. The adapter should clamp again, using M1's limits.
5. **Each read-loop tick while a ramp is bound**, call `engine.step(RampTickInput(...), sink:)` with:
   - `elapsedS` and `totalS` already converted from the learned unit;
   - `isHeating` from the state enum;
   - `sessionTargetF` = the cycle's starting target (`ttag`), which is captured once as the base;
   - `heaterCommandF` = the latest `/p/app/htr/tcmd` in °F (about every 1.5 s is enough).
   On disconnect, call `engine.linkLost(atS:)` and log "ramp interrupted". Persist `engine.memory` per device.
6. **After a tmpo write**, read it back and call `observeBoostOffsetReadBack` so the engine learns the firmware cap.

## Decisions made here (fold into `docs/DECISIONS.md` at M5 integration)

- **Own limits type.** M5 uses its own `ProfileLimits` instead of `HeatLimits`, so it doesn't collide with M1's changes. Integration should build `ProfileLimits` from M1's per-device limits. M5 has private °F/°C helpers (`M5Units`) for the same reason.
- **Name limit counts UTF-8 bytes,** not characters. This is safest for a byte-limited device, and the UI counter should count bytes too (`ProfileName.byteCount`).
- **Ramp ceiling = min(warn, max, 590),** per MinceWare and §7.5. With the default warn of 560, **Max Vapor's 555→590 ramp is clamped to 560.** The clamp is reported. Raising warn to 590 removes it.
- **Within-tolerance values are skipped.** The diff leaves out fields whose old and new values are within the read-back tolerance, to avoid flash wear. An empty profile color means "keep the device's color".
- **Pacing.** The default is 1.5 s / 2 °F (§7.5). Floors of 0.6 s / 2 °F are enforced in `RampPacing.init`. After a mid-ramp link loss, the next run uses the slower of the configured pacing and 1.2 s / 3 °F.
- **The ≥2 °F rule can leave a ramp up to 1 °F short** of its final keyframe or ceiling. This is spec-compliant (MinceWare behaves the same) and errs low.
- **Governor details:**
  - Failures are counted *consecutively*; a verified write resets them.
  - Two refused writes count like two failures.
  - Only one verification is in flight at a time.
  - After a failure the pacer re-anchors on the heater reading, so the value is re-sent.
  - When both paths fail, the ramp stops, sends `writeBoostOffset(0)` as clean-up, and resets the preferred mode to `live` so the next session probes again.
  - The session itself always continues.
- **Boost-offset base** is the session's starting target, captured once, so offsets don't compound.
- **Device boosts in a ramp** fire only if the device's boost delta is known *and* current target + delta ≤ warn. A boost more than 3 s late is skipped (the "ramp follows the slot" late-join case).
- **No start action exists.** `RampAction` has no start case and the engine never acts while `isHeating == false` (§12.1). Tests cover this.

## Likeliest mistakes for whoever integrates

1. **Passing °C into M5 APIs.** Every M5 API is °F, and boost temp is a °F *delta*: convert deltas with ×5/9 and no 32 offset.
2. **Passing raw elapsed/total in the device's unit** (centiseconds, t5 …) instead of seconds. Curves would run 100× slow or fast.
3. **Feeding `sessionTargetF` the live target that the ramp itself just wrote.** It must be the cycle's original target, or the boost-offset deltas will drift.
4. **Not feeding `heaterCommandF`.** With no reading the governor never verifies and stays `live` forever. That is safe, but it never falls back.
5. **Treating an unknown time unit as seconds** in the SlotIO adapter. It must throw instead, which makes the executor report `writeFailed` before anything after it is written.
6. **Auto-running rollback.** It's an *offer* (§7.6 step 6).
7. **Forgetting `drainOutbox()`** when not using `step(_:sink:)`. A refusal that ends the ramp leaves `writeBoostOffset(0)` there for the next tick.
8. **Time conflict on the Session preset.** Its step keyframe ends at 90 s, while the default `maxTimeS` is 120, so it fits. A lower device max time would clamp it, and that clamp is reported.

## Open / not done (device-only or out of scope)

- Whether `thc/*` writes are honored mid-session, and tmpo's real cap and sign behaviour (§13). The governor is built to adapt to either.
- Whether a slot write needs `hcs` re-selection. The executor doesn't re-select.
- Live time writes (`/p/app/thc/time`, MinceWare's `setLiveTime`) for parametric lengths are not modelled. Add them at integration if wanted.
- Library CRUD/search/reorder/undo and JSON import/export UI belong to the app. The models are Codable.
- There is no `Resources/Presets.json`. The presets are embedded as a string, as the brief asked.

## Close-out

- Done when: tests pass locally and this handoff is written. Both are true.
- Not done here: `docs/STATUS.md` / `docs/DECISIONS.md` (left for the integrating session as instructed), CI, and on-device checks.
