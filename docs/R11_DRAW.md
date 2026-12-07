# R11 — the draw meter

_Started 2026-12-05. Owner report: "everything works, only the draw meter is non-functional. It
does not measure draws at all or accurately. The best one is Emberline's."_

## 1. What was wrong

The Heat path fed `/p/app/led/dif` into `DrawNormalizer` (MinceWare's transformed `$r`). That
normalizer assumes a **proportional, slowly moving raw signal**: it tracks a baseline, adapts a
span from pull peaks, and starts a pull when lift exceeds a fraction of the span.

Emberline's labeled Proxy capture shows `led/dif` is not that signal:

- a pull jumps the reading to **1.0 within ~0.4 s**;
- it sits pinned at 1.0 while the pull continues;
- it holds near 1.0 for roughly **0.9 s after the pull**;
- then it fades over about **5 s** (0.8, 0.5, 0.3…);
- idle wobble reaches **~0.4**;
- the reading is only live while `/p/app/led/dia` is **above zero**; otherwise the device freezes
  it on its last value.

The old path made that worse in four ways:

| # | Problem | Effect |
|---|---------|--------|
| 1 | Draw was read inside the full serial poll (~1.5–3 Hz), not watched | The rise/fall of a short pull fell between samples |
| 2 | Idle wobble (up to 0.4) exceeded the `.live` start threshold (0.03–0.12) | Fake pulls, fake peaks, a baseline stuck by `freezeBaselineInPull` |
| 3 | A pinned 1.0 was normalized through an adaptive span | The bar pegged or moved for the wrong reason; a real pull could be absorbed |
| 4 | `dia` was never checked | A frozen reading looked like a permanent draw or a dead sensor |

`DrawSignalMonitor` also called a pinned 1.0 "flat" after 5 s, which is exactly what a long pull
looks like on this sensor.

## 2. What changed

### 2.1 A direct 0–1 detector (`InhaleMeter`, TerpyKit)

New pure value type in `Packages/TerpyKit/Sources/TerpyKit/Heat/InhaleMeter.swift`:

- pull starts at **0.90**, ends at **0.86** (hysteresis);
- idle values never rise the bar; the bar only decays outside a pull;
- the sensor's **0.55 s start lead** and **0.60 s release lag** are corrected for the hit time;
- a pull counts as one puff only after **0.45 s** of corrected duration;
- a frozen reading ends at `maxPullS` instead of becoming an eternal pull;
- `live: false` (`dia <= 0`) ends a pull without treating the frozen value as a draw.

`DrawSensorMode` selects it: `.direct01` for the Proxy, `.adaptive` for everything else.

### 2.2 Fast draw sampling in `DeviceStore`

- A dedicated task reads `led/dif` every **180 ms** (**~5.5 Hz**) while a cycle is running.
- The full poll passes `includeDraw: false` while that task is active, so total BLE requests stay
  close to before.
- The task is foreground-only. Background cycles keep the existing poll/watch path.
- Readings are only counted at **Ready / Active / Fading**; preheat is ignored so a heater
  artifact cannot count as a pull.
- `latestDrawRaw` is still updated for Faceoff, and `DrawSignalMonitor` still records raw samples
  for Sensor check and the diagnostics export.

### 2.3 `dia` gate and a clear message

`DeviceSession.readDrawAlpha()` reads `/p/app/led/dia` as float32 once a second. If it is 0, the
meter shows **"Draw sensor paused — React to inhale is off. Turn it on in Tune → Lights → Motion."**
The app never writes `dia`; enabling it is the owner's action in the existing Lights editor.

### 2.4 One UI vocabulary

`DrawMeter` now shows the live hit time (`Hit 3.2 s`) while pulling, then the puff count. A short
blip is not a puff. The hidden Live screen and Dab use the same component. `drawSensorPaused`
replaces the meter only when the sensor is genuinely frozen.

### 2.5 Recorder and history

`CycleRecorder` owns both detectors. In direct mode it keeps a per-cycle puff count, restores it
across a parked reconnect, and writes the current draw level into the 1 Hz graph points even on
polls that carried no draw read of their own. `RecordedCycle.drawCount` uses the active counter.
No existing adaptive path changed.

## 3. What was deliberately not changed

- **Faceoff / Rip Score** still use `DrawNormalizer` and raw samples. They were not reported broken
  and their scoring thresholds are tuned to the adaptive shape. R11's next slice can move the
  live-round bridge to `InhaleMeter` once a real cycle has been captured.
- **Peak Pro** keeps `.adaptive`; its sensor behavior is not the Proxy's.
- **No new device writes.** The only new traffic is read-only: `led/dif` and `led/dia`.
- **No heat path change.** The fast sampler cannot start, stop or boost; `DeviceStore.startHeat()`
  remains the only `UserHeatRequest` builder.

## 4. Verification

- TerpyKit: **701 XCTest, 1 skipped, 0 failures**, including 8 new `R11DrawTests`:
  idle wobble, a real pin, a short blip, a frozen reading, release decay, recorder pull count,
  fast-draw ingestion and the adaptive default.
- `swiftc -parse` clean on 286 files.
- `check-spacing.ps1`, `check-haptics.ps1` pass.
- IPA: run `47484012787` green (2.4.1, build 13). `build-output/r11/Terpy-2.4.1-unsigned.ipa`
  (8.0 MB); Info.plist 2.4.1 / 13, widget embedded at the same version, new symbols in the binary.
- Hardware: **not verified**. The first real cycle is the test that matters.

## 5. What to check on the phone

1. Start a cycle and let it reach Ready.
2. Take a short pull, a normal pull and a long pull.
3. The bar should rise only while pulling; the label should show `Hit x.x s`; the count should
   increase on release.
4. After the pull, the bar should drop within a fraction of a second, not hang for five seconds.
5. If the meter says **Draw sensor paused**, open Tune → Lights → Motion and turn on **React to
   inhale**, then repeat.
6. Settings → Advanced → Diagnostics → Sensor check should show **Proxy 0-1 (direct)**, the live
   hit time and the puff count.
7. Play one bot round: pulls should increment `Pulls`, `Hit x.x s` should rise, and no `too hard`
   line should appear on the Proxy.
8. Pull a capsule while a rarity is partly owned: the item must be one you don't own yet. When the
   whole collection is complete it should say **Every item collected** and pay Terps.
9. Start a Bot's Rules round: the card must show the current bot's temp and **Ready** must stay
   blocked until that preset is loaded. Start a Your Rules round after a Bot's Rules match: the
   profile must be restored (or you must tap **Keep it**) before **Ready** unlocks.

## 6. R11b — the bot games were the missing half

The R11 fix covered the Dab/heat meter only. The owner's next report was specific: bot games either
did not register a pull or registered it as maximum strength, while the heat recorder in the same
cycle counted three pulls. That split confirmed the remaining path.

`FaceoffStore` and `RipScorer` were still feeding the Proxy's raw `led/dif` into `DrawNormalizer`.
On the Proxy that signal sits at 1.0 during a pull, so the first pull normalized to a maximum, the
normalizer then drifted its baseline up to the pinned value, and later pulls had no lift left. The
round's Rip Meter therefore pegged, the score was built from the wrong levels, and the hard-pull
watch fired on every pull.

R11b closes that path without touching the adaptive one:

- `FaceoffSample` gained optional `drawLevel` / `drawPulling`. Old archived samples decode with
  both nil because the fields are optional in the synthesized Codable form.
- `RipScorer` uses the direct fields when present: pull boundaries come from `drawPulling`, levels
  from `drawLevel`, and `drawPeaks` returns the carried peaks unchanged. Smoothness is neutral
  because the sensor does not report it; hard-pull penalties are skipped because the signal
  saturates for every pull. Adaptive scoring is byte-for-byte the old path.
- `FaceoffStore` reads the heat recorder's direct level during a Proxy round, shows `Hit x.x s` and
  the per-round pull count, and no longer calls `faceoffDraw()` (one less read in the round loop).
- Calibration is unchanged. Its raw pull detection still works on the Proxy, and the peaks it
  saves are simply unused in direct mode.

Capsules were the other report. `CapsuleMachine.pull` now excludes owned items before picking;
the rolled rarity is honoured when it still has something new, otherwise the nearest rarity with a
new item is used (ties go to the better rarity). When every eligible item is owned, the capsule
pays Terps under the existing `capsuleDuplicate` ledger entry. The reveal card, wheel reveal,
VoiceOver text and odds sheet now say "every item collected" instead of showing duplicate items.

Verification for this slice: 705 XCTest (0 failures), parse clean on 286 files, both gates pass,
and IPA run `47518132797` is green. Artifact: `build-output/r11b/Terpy-2.4.2-unsigned.ipa`
(2.4.2 / build 14, widget embedded). Hardware is still the real test.

## 7. R11c — the three things the real round exposed

The next on-device report was precise: a full rip was not counted, the first ten seconds of heating
registered as a rip, and bot rounds ran at 570 °F whatever the bot or preferred temp was. Those are
four separate defects.

**Live pulls were subtracted from a counter that resets.** `FaceoffStore` remembered
`heat.liveDrawCount` when the round opened and subtracted it for every tick. `CycleRecorder` resets
that count on `cycleStarted`, so after any earlier cycle the first pulls of the new round were
hidden (the recorder could log three while the screen showed none). The live `Pulls` now counts
false → true transitions of `heat.isDrawing` and does not depend on the recorder's cycle count.

**The preheat reading was live at Ready.** The Proxy holds its last preheat value and fades it. The
direct detector started timing on the first high sample, so the fade became one long fake hit.
`InhaleMeter` now arms only after one live sample below `armBelowLevel` (0.6). In direct Rip Score,
samples before `windowOpen` are also excluded from pulls and puffs, so a pre-window artifact cannot
score.

**Short dips split a rip.** A drop below 0.86 closed the pull immediately, and the rest of the same
rip became a second short hit. A dip shorter than `mergeGapS` (0.7 s) now stays one pull. The hit
clock ends at the first low sample, so merging does not add time; the bar still falls.

**The round heated a stale profile.** Bot's Rules wrote the preset only after a manual load, but
`startCountdown` did not require it. `FaceoffStore` then scored against `loaded` (the previous
bot's preset) while the device heated whatever profile was still active. Your Rules could also run
on a profile a previous Bot's Rules match changed; the session log shows a Seth Rogen (balanced
510 °F) round heating the Max Vapor profile at 575 °F. Now:

- `needsPresetLoad` checks the active slot too.
- `heatSetupBlocker` blocks `Ready` with a plain reason when the heat settings do not match the
  round. Bot's Rules must load the current bot's preset; Your Rules must restore the saved profile
  or the owner must tap **Keep it**.
- The pre-round card has the Restore / Keep it choice, and switching to Your Rules restores the
  profile automatically.
- `loadFaceoffProfile` returns the clamped values and the card shows the real target, including a
  never-exceed cap. A 575 °F request applied as 570 °F is labelled that way and scored against
  570 °F.

Verification: 708 XCTest (0 failures), parse clean on 286 files, both gates pass, and IPA run
`47563169836` is green. Artifact: `build-output/r11c/Terpy-2.4.3-unsigned.ipa` (2.4.3 / build 15,
widget embedded). Hardware is still the real test.

## 8. R11d — the thresholds were fitted to the wrong device

The next report was blunt: only an extremely hard pull registered, and the first ~30 seconds still
counted as one rip. The 30 s figure is `maxPullS`, the stuck guard, which proves a pull was being
started at the top of the cycle and simply never ended.

**The fixed start was the problem.** One labeled capture pegged at 1.0 within 0.4 s, so the
detector used 0.90. This Proxy's normal pull is lower; only a hard pull crossed the line. The
detector now learns the cycle's quiet floor and starts when the reading rises 0.10 above it, with a
0.50 absolute floor above the documented idle wobble. A 0.55 pull on a low-rest device counts, and
so does a 0.75 pull on a device resting at 0.6.

**A held high value is a floor, not a pull.** The first live sample after Ready becomes the floor.
It cannot rise above itself, so the held preheat value no longer starts a 30 s hit. As the value
fades, the floor follows it down quickly; as it drifts up, the floor follows slowly, so noise does
not raise the bar. The end level is the higher of 0.34 and floor + 0.05, kept below the start.

**Heat-up is not live.** `drawLiveNow` now requires the chamber to be within 15 °C of its target
(or a cycle joined at temperature). A Proxy can report `active` while it is still climbing; the
phase label alone was not proof that a pull could happen. This is the gate that makes the first 30
seconds impossible to score, independent of the detector.

The minimum pull is 0.35 s so a quick sip is not discarded. Merge gap, lag correction, the 30 s
guard and the direct Faceoff scoring are unchanged. Everything is still read-only.

Verification: 712 XCTest (0 failures), parse clean on 286 files, both gates pass. IPA pending.

## 9. Next

- Play one real bot match on the Proxy and confirm a **soft** pull raises `Pulls` and `Hit`, the
  heat-up adds nothing, and no "too hard" line appears.
- If a soft pull still misses, open Sensor check, take one pull, and send the **Cycle capture**
  (min / max and CSV) with the diagnostics export. That is the only way to know this device's real
  resting and pull levels.
- Tune the 0.50 / 0.10 / 0.35 constants from that capture if the hit times feel short or long.
- Add a "draw sensor paused" one-tap route to Lights → Motion (deep link), so the fix is two taps.
- Remove the hidden Live route after one release.

## 10. R12 — the 180 ms sampler and the 5 s tail

The next owner report was four symptoms at once: extra/phantom pulls, wrong hit time, Faceoff
scoring off, and a meter that sometimes froze on "paused". No capture came with it, so the fix
started from the sensor shape already in §2.1.

**Sampling was too slow.** At 180 ms a 0.35 s sip is only two samples, and a single noisy sample
could start a pull. The fast sampler now runs at 50 ms (about 20 reads/s while a cycle is running),
and Faceoff's live loop moved from 200 ms to 50 ms. Neither adds BLE traffic beyond the existing
`led/dif` reads.

**The tail was inside the hit.** The Proxy pins high, holds ~0.9 s after the pull, then fades over
~5 s. The old end threshold (0.34) only fired near the end of that fade, so a 1 s rip could report
2-5 s. The detector now treats a fall of 0.10 below the pull's peak as the release, closes a deep
release in 0.10 s, merges a shallow dip for 0.7 s, and subtracts the 0.9 s hold plus the 0.55 s
start lead. A pinned reading that never releases is discarded after 30 s instead of recorded.

**The hold was the phantom.** After a close, the quiet floor is set to the level at release. A
sensor still sitting at 0.9 is now the floor, not 0.1 above it, so the fade cannot immediately
start a second pull. A pause clears the floor again, so the first live sample after Ready becomes
the new floor instead of being measured against an empty one. A start also has to hold for 0.12 s
before it can count, which removes the one-sample spike.

**Faceoff timing.** Direct-mode pull segments subtract `postHoldS - startLeadS` (0.35 s), so the
timing component sees the rip, not the sensor tail. The pull count is still the detector's rising
edge, so a merged dip stays one pull.

**Paused is not a dead end.** The Dab meter keeps the paused explanation and adds one tap to
Light → Motion. It never toggles the device; `dia` is still the owner's switch.

Verification: 718 XCTest (1 skipped, 0 failures; new tests for one-sample noise, two sips, hold/fade
hit time, pinned discard, the pause phantom guard and Faceoff hold), parse clean on 297 files,
spacing/haptics/UI-contract gates green. IPA pending. If a soft pull still misses, export the Cycle
capture from Sensor check: the new rows show the last corrected hit and any discarded pulls.

## 11. R13 — the sensor does not need the lighting switch, and the pearls

The owner reported the paused card in Faceoff and elsewhere, and asked for the draw sensor to work
regardless of the lighting "React to inhale" setting. §10's `dia` gate is therefore retired.

**`dia` is not a liveness flag.** `led/dif` is read every 50 ms and taken at face value. A frozen
reading cannot rise above its own floor, so it never becomes a pull; the detector does not need a
second path to say "paused". `dia` stays visible as `Lighting alpha` in Sensor check and is still
never written. If the device really freezes `dif` with `dia` at 0, the meter will stay empty — that
is a firmware limit, and the only remaining lever would be an owner-approved write to `dia`.

**Terp pearls change the signal, not the heat.** A pearl rattles and blocks air, which adds
one-sample knocks and short dips mid-pull. `TerpPearlSize` (None/3/4/5/6 mm) widens the start
confirmation (0.12-0.20 s) and merge window (0.7-1.1 s) and lowers the rise a pull needs
(0.10-0.07). It is set in Settings -> Device -> Draw sensor, persisted, and pushed into
`CycleRecorder` only. Temperature, time, boost and every write path are untouched.

**Faceoff temperature climbing.** An armed ramp on the active slot keeps raising the device target
after the round's fixed target, so temperature adherence would score against the wrong curve.
`heatSetupBlocker` refuses the round and names Studio -> Ramp. The owner disarms it; Terpy does not.

Verification: 723 XCTest (1 skipped, 0 failures; R13 pearl tuning, chatter, rattle and persistence
tests), parse clean, spacing/haptics/UI-contract gates green. On-device confirmation is still needed
for a pull with the lighting switch off.
