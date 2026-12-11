# Terpy — Status

_Updated 2026-12-11 (R16b UI fixes, local only; R16: heat start fix in build 26; four tabs, direct control and live nudges in build 27; nothing verified on the phone yet)._

## R16b — UI fixes from the build 27 screenshot · 2026-12-11 · local only, not compiled

Owner report (screenshot of Dab Live): timer and boost row crowd the dial ring, profiles are hard to change and only write when selected, and the glass at the bottom shows a red smear.

- **Dial.** The centre's timer + boost row is capped to about half the dial width (`TDial`) and `showsTimer: false` on Dab Live (the countdown is already the big number beside the dial), so nothing touches the ring ends.
- **Bottom glass.** Root cause: the Live dock (`DabLiveDock`) was drawn *behind* the tab bar (the shell's bottom inset doesn't reach inside the per-tab stacks), so its red Stop and Boost showed through the glass. The dock now lifts itself by the new `tabBarHeight` environment value, and its solid band covers only the dock. The shell's Stop strip no longer shows on Dab while the dock is up (the old `inlineHeatActionsVisible` flag was reset by Prep's `onDisappear` after Live's `onAppear`).
- **Profiles.** Any slot can be edited without selecting it: `DeviceStore.setProfileTemp(slot:)` / `setProfileSeconds(slot:)` (same clamp, debounce and read-back as before; the session only re-selects a slot that was already active). New `SlotDirectEditView` (− / + for temperature and time, writes as you tap, no review sheet) opens from a long press on a Dab chip, from the selected chip, from the dial long-press, and from a tap on a slot card in Profiles. "Replace with a library profile…" keeps the review flow. Saving a library profile that is bound to a slot now writes its temperature and time to that slot (`applyLibraryValues`) and says so in a toast.
- **NOT verified:** `swiftc -parse` clean on every touched file and the three gate scripts pass, but the app target has not been compiled (no CI run) and nothing has been seen rendered or on the phone. SlotQuickEditView (recap suggestions, hidden Heat route) is unchanged.

## R16 — Four tabs, direct control, live nudges (v3.1.0, build 27) · 2026-12-10

Owner decisions (2026-12-10): tabs become Dab · Profiles · Stats · Play; the dial and ± buttons change temperature and time directly with no review sheet; ±5 °F / ±10 s during a cycle, clamped.

### What changed
- **Four tabs.** `Dab · Profiles · Stats · Play`; Settings stays on the gear. Profiles holds Heat | Ramp | Lights as one pinned segment control (`ProfilesTabView`); the last segment is remembered. Stats is a tab root with Care, Compare and Race the ghost at the top (moved out of Settings → Data). Old routes (`-screen ramp`, `terpy://ramp`, `-screen lights`, `-screen studio`) still resolve.
- **Dab Prep.** The four device slots are chips under the dial, in slot order: one tap switches, tapping the selected chip opens its editor. Below them, − / + steppers change the active slot's temperature (5 °F) and time (5 s). The dial is 270 pt (was 300) so Start stays above the fold. The last-session line opens Stats.
- **Direct control (`DeviceStore`).** A step shows at once and is written 450 ms after the last tap through `setProfileTemperature` / `setProfileTime` (clamped, read-back verified, refused while heating or with a hot chamber, then the slot is re-selected). Start and a slot switch wait for a write still in flight; if it failed, Start is refused. A failed write shows "Not saved: …" and the chips reload from the device. The library profile bound to the slot is updated after a verified write.
- **Live nudges.** The Live dock has ±5 °F and ±10 s. `DeviceSession.nudgeTemperature` / `nudgeTime` read the profile and the device's current offset, clamp the total (350 °F … min(never-exceed cap, 590 °F); 15–120 s; offset within ±60 °F), write `/p/app/tmpo` / `/p/app/timo` in the profile's own encoding and read it back. Refused when no cycle runs or Stop was requested; off while a ramp runs.
- **Start clears a leftover offset, and is refused if it can't.** Before the start command, `tmpo` and `timo` are read and zeroed when non-zero (`clearLiveOffsets`), so an old nudge or another app's offset cannot shift the next cycle. When a known offset (one read non-zero, or one this session wrote) can't be cleared, Start throws an interlock instead of heating. Offsets are also zeroed when a cycle ends (`.cycleEnded` in `pollTick`).
- **Nudge safety.** A nudge re-checks the device state just before the write; an up-nudge only gets the room left under the ceiling (a boost already applied counts); if the target then moves by a clearly different amount than asked (wrong number format), the offset is zeroed and the nudge fails ("undone"). `timo` that can't be read is treated as write-only and tracked by the session. The ± buttons are off while a ramp runs, and the toast says "At the limit" when a nudge changes nothing.
- **Ramp offset format.** Ramps now write `tmpo` through `writeTempOffset(deltaF:)` in the device's own number format (float32 °C, or int32 tenths on a Proxy); before, they always wrote float32.
- **Edit pipeline.** A failed earlier edit write now makes the later one report failure too; a failed write reloads the chips from the device (keeping any newer waiting edit on top); a verified write updates the chip; an edit made while the link is down shows "Not saved: the link dropped." instead of vanishing.
- **Write gate.** `SafetyPolicy.validateWrite` now range-checks `tmpo` in both encodings (it read float32 only) and gates `timo` (proven time unit, ±105 s).

### Verification
- **Tested (Windows, TerpyKit):** 789 XCTest, 1 skipped, 0 failures, plus 24 swift-testing tests. 29 in `R16LiveNudgeTests` (8 of them cover the review's safety gaps and failed before the fix).
- **Syntax / gates:** `swiftc -parse` clean on the 6 changed app files; spacing, haptics and UI-contract gates pass.
- **CI:** commit `3a3b10d` pushed to `main`; IPA workflow run 48641700747 (`macos-15-intel`) passed, so the App code compiles. Artifact: `build-output/r16b/Terpy-unsigned-ipa/Terpy-3.1.0-unsigned.ipa` (8.5 MB); app and widget Info.plists both read 3.1.0 / 27.
- **NOT verified:** nothing has run on the phone. [UNCONFIRMED] that the Proxy applies `tmpo` / `timo` mid-cycle (taken from Emberline's behaviour, not measured here). [UNCONFIRMED] that `/p/app/ttag` follows `tmpo`. [UNCONFIRMED] whether `timo` is readable on a Proxy (the code handles both). The new layouts have not been seen rendered (no screenshot run).

### On-device check (3 minutes)
1. Tabs read Dab · Profiles · Stats · Play; Profiles shows Heat | Ramp | Lights.
2. On Dab, tap another slot chip: the dial changes and the Proxy's light follows.
3. Tap + on temperature twice, wait 1 s, hold to dab: preheat targets the new temperature. Open the Puffco app later: the slot holds the new value.
4. During the cycle tap +5°: the target rises 5 °F. Tap +10 s: the countdown gains 10 s.
5. Start the next cycle without nudging: it heats the profile's own temperature (offset cleared).
6. If a stepper or nudge shows an error, send the Diagnostics export.

### Left over
- `App/Features/Shell/StudioView.swift` and `App/Features/Vault/JournalStubView.swift` are no longer shown anywhere. Not deleted (needs the owner's okay).
- `HeatView` is still a hidden route. Boost on a Proxy still sends `mc` = 9 [UNCONFIRMED it works; Emberline uses the offsets instead].
- A Faceoff round does not block the live nudges.

## R16 — Start heats the profile on screen (v3.0.1, build 26) · 2026-12-10 · local only

Owner report: Terpy "will usually heat to some random or older temperature"; Emberline works on the same Proxy. Research: `docs/research/06-device-control-emberline-puffco-2026-12.md`.

### Root cause (confirmed against Emberline and a second open-source controller, not yet on the device)
- **Start was sent alone.** The official app, Emberline and magikh0e's controller all write the slot (`/p/app/hcs`) and then start (`/p/app/mc` = 7). Terpy sent only the start, so the device heated whatever it latched at its last select.
- **The active slot went stale.** It was read on connect and after a cycle only. A profile picked with the device button, or left by another app, stayed wrong on the dial ("random").
- **Edits were never re-selected.** Emberline and puffsn0w re-select the slot after a profile write; Terpy did not, so an edit could keep heating the previous values ("older").
- **An unknown selection showed as slot 4.** `readActiveProfile` clamped anything above 3.

### What changed
- `DeviceSession.startHeatCycle(_:slot:)` selects the slot, waits for the ack, then starts. Both writes use the high-priority lane in order. If the device refuses the select and is on another slot, Start is refused with a plain reason and no heat is sent.
- `DeviceStore.startHeat()` passes the slot on screen. Faceoff, Shortcuts and the confirm overlay all go through it.
- Every slot write ends with a re-select when it touched the active slot: `setProfileTemperature`, `setProfileTime` (Faceoff presets, Demo dial) and `SlotSyncExecutor` (`SlotIO.finish`, after a write, a failed write and a rollback). It never switches to a different slot and never runs while heating.
- While idle, Terpy reads the device's active slot about every 2 s (one 1-byte read) and follows it. Answers are ignored for 1.5 s after a pick made in Terpy.
- A selection outside the four slots is logged and no longer shown as slot 4.
- No new heat path: still one Start, from a direct tap, with the same interlocks and clamps.

### Verification
- **Tested (Windows, TerpyKit):** 760 XCTest, 1 skipped, 0 failures. 12 new `R16HeatStartTests`; all 12 failed before the fix for the reported reasons (560 °F heated with 490 °F on screen; pre-edit temperature heated).
- **Mock:** `MockPuffco` now latches a slot's values at select, can report an unknown selection and can refuse a select.
- **Syntax / gates:** `swiftc -parse` clean on `App/Stores/DeviceStore.swift`; spacing, haptics and UI-contract gates pass.
- **NOT verified:** the app target has not been compiled (no CI run yet) and nothing is on the phone. That the Proxy latches values at select is inferred from three working apps, not measured.

### On-device check (2 minutes)
1. Pick profile 2 in Terpy, press the Proxy's button to move it to another profile, wait 3 s: the dial should follow the device.
2. Pick profile 1 in Terpy and hold to dab: the target on the dial during preheat should be profile 1's temperature.
3. Edit profile 1's temperature, save, hold to dab: the new temperature heats.
4. If Start is refused with "the device didn't switch to profile N", send the Diagnostics export.

### Next
Decided and built the same day: see the section above. Still open: the smaller device reads in research 06 §8.

## R15 — 3.0: Know your chamber + Feel 2.0 (v3.0.0, build 25) · 2026-12-07

Owner approved the whole 3.0 scope (Chamber check, Adaptive coach, Compare, Race the ghost, One-cycle ramp, Session history v2, Accessory model, Diagnostics advice, Watch Stop as an opt-in stretch) **minus mid-cycle override**, plus a visual overhaul: "kinetic everywhere", no intensity setting, Reduce Motion is the only escape. Plan: `docs/R15_3.0_PLAN.md`.

- **One mood, every screen.** `SessionMood` (calm / warming / ready / drawing / cooling) maps the heat phase and the live draw to three numbers: backdrop drift, accent wash, halo spin. It reads state only; heat, time and the device are untouched.
- **The room answers the session.** `ThemedBackdrop` gains a `SessionGlow` wash (radial accent, breathing at 30 Hz) behind every `TScreen`, so the colour and speed of the room follow idle → heat → ready → pull → cool. `ReadyBurst` fires one 1.1 s radial burst across the whole screen when the chamber reaches temperature.
- **The hero is alive.** `SessionAura` sits behind the 300 pt Prep dial and the 190/220 pt Live dial: a bloom that breathes, a sweep that turns faster as you pull, and a ring that widens with the draw.
- **M2 Chamber check.** Settings → Advanced → Diagnostics → Chamber check grades a cycle that already happened: heat-up to the ready band, peak vs target, pull count and the draw span between rest and a pull. It keeps the last 20 checks and prints drift in plain words ("Heat-up is 28 % slower than the last check"). It never starts or writes heat. Logic in `ChamberCheck.swift`.
- **M3 Adaptive coach.** `CoachReport` reads the last 30 counted cycles and names the one lever that appeared most: early pulls, hot peaks, no draw, spiky pulls, short cycles, chamber care. One sentence plus one plain next step. It appears as a Coach card in Stats and as a single line on the cycle recap once there are 3+ cycles.
- **M3 Session history v2.** Search by profile or note, filter All / Counted / Care / Faceoff in place, a peak-temperature histogram (25 °F buckets, 400–650 °F), heat time this week, and personal records (highest peak, best Rip Score, longest cycle, most pulls). Logic in `HistoryDigest`.
- **M4 Compare.** Settings → Data → Compare profiles scores two profile names side by side from counted sessions: sessions, peak, overshoot, pulls per cycle, length, best rip. Better value in each row is bolded. Logic in `SessionCompare`.
- **M5 Race the ghost.** Settings → Data → Race the ghost replays the owner's best counted cycle (the one that held temperature longest) as a dashed temperature line, overlays the live cycle, and says "you're 12 °F ahead of the ghost" at the same second. Read-only; nothing is written. Logic in `GhostRace`.
- **M6 One-cycle ramp.** The Ramp page gains "Arm for one cycle": the curve lives in the arm, no library profile is edited, and it clears itself when that cycle ends. A Faceoff round drops it instead of running it, and an arm older than 12 h expires. Logic in `OneCycleArmPolicy`.
- **M6 Accessory model.** Pearls generalize to the chamber: pearl, glass (stock / XL bubbler / dry) and cap (stock / ball / spinner), each scaling the draw detector's confirmation, merge and rise windows inside fixed clamps. Settings → Device → Chamber setup. Heat, temperature and time stay untouched.
- **M7 Diagnostics advice.** The staged connection check now ends in one "Next step" card: a real failure wins, a quiet draw sensor is called unproven rather than broken, and a clean run says so. Logic in `ConnectionCheck.nextStep`.
- **Already arcade:** Faceoff match wins already fire `CelebrationBurst(.match)`, personal-best callouts and trophy reveals; House keeps its calmer wager language on purpose.
- **Always static when it must be:** Reduce Motion, Reduce Transparency, stepped themes, and screenshot mode all fall back to a still frame, so captures stay deterministic.
- **Version:** 3.0.0 (build 25), app + widget.
- **Verification (local):** `swiftc -parse` clean on 178 App/Extensions files; spacing, haptics and UI-contract gates pass; TerpyKit 748 tests / 1 skipped / 0 failures (17 new across `R15ChamberCheckTests` and `R15CoachGhostArmTests`).
- **M8 Watch "Stop" not built:** it needs a new watchOS app target, a new signing path and more macOS minutes, and the plan marked it "only if approved". Everything else in the approved scope is in this build.
- **M9 cut:** `ipa.yml` run `47956646477` green on `f346a74`. Final artifact `build-output/m9/Terpy-3.0.0-unsigned.ipa` (7.94 MB): `com.terpy.app` 3.0.0/25 and `com.terpy.app.widgets` 3.0.0/25 inside `PlugIns/TerpyWidgets.appex`, 120 Hz flag and App Group intact, widget embedded, and the host binary carries the R15 surfaces (one-cycle arm text and drop log, coach, ghost, history v2, draw-reading next step, chamber setup note, peak spread) with none of the stale R14 text.
- **On-device, still open:** the R12/R13 draw thresholds and the R14 ramp guard remain unconfirmed on a real Proxy cycle with pearls; the feel layer and the new chamber setup need a look on the phone.

## Build 23 (shipped) — feel foundation
- **Verification (CI):** `ipa.yml` run `47944850898` green on `aae6f42`. Artifact `build-output/r15/Terpy-3.0.0-unsigned.ipa` (7.81 MB): `com.terpy.app` 3.0.0/23 and `com.terpy.app.widgets` 3.0.0/23, 120 Hz flag and App Group intact, and the host binary carries `SessionMood`, `SessionGlow`, `SessionAura` and `ReadyBurst`.
- **On-device, still open:** the R12/R13 draw thresholds and the R14 ramp guard remain unconfirmed on a real Proxy cycle with pearls; the feel layer also needs a look on each theme (tuning is a per-theme constant, not a redesign).

## R14 — Every screen is self-contained · 2026-12-07

- **Rule:** a screen never tells the owner to go flip a switch on another screen. If an action needs a setting, the action's own screen shows and changes it. Exempt by design: theme, units, haptics and Reduce Motion (app-wide appearance), a physical connection, and a running cycle.
- **Faceoff is round-complete.** An armed ramp shows a one-tap **Disarm the ramp** in the Ready bar. Loading the bot's preset and restoring your own profile both take the first-connect backup themselves (`DeviceStore.ensureFirstConnectBackup`). Restore writes the recorded slot directly, so the old "select that profile on the device first" detour is gone too.
- **Dab owns its ramp and caps.** `RampHintLine` now shows on Dab with **Disarm** (armed) or **Stop ramp** (running) instead of a chevron to Studio. `HeatLimitsInline` shows on the heat action area and the Faceoff Ready bar: the current never-exceed cap, a warning when the active profile is hotter than the cap, and both cap sliders inline. One cap value app-wide; 590 °F stays the fixed ceiling.
- **Pearls live on the meter.** A pearl menu sits on the Dab draw meter and the Faceoff Rip Meter, so a rattle is calibrated where the reading is. Settings → Device keeps the same control.
- **Sensor check opens from the meter.** `NoDrawReading` (Dab and Faceoff) presents `SensorCheckView` in a sheet with a Done button instead of saying "check Settings → Advanced". The recap advice and the House-off refusal no longer point at another screen.
- **Left alone on purpose:** claiming a device, iOS Bluetooth permission and a running cycle are physical states, not hidden settings. Theme, units, haptics and Reduce Motion stay global because they change appearance, not whether something works.
- **House** already offered its own on-switch; no change needed on its own screens. The Faceoff pre-round wager card now offers that switch when the House is off, instead of silently hiding wagers.
- **Version:** 2.6.1 (build 22), app + widget. V4 moves to 2.6.2 / 23.
- **Verification (local):** `swiftc -parse` clean on 173 App/Extensions files; spacing, haptics and UI-contract gates pass; TerpyKit unchanged (723 tests / 1 skipped / 0 failures from R13).
- **Verification (CI):** `ipa.yml` run `47926859781` green on `a2c414e`. Artifact `build-output/r14/Terpy-2.6.1-unsigned.ipa` (7.79 MB) checked: `com.terpy.app` 2.6.1/22 and `com.terpy.app.widgets` 2.6.1/22 inside `PlugIns/TerpyWidgets.appex`; `CADisableMinimumFrameDurationOnPhone` true; App Group intact; the host binary carries the R14 strings (inline caps, inline Sensor check, pearl menu, ramp disarm, pre-round House switch) and none of the old "Check Settings → Advanced → Diagnostics → Sensor check" or "The House is off in Settings" text. Note: short literals (≤15 UTF-8 bytes, e.g. `heat.capsInline`) are inlined by Swift and never appear as raw bytes — verify long literals only.
- **On-device, still open:** pearl-aware draw thresholds and the `dia`-independent reading (R12/R13) and the Faceoff ramp guard (R14) need a real Proxy cycle with pearls.

## R13 — Draw sensor independent of lighting, terp pearls, Faceoff ramp guard · 2026-12-07

- **The `dia` gate is gone.** `DeviceStore` no longer reads `/p/app/led/dia` once a second to decide whether the sensor is "paused", and the Dab/Faceoff meters no longer show a paused card. The sampler reads `led/dif` every 50 ms and the detector decides from the values alone. A frozen reading cannot rise into a pull, so the gate was only producing a false "Draw sensor paused" claim — including in Faceoff. `dia` remains visible in Sensor check as a diagnostic (`Lighting alpha`) and is still never written.
- **Terp pearls (Settings → Device → Draw sensor).** None / 3 / 4 / 5 / 6 mm. A pearl rattles and blocks air, so the direct detector widens its start confirmation (0.12 → up to 0.20 s), merge window (0.7 → up to 1.1 s) and lowers the rise a pull needs (0.10 → 0.07). Heat, temperature, time and every write path are unchanged; this is accessory calibration only. The choice is persisted (`terpy.draw.terpPearls`) and survives detector switches.
- **Faceoff temperature climbing.** An armed ramp on the active slot is the likely cause: the device target keeps rising after the round's fixed target, which breaks temperature adherence scoring. `heatSetupBlocker` now refuses to start a Faceoff round while `ProfilesHub` reports an armed ramp on that slot, with a one-line "Disarm it in Studio → Ramp" explanation. Terpy does not disarm it for the owner.
- **Version:** 2.6.1 (build 21), app + widget. Build 20 was the R12 draw/motion slice. V4 moves to 2.6.2 / 22.
- **Verification (local):** 723 TerpyKit tests, 1 skipped, 0 failures (new `R13TerpPearlTests`: tuning mapping, monotonic windows, pearl chatter stays one rip, rattle at rest rejected, pearl choice survives detector switches). `swiftc -parse` clean; spacing/haptics/UI-contract gates pass.
- **Verification (CI):** `ipa.yml` run `47919640041` green. Artifact `build-output/r13/Terpy-2.6.1-unsigned.ipa` checked: app and widget both 2.6.1/21; `CADisableMinimumFrameDurationOnPhone`, Live Activities and `group.com.terpy.app` intact; the binary has the pearl and ramp-guard strings and **no** "Draw sensor paused" / "React to inhale is off" strings.
- **Not verified:** the on-device question is whether `led/dif` still reports pulls with the lighting "React to inhale" off. If it does not, the sensor is firmware-frozen and the only remaining lever is an opt-in write to `dia` — which needs the owner's decision.
## R12 — Draw fixes, Faceoff timing, 120 Hz and motion (code-complete locally) · 2026-12-07

- **Draw detector (`InhaleMeter`, TerpyKit):** the 180 ms sampler was too coarse for a 0.35 s sip and a single noisy sample could count. The sampler now runs at 50 ms (DeviceStore) and the detector:
  - confirms a start for 0.12 s before it can count, so one-sample spikes and blips never become a hit;
  - ends on the **release**, not the 5 s sensor tail: a fall of 0.10 below the pull's peak starts the end, a deep fall to rest closes in 0.10 s, a shallow dip merges for 0.7 s;
  - subtracts the sensor's ~0.9 s post-pull hold from the hit time (plus the known start lead), so a 1 s rip no longer reports ~2-5 s;
  - sets the quiet floor to the level at release, so the hold/fade cannot immediately start a phantom second pull;
  - discards a reading pinned for 30 s instead of recording a very long hit.
- **Faceoff:** sampling moved from 200 ms to 50 ms, and direct-mode pull segments subtract the same post-pull hold, so Rip Score timing uses the real rip rather than the sensor tail. The rising-edge pull count is unchanged.
- **Paused meter:** `DrawMeter` no longer replaces the meter with a dead end. It shows "Draw sensor paused", says Terpy never turns motion on for you, and offers one tap to `Light` → `Motion`. Nothing writes. **R13 removes this card:** the reading no longer depends on the lighting switch.
- **120 Hz:** `CADisableMinimumFrameDurationOnPhone` added to `Config/Terpy-Info.plist`. Shared `MotionCadence` tokens: 120 Hz for the dial head, Faceoff meter and live surfaces; 60 Hz for particle canvases; 30 Hz for slow backdrop drift. TimelineViews are lower bounds, so 60 Hz phones still render at 60.
- **Better motion:** new `ThemeMotion.track` (short ease-out, no spring overshoot) drives the draw meter and `NumberDisplay` numeric transitions. Stepped themes and Reduce Motion keep their existing paths.
- **Unchanged:** no new heat/BLE/protocol path, no auto-start, no writes to `/p/app/led/dia`. Tabs, themes, onboarding, widgets, Dab Prep/Live and the Studio rack behave as in 2.6.0.
- **Version:** 2.6.1 (build 20), app + widget. Build 21 is the R13 follow-up; V4 moves to 2.6.2 / 22.
- **Verification (local):** `Packages/TerpyKit` `swift test` — 718 tests, 1 skipped, 0 failures (new R12 draw tests, including the pause/phantom guard). `swiftc -parse` clean on 297 files. `check-spacing.ps1`, `check-haptics.ps1`, `check-ui-contract.ps1` pass.
- **Verification (CI):** `ipa.yml` run `47910935640` green. Artifact `build-output/r12/Terpy-2.6.1-unsigned.ipa` checked: app and widget both 2.6.1/20, `CADisableMinimumFrameDurationOnPhone` = true, Live Activities and `group.com.terpy.app`, paused-card text and discarded-pull diagnostics present.
- **Not verified:** no on-device cycle yet. Acceptance needs one real round: soft sips count once, hit time is in the expected range, no phantom pulls during the hold/fade, Faceoff scores move, and the paused card opens Light → Motion.

## V3 V3 — Studio rack, Profile drawer, Ramp workbench (code-complete locally) · 2026-12-07

- **Slice:** V3 only. `AppTab` gains `.studio`; the visible tabs are now **Dab · Studio · Play** (`[.home, .studio, .faceoff]`). `heat`/`ramp`/`lights` stay hidden routes; `.ramp` is kept as an alias that resolves to the Studio root (`tabBarEquivalent`, `ShellView`), so `-screen ramp`, `terpy://ramp` and old state still work.
- **Studio (`App/Features/Shell/StudioView.swift`, replaces `TuneView.swift`):** one rack of three live modules — **Profile** (active slot, temperature, library count), **Ramp** (shape name + sparkline, armed/running/off state), **Light** (rings showing the device's reported colours and colour-truth, `Not verified yet` when unread). Each module opens its workbench. A `.task` starts the hub and calls `model.device.lighting.refresh()` — read-only.
- **Profiles workbench:** top of `ProfilesView` is now `ProfileSlotRack` (four device slots as cartridges, active slot marked, tap = picker to write the slot, drag a library cartridge onto a slot to write it, with the existing confirm flow) and `PresetShelf` (built-in presets as a horizontal shelf of `PresetShelfCard`s, clamped badge shown). `ProfileRowView` is a cartridge with a temperature colour band and optional slot badge. Library rows pass the bound slot.
- **Ramp workbench:** `RampCurveSection` shows the shape name, an Armed/Running/Ramps-off badge, a full-width `RampCurveChart` (height 220) with the live marker while running, and a one-line interpolation/points hint that opens the editor. Existing notes, write results and the "never starts heat" line are unchanged.
- **Profile editor:** a dirty draft shows the same clamps `ProfileStore.save` will apply **before** saving (`clampPreview`, sharing `ProfileValidator` and the ramp snap/validate path), using `TNote(tone: .warning)`. Nothing is written until Save.
- **Copy:** remaining "Tune" references now say Studio (`FaceoffComponents`, `HeatComponents`, `SensorCheckView`, `RampPresetsSection`, `DeviceSlotsView`).
- **Unchanged:** heat/BLE/protocol paths, the Dab Prep/Live split, draw meter, Faceoff scoring, capsule no-duplicate rule, onboarding, feedback, widgets. No new heat path; no auto-start.
- **Screenshot harness:** `testJ_Studio` captures Studio in `signal`/`foundry`/`alchemy` (dark), `vellum` (light), one legacy theme (`glassware`) and `signal` at AccessibilityXXXL; existing screen names unchanged.
- **Version:** 2.6.0 (build 19), app + widget.
- **CI budget:** V3's table budgets 1 IPA and no screenshot run; because V3 acceptance names Studio screenshots and `testJ_Studio` was added, one screenshot run was deliberately spent (`47898800576`, 11m15s). Total for this slice: 1 IPA + 1 screenshot run.
- **Verification (local):** `Packages/TerpyKit` `swift test` — 712 tests, 1 skipped, 0 failures (known OneDrive symlink exit code). `swiftc -parse` clean on 296 App/Extensions/Package files. `check-spacing.ps1`, `check-haptics.ps1`, `check-ui-contract.ps1` pass.
- **Verification (CI):** `Unsigned IPA` run `47897802653` green. Artifact `build-output/v3-v3/Terpy-2.6.0-unsigned.ipa`: app `com.terpy.app` 2.6.0/19, widget `com.terpy.app.widgets` 2.6.0/19, Live Activities + `group.com.terpy.app`; binary contains `StudioView`, `StudioProfileModule`, `StudioRampModule`, `StudioLightModule`, `ProfileSlotRack`, `PresetShelf`, `RampCurveSection`. Screenshot run `47898800576` green: 68 images in `build-output/v3-v3/screenshots/`, including `signal-dark-studio`, `foundry-dark-studio`, `alchemy-dark-studio`, `vellum-light-studio`, `glassware-dark-studio` and `signal-dark-studio-axxxl` (all 1206×2622). The `ramp` marker still captures the Studio root, so legacy routes keep resolving.
- **Not verified:** no on-device profile write or ramp arm; screenshots are not judged visually in this Windows/model session. Acceptance for V3 needs an owner look at the Studio captures and one real profile write + one ramp arm.

## V3 V2 — Dab: Prep and Live (code-complete locally) · 2026-12-07

- **Slice:** V2 only. `App/Features/Home/HomeView.swift` is now the Dab root; it switches between `DabPrepView` and `DabLiveView` by `model.device.phase.isRunning`, inside the same tab and NavigationStack.
- **Prep:** slim `StatusRail`, 300 pt hero dial with `ReadyBloom`/long-press edit, profile line (tap = quick profiles, pencil = editor), one `HeatActionArea`, three procedural look dots, contextual Care/timer lines only when relevant, and one last-session line. `TScreen` still scrolls at accessibility sizes; the core group is tightened for a 6.1-inch default-type viewport.
- **Live:** smaller dial plus the largest timer (`NumberDisplay`), full-bleed `HeatGraph`, unchanged `DrawMeter` (pulls, hit time, sensor paused), contextual briefing strip, multi-dab session line, and pinned `DabLiveDock` with Stop + Boost. The shell `CycleStrip` hides while the dock is visible (`inlineHeatActionsVisible`), so Stop is never doubled.
- **Moved, not lost:** quick presets → profile-line sheet; profiles entry/ramp hint → Tune/Studio; session card/recap/recent cycles → recap on Prep after a cycle and the new `JournalStubView` (`screen.journal`); theme invite → Settings → Theme/Appearance; link/timing notes → Settings → Device (`Link & timing`); timers → one contextual row only while reload/session is armed; care → `CareView`; Today/House → Play.
- **Context strips:** pending write, device-button start, link lost and timing disagreement show as `DabContextStrip` above the action (no card). A failed stop is still surfaced by the shell's `ActionErrorBanner`.
- **Unchanged:** draw meter/live pulls/hit time/boost/Stop/cooldown/emergency handling, clamp confirmation, heat/BLE/protocol paths, tab routes and screenshot screen names. No new heat path; no auto-start.
- **Screenshot harness:** `testH_DabStates` captures Prep at default type, Prep at AccessibilityXXXL and Live, via a new `-dab prep|live` launch override; existing screen names and markers are unchanged.
- **Version:** 2.5.1 (build 18), app + widget.
- **Verification (local):** `Packages/TerpyKit` `swift test` — 712 tests, 1 skipped, 0 failures (known OneDrive symlink exit code). `swiftc -parse` clean on App/Extensions and Package sources. `check-spacing.ps1`, `check-haptics.ps1`, `check-ui-contract.ps1` pass.
- **Verification (CI):** `Unsigned IPA` run `47841843074` green. Artifact `build-output/v3-v2/Terpy-2.5.1-unsigned.ipa`: app `com.terpy.app` 2.5.1/18, widget `com.terpy.app.widgets` 2.5.1/18, Live Activities + `group.com.terpy.app`; binary contains `DabPrepView`, `DabLiveView`, `DabLiveDock`, `DabContextStrip`, `JournalStubView`, `PrimitivesPreviewScreen`. Screenshot run `47848704752` green: 62 images in `build-output/v3-v2/screenshots/`, including `signal-dark-home-prep`, `signal-dark-home-prep-axxxl` and `signal-dark-home-live`.
- **Not verified:** images were not visually judged in this Windows/model session; no real Proxy cycle. V2 acceptance still needs an owner look at the screenshots and one real cycle (soft pull counts, heat-up does not, one rip stays one pull).

## V3 V1 — Layout system and visual foundation (code-complete locally) · 2026-12-07

- **Slice:** V1 foundation. No V2 work started in this commit set.
- **Built:** `Hero`, `Band`, `RuleRow`, `NumberDisplay`, `SectionLabel`, `DitherArt` primitives (`App/Components/`), V3 geometry/display-number tokens in `App/Theme/Theme.swift`, Demo/screenshot-only primitives preview (`App/Features/Settings/PrimitivesPreviewScreen.swift`, routed by `-screen primitives`), screenshot harness case `testG_Primitives` (signal dark + glassware light), and `scripts/check-ui-contract.ps1`.
- **Contract gate:** blocks `theme.id ==/!=` in `App/Features`, `Font.custom(` in app/extension code, and new raw `Color`/gradient usage in `App/Features` (legacy true-color/canvas files explicitly allowlisted until migrated).
- **Behaviour:** no feature-screen behaviour/routing/heat/BLE/protocol changes intended; existing screenshot screen names still resolve.
- **Version:** 2.5.0 (build 17), app + widget.
- **Verification (local):** `Packages/TerpyKit` `swift test` — 712 tests, 1 skipped, 0 failures (known OneDrive symlink exit code behavior). `swiftc -parse` clean across `App/`, `Extensions/`, `Packages/TerpyKit/Sources`. `check-spacing.ps1`, `check-haptics.ps1`, `check-ui-contract.ps1` pass.
- **CI catch (2026-12-07):** the first IPA run found two real compile errors local `swiftc -parse` cannot see: `Band` and `Hero` read their `content` closure as a property. Fixed in `1e27070` (`content()`), then the IPA went green. Parse checks alone are not proof of compilation.
- **Verification (CI):** `Unsigned IPA` run `47841843074` green; artifact `build-output/v3-v2/Terpy-2.5.1-unsigned.ipa` (2.5.1 / 18, widget 2.5.1 / 18, Live Activities + App Group). Screenshot run `47848704752` green.
- **Not verified:** no on-device check and no owner visual review. The screenshots exist (see V2) but were not judged visually in this Windows session.
- **Commits:** `ec7a0b7` primitives/gate/preview, `5810d54` version bump, `1e27070` content-builder fix. Faceoff draw-sensor pause/count fix committed separately as `d02a18a` before V1.

## V3 V0 — Baseline and contract (docs only) · 2026-12-05

- **Slice:** V0 (baseline/contract only). No V1 code started. No CI triggered.
- **Baseline (from repo state / last recorded green build):** Terpy v2.4.4 (build 16), iOS 26.0 min, widget embedded, unsigned IPA via CI. `712` XCTest, `1` skipped, `0` failures (Windows `swift test`; known OneDrive-symlink exit code 1 is not a test failure). `286` Swift files parse clean; `check-spacing.ps1` and `check-haptics.ps1` green.
- **Themes (9, unchanged):** glassware, softClay, tagged, sage, grandaddyPurp, alchemy, signal, foundry, vellum.
- **Visible tabs today:** Dab · Tune · Play (`AppTab.visibleCases = [.home, .ramp, .faceoff]`). Hidden routes: `heat`, `lights`. V3 target visible tabs: Dab · Studio · Play · Vault (`[.home, .studio, .faceoff, .vault]`), with `heat/ramp/lights` kept as hidden routes.
- **Real-screen baseline (comparison):** current screenshot-harness screens `welcome, themes, bluetooth, scan, claim, firstDab, home, heat, ramp, lights, faceoff, settings` plus the existing `contrast`/palette captures. **No V0 screenshot run.** The baseline capture is folded into V1's screenshot run; artifact name: `build-output/v3-v1/screenshots/` (baseline = existing screen names above) plus `primitives` preview in the same run. Do not spend a separate V0 run.
- **Contract:** `docs/V3_DESIGN.md` added (spacing/type/geometry/color/motion/haptics/accessibility/routing tokens and rules). `docs/V3_PLAN.md` and `TERPY_V3_PROMPT.md` were already committed.
- **Verification:** docs only. Tests/gates not re-run this session; baseline values recorded from STATUS/repo state.

## R11d — Soft pulls count, heat-up is never a rip (v2.4.4, build 16) · built, waiting for a real Proxy cycle

The owner's Proxy test after v2.4.3 was specific: only an extremely hard pull registered, and the
first ~30 seconds of the cycle still counted as one rip. The 30 s number is the detector's own
`maxPullS` guard, which confirms a pull was starting at the top of the cycle.

### Root causes
- **The start was absolute and too high.** `InhaleMeter` started at 0.90 because one capture pegged
  at 1.0. This Proxy's normal pull is lower, so only a hard pull crossed it.
- **The detector had no per-cycle quiet floor.** A held high value had no baseline to rise above.
- **Phase names were treated as proof of temperature.** A Proxy can report `active` while heating,
  so the preheat reading was live and the 30 s guard closed it as one hit.

### What changed
- `InhaleMeter` learns the quiet floor (fast down, slow up) and starts at the higher of a 0.50
  absolute floor and the floor + 0.10. A held high reading becomes the floor, not a hit. End at the
  higher of 0.34 and the floor + 0.05, kept below the start for hysteresis. Minimum pull 0.35 s.
- `DeviceStore.drawLiveNow` requires the chamber to be within 15 °C of target (or a cycle joined at
  temperature) before a reading is live. Independent of the phase label.
- No change to the recorder's per-cycle reset, merge gap, lag correction, Faceoff scoring or heat
  settings. Read-only; no new heat path.

### Verification record
- **Tested (Windows, TerpyKit):** 712 XCTest, 1 skipped, 0 failures (4 new: soft 0.55 pull, soft
  pull above a 0.6 rest, sustained high at cycle start, high-at-Ready recorder path).
- **Syntax:** `swiftc -parse` clean on 286 app/extension/package files.
- **Gates:** `check-spacing.ps1` and `check-haptics.ps1` pass.
- **Compiled / IPA:** green. Run `47566142188`, artifact
  `build-output/r11d/Terpy-2.4.4-unsigned.ipa` (2.4.4 / build 16, widget embedded at the same
  version; binary carries `minStartLevel`, `startRise`, `minEndLevel` and `baselineFallPerSample`,
  and no longer carries `armBelowLevel`).
- **Hardware:** not verified; one real Proxy cycle is the test.

## R11c — Full rips, no preheat hit, correct bot heat (v2.4.3, build 15) · built, hardware still failed

The owner's real Proxy test after v2.4.2 showed three separate faults: only part of a rip counted,
the first seconds of heating scored as a rip, and bot matches heated 570 °F regardless of the bot
or preferred temp.

### Root causes
- **Live pulls were subtracted from a resetting count.** `FaceoffStore` stored
  `device.heat.liveDrawCount` at round start, then subtracted it. The recorder resets that count
  when the new heat cycle starts, so after a previous cycle the first pulls showed as zero.
- **The preheat reading was treated as live at Ready.** The Proxy holds its last preheat value and
  fades it. The direct detector started timing on the first high reading, so the fade counted as a
  long rip.
- **Dips split one rip.** A brief drop below the end threshold closed the pull, then the rest of
  the same rip counted as a second short hit.
- **The round heated a stale profile.** Bot's Rules only wrote the preset after a manual load, but
  the round could start anyway; the round then scored against `loaded` (the previous bot) while the
  device heated whatever profile was still active. Your Rules could also run on a profile a
  previous Bot's Rules match had changed, which is how a 510 °F bot round heated a 575 °F Max Vapor
  profile.

### What changed
- Live `Pulls` counts `isDrawing` false → true transitions, independent of the recorder reset.
- `InhaleMeter` arms only after one live reading below 0.6. A preheat leftover never starts a pull.
- A dip below 0.86 shorter than 0.7 s stays the same pull; the hit time ends at the first low
  sample, not at the end of the merge window.
- Direct Faceoff scoring ignores pulls before the scored window opens.
- `needsPresetLoad` also checks the active slot. `Ready` is blocked with a plain reason when the
  round would heat the wrong profile. The pre-round card carries a Restore / Keep it choice for
  Your Rules, and switching to Your Rules restores the saved profile automatically.
- `loadFaceoffProfile` returns the applied temp/time; the round card shows the real device target,
  including a never-exceed cap. Bot's Rules scoring uses that applied target, never a stale preset.

### Verification record
- **Tested (Windows, TerpyKit):** 708 XCTest, 1 skipped, 0 failures (new arm, preheat-leftover,
  dip-merge and pre-window Faceoff tests).
- **Syntax:** `swiftc -parse` clean on 286 app/extension/package files.
- **Gates:** `check-spacing.ps1` and `check-haptics.ps1` pass.
- **Compiled:** IPA run `47563169836` green (2.4.3, build 15). Archive, widget embed and ad-hoc
  signing all passed.
- **Deliverable:** `build-output/r11c/Terpy-2.4.3-unsigned.ipa`. Verified: Info.plist 2.4.3 / 15,
  embedded widget matches, binary contains the new arm/merge fields, restore strings and applied
  temp fields.
- **Hardware:** not verified; needs one real bot match and one Your Rules round.

## R11b — Bot-game pulls and capsule duplicates (v2.4.2, build 14) · built, waiting for a real match

The owner reported that bot games still did not read pulls: a pull either never registered or
counted as maximum strength. The Dab meter itself was fixed in R11; the games were not. Capsules
could also award an item already owned.

### Root cause
`FaceoffStore` fed the Proxy's raw `led/dif` into its own `DrawNormalizer` (live meter) and
`RipScorer` did the same for round scoring. On the Proxy that signal is a pinned 0–1 inhale
reading, so the normalizer pegged every pull at maximum, then adapted its baseline to 1.0 and
stopped seeing later pulls. The heat path already used the direct detector; Faceoff never did.

### What changed
- `FaceoffSample` carries an optional `drawLevel` / `drawPulling` from the app's direct detector.
  `RipScorer` uses that path when present: pulls are boundaries of the pulling flag, levels are
  the meter levels, and the adaptive peak history is untouched.
- The Proxy round skips hard-pull penalties: a saturating sensor cannot measure effort, so the
  app stops punishing every pull as "too hard". Adaptive rounds keep the warning.
- The live Faceoff screen shows the same level as the Dab meter, the per-round pull count from the
  heat recorder, and a live `Hit x.x s`.
- Capsules never award an owned item. The rarity roll is unchanged; a completed rarity falls back
  to the nearest rarity that still has a new item. Only a complete collection pays Terps.
- Demo, Ghost on another device, and older Peaks still use the adaptive path unchanged.

### Verification record
- **Tested (Windows, TerpyKit):** 705 XCTest, 1 skipped, 0 failures (4 new tests: direct Faceoff
  scoring, adaptive regression, old-sample decoding, capsule no-duplicate/complete-collection).
- **Syntax:** `swiftc -parse` clean on 286 app/extension/package files.
- **Gates:** `check-spacing.ps1` and `check-haptics.ps1` pass.
- **Compiled:** IPA run `47518132797` green (2.4.2, build 14). Archive, widget embed and ad-hoc
  signing all passed.
- **Deliverable:** `build-output/r11b/Terpy-2.4.2-unsigned.ipa`. Verified: Info.plist 2.4.2 / 14,
  embedded widget matches, binary contains the direct Faceoff fields and the new capsule wording.
- **Hardware:** not verified; needs a real bot match and a capsule pull.

## R11 — Draw meter fix (v2.4.1, build 13) · built, waiting for a real cycle

The owner reported the draw meter did not measure draws. Full record: `docs/R11_DRAW.md`.

### What should now work
- The Proxy's `led/dif` is sampled about 5.5 times a second while a cycle runs, not once per slow
  full poll. The full poll skips its draw read during that time, so traffic stays about level.
- Proxy heat meter uses a direct 0–1 pull detector (start 0.90, end 0.86). Idle wobble never
  rises the bar; a real pin does.
- The meter shows the live hit time (`Hit 3.2 s`) during a pull and counts one puff when a pull
  ends. A sub-0.45 s blip is not a puff.
- If React to inhale is off (`/p/app/led/dia` is 0), the reading is frozen; the meter says so and
  points at Tune → Lights → Motion.
- Peak Pro and Demo keep the adaptive normalizer. Faceoff on a Proxy moved to the direct detector
  in R11b; the adaptive Faceoff path is unchanged for older Peaks.

### Verification record
- **Tested (Windows, TerpyKit):** 701 XCTest, 1 skipped, 0 failures (8 new `R11DrawTests`).
- **Syntax:** `swiftc -parse` clean on 286 app/extension/package files.
- **Gates:** `check-spacing.ps1` and `check-haptics.ps1` pass.
- **Compiled:** IPA run `47484012787` green (2.4.1, build 13). Archive, widget embed and ad-hoc signing all passed; no compile errors.
- **Deliverable:** `build-output/r11/Terpy-2.4.1-unsigned.ipa` (8.0 MB). Verified: Info.plist reports 2.4.1 / 13, the embedded `TerpyWidgets.appex` matches, and the app binary contains `InhaleMeter` / `readDrawAlpha`.
- **Hardware:** not verified; the first real cycle still needs the owner's eyes.

## R10 — "One surface" (v2.4.0, build 12) · shipped

R9 gave the app a visual system. R10 finishes the shape it exposed. Full record:
`docs/R10_ONE_SURFACE.md`.

### What should now work
- **Three tabs: Dab · Tune · Play.** The old Live screen is folded into **Dab**; scroll past the
  action for **Timers & reload** and **Recent cycles**. Lights stays inside **Tune**.
- **One screen for a dab.** Dab has the dial, action, briefing, graph, draw meter, session, recap,
  theme invite, presets, looks, profiles, care, timers and recent cycles. Live and Lights remain
  hidden routes for deep links and the screenshot harness.
- **A real first run: Welcome → Claim → First dab.** Claim combines the Bluetooth explainer,
  permission, scan, connection state, name and device facts. First dab is a short, local
  walkthrough (hold → preheat → Ready → draw → recap) that never touches the device or heat API.
- **The theme question still waits:** onboarding does not ask; a one-time Home card appears after
  the first saved cycle.
- **One feedback path, enforced.** `.dialStep`, `.firmTouch` and `.confirmed` join the planner.
  Every direct `Haptics` call outside the service, `FeedbackCenter` and the theme moment layer is
  gone, and `check-haptics.ps1` now fails on raw service calls too. Hold-to-dab sends four detents
  through the planner.
- **Widget parity.** Widget palettes carry capabilities, not theme ids: face (mono / condensed /
  serif / system), registration marks, and ruled-paper rules. Signal is mono+marks, Foundry is
  condensed without marks, Vellum is serif with a rule and now uses the plate layout.
- **Settings by task:** Device · Theme · Dab · Demo · Play · App · Data · Advanced · About.

### Verification record
- **Tested (Windows, TerpyKit):** 693 XCTest, 1 skipped, 0 failures (10 `R9FeedbackTests`, including
  the new quiet-confirmation test for the R10 events).
- **Syntax:** `swiftc -parse` clean on 162 app/extension files.
- **Gates:** `check-spacing.ps1` and the stricter `check-haptics.ps1` pass.
- **Compiled:** IPA run `47476007024` green on `macos-15-intel`;
  `build-output/r10/Terpy-2.4.0-unsigned.ipa` (8.2 MB; `com.terpy.app` 2.4.0 (12), iOS 26.0 min,
  widget extension 2.4.0 (12) embedded, Live Activities enabled).
- **Rendered:** screenshot run `47476866134` green; 57 images in
  `build-output/r10/shots/…/screenshots/`, including the new **claim** and **firstDab** steps in
  Alchemy dark and light, plus the three R9 themes. Every screen marker resolved and no test
  crashed. The images were checked by palette/presence, not eyeballed.

### Not done (deliberate)
- **`HeatView` is not deleted.** It is a hidden route for one release; delete it after Dab has run
  on hardware.
- **Widget layout** is still the R4 information architecture; only the face, marks and rules are
  theme-driven. A real redesign should follow the R11 data work.
- **Live Activity** gets the same face/rules parity, not a new layout.
- **Alternate icons** remain deferred (primary T).

### Next
- Owner: sideload v2.4.0. Check the three tabs, the folded Dab detail, hold-to-dab detents, and a
  fresh-install run (Welcome → Claim → First dab; no heat in the demo). Then the three new themes'
  widgets.
- R11 is the data release: settle Q21 and the draw sensor with a captured cycle, tune thresholds
  and Rip grades from real cycles, add a one-file cycle report, harden reconnect/contention, and
  round-trip backup/restore.

---

## R9 — "Instrument" (v2.3.0, build 11) · not yet on the phone

An aesthetic rehaul, a shorter flow, one feedback vocabulary and three new themes. Full record:
`docs/R9_AESTHETIC.md`; palettes: `docs/THEMES.md`.

### What should now work
- **Nine themes.** Signal (1-bit dither, dark), Foundry (stamped industrial, dark), Vellum (paper
  and ink, light + dark) alongside the six existing ones. All three use the token engine; no
  feature view checks a theme id.
- **A hierarchy.** `TCard` takes a role (hero / panel / row); hero cards get more air. Six
  semantic type levels exist on `ThemeTypography`.
- **Four tabs:** Dab · Live · Tune · Play. Lights moved into **Tune** (Profiles · Ramps · Lights);
  the Lights route still works for deep links.
- **Home is more of the dab surface:** while a cycle runs it shows the live graph and draw meter,
  under the "Ready in ~N s" briefing.
- **The theme question waits:** onboarding no longer asks for a look. After the first recorded
  cycle, Home offers a one-time "Choose a look" card; existing owners with a saved theme never see it.
- **Settings by task:** Device · Theme · Dab · Demo · Play · App · Data · Advanced · About.
- **One feedback vocabulary:** start sent / confirmed, ready, stop, boost, refusal, queued stop,
  emergency and cycle saved all route through `FeedbackPlanner` + `FeedbackCenter`. Emergency has
  one banner that stays until dismissed.

### Verification record
- **Tested (Windows, TerpyKit):** 692 XCTest, 1 skipped, 0 failures (new `R9FeedbackTests`, 9 cases).
- **Syntax:** `swiftc -parse` clean on 162 app/extension files; spacing and haptics gates pass.
- **Compiled:** IPA run `47470021615` green on `macos-15-intel`; `build-output/r9/Terpy-2.3.0-unsigned.ipa` (8.1 MB; `com.terpy.app` 2.3.0 (11), iOS 26.0 min, widget extension 2.3.0 (11) embedded, Live Activities enabled).
- **Rendered:** screenshot run `47471671330` green; 53 images in `build-output/r9/shots/…/screenshots/`, including Signal/Foundry on Home, Settings, Tune and Lights, Vellum light on those four plus Vellum dark Home. Every screen marker resolved and no test crashed.
- **Image check:** pixel analysis confirms each capture uses its theme's background, card surface and hairline (e.g. Signal 48 % ground / 37 % plate / 4 % ink; Vellum 45 % page / 42 % card / 1 % rule / 3 % red). The images were not eyeballed: this session cannot display them. Open the folder to judge spacing, type and density.
- **NOT verified:** compiled and rendered in CI, not run on hardware. Signal, Foundry and Vellum were captured on Home, Settings, Tune and Lights (Vellum in both appearances); the images were checked for palette/surface presence, not eyeballed. Contrast is computed from hex values. Haptics, sound, the Ready transition and Stop placement are unverified.

### Not done (deliberate)
- **Home/Heat merged into one screen.** Live remains for timers, presets and history; Home now
  carries the live graph/meter. Deleting Live is a separate change.
- **Three-screen onboarding.** The theme step is gone, but the Bluetooth explainer and scan remain
  separate because the permission prompt needs its own explanation.
- **Alternate icons** for Signal, Foundry and Vellum; primary T only (allowed by the brief).
- **Widget layouts** beyond the matching palettes; the Live Activity is unchanged.

### Next
- Owner: sideload the v2.3.0 IPA. Try each new theme on Home and Live, one cycle on Signal and one
  on Vellum (banding, ruled-card legibility), the Tune hub, and the post-first-dab theme invite
  (fresh install or reset the flag). Send the Diagnostics export if anything looks wrong.
- If the visual pass is accepted, R10 should merge Live into Dab and redesign the widget/Live
  Activity surface.

---

## R8 — "Feel" release (v2.2.0, build 10) · not yet on the phone

The 20-item UX review, built as one release. Full status table: `docs/R8_FEEL.md`.

### What should now work
- **Home above the fold:** compact profile header with a pencil (the old full-width "Edit" row is gone), the action directly under the dial, and presets ordered by last use.
- **"Hold to dab":** the Home action says dab and uses the last-used profile. Presets reorder themselves.
- **Preheat briefing:** "Ready in ~N s" from the owner's own heat-up history, target/time, and one tip from the last recap.
- **Session card:** cycles so far, the reload countdown and End, once a sitting has 2+ cycles or a reload is running.
- **Recap that tells you what to do:** `CycleAdvice` names the problem (early pull, hot peak, early stop, spiky draw, no draw, chamber care) and the card stays until dismissed. "Tune" prefills the normal quick-edit sheet. Device-button cycles say "Captured from the device button".
- **History-based tuning:** Stats shows one suggestion after 3 similar cycles (shorter time or lower temp) and opens the same reviewed editor.
- **Battery in dabs:** "~9 dabs" from the median battery drop of real cycles, hidden while charging or without history.
- **Care ritual:** when care is due, Home adds a "Warm q-tip" row that opens the existing 20 s low-temp cycle.
- **Looks on Home:** three one-tap looks, only when idle and connected.
- **Outside the app:** new "Dab in Terpy" / "Same again in Terpy" Shortcuts and Siri phrases. They open the confirmation; they never start heat.
- **Smaller:** screen stays awake while heating; failed connections mention the Puffco app holding the link; start logs "tap → sent in N ms" to Diagnostics.

### Verification record
- **Tested (Windows, TerpyKit):** 683 XCTest, 1 skipped, 0 failures (new `R8AdviceTests`, 14 cases).
- **Syntax:** `swiftc -parse` clean on all 159 app/extension files; `check-spacing.ps1` and `check-haptics.ps1` exit 0.
- **Compiled:** IPA run `47465485302` green on `macos-15-intel`; `build-output/r8/Terpy-2.2.0-unsigned.ipa` (8.1 MB; `com.terpy.app` 2.2.0 (10), iOS 26.0 min, widget extension 2.2.0 (10) embedded, `terpy` URL scheme, Live Activities enabled, unlock key present).
- **NOT verified:** nothing rendered or run. The new Home stack, session card, look chips, Tune sheet and advice text have never been on a phone. Advice thresholds and the heat-up estimate are tuned on synthetic data. Contention copy is a guess, not a measured failure mode.

### Deferred (with reasons)
- **Ride-along 1v1:** the faceoff steam needs `FaceoffSample` with raw draw + state; the recorder stores a normalised draw level. Needs a telemetry bridge and a one-round match path. First item for R9.
- **Scripted first-run demo:** onboarding already offers Demo; a guided cycle is a separate change.
- **Tab restructure / one theme / weekly report:** not touched in R8; Home's order was the low-risk fix.

### Next
- Owner: sideload the v2.2.0 IPA, run the normal smoke test plus the recap/advice path on a real cycle and a device-button cycle. Send the Diagnostics export if the new text looks wrong.
- **R9 brief is written:** `docs/R9_AESTHETIC_PROMPT.md` — aesthetic rehaul, flow cleanup, haptics/feedback contract, and three new themes (Signal, Foundry, Vellum). Slice 0 is an audit + design contract; no UI changes until the owner approves it.

---

## R7 — lantern/lighting rebuild and early-stop fixes (v2.1.0, build 9) · branch `r7` merged to `main` · not yet on the phone

### What should now work
- **Lights tab:** lantern is the hero (device-confirmed colour display, On/Off, brightness, hue/saturation/value + hex + recents + swatches). Picking a colour writes the lantern (debounced). Collapsed: Looks, Motion, Auto-off/sunset, Per-phase, Presets, Last writes (with Test lantern).
- **Lighting fixes:** fresh device reads before each write, colour ladder (CBOR, legacy 8-byte, mirror hc/N/colr), timer encoding detected from `ltrn/time`, warn-only cmd/stealth read-back, stronger Proxy detection, write ledger in Lights and the diagnostics export, per-phase lighting restores the lantern, profile `lightingPresetId` resolves.
- **Early stop (Terpy-side):** stale-temperature stop does one confirm read first; link loss mid-cycle keeps the timer ("device may still be heating"); stale queued Stop dropped; every Stop tagged with its source; Diagnostics **Cycle timing capture** (device elap/tott/remaining vs Terpy hold clock, CSV).

### Verification record
- **Tested:** TerpyKit 669 XCTest, 1 skipped, 0 failures (clean build).
- **Compiled:** IPA run `46991768499` green; `build-output/r7/Terpy-unsigned-ipa/Terpy-2.1.0-unsigned.ipa`.
- **NOT verified:** nothing on hardware or rendered. Mock refusals prove the ladders, not the Proxy. Unknown on device: whether `ltrn/colr` takes CBOR, timer encoding, whether `lbrt[2]` drives the LEDs. **Early stops are not fixed by this build if the Proxy counts its timer from the button press (Q21):** the capture (steps 240–249) settles that; a longer device time is a deliberate next step and was not written.
- `docs/research/06-lighting-audit.md` was not saved to the repo; its findings are summarised in DECISIONS.

### Next
- Owner: sideload, run steps 250–269 (lighting) and 240–249 (timing capture), send the Last writes ledger, the timing CSV and diagnostics export.

---

## v2 R5 + R6 — gap analysis and parity build (v2.0.0, build 8) · merged to `main` · not yet on the phone

R4 (Alchemy) was already merged to `main` (8531499); the R4 section below that says "not merged" is stale. R5 report: `docs/research/04-competitor-gap-2026-12.md`. Build list taken as approved by the owner's "run R5 and R6, merge when complete" (2026-12-02); mid-cycle override and anything needing new device reads were not.

### What should now work
- **F1 hold clock:** the countdown, dial, strip, Live Activity and multi-dab session time start at Ready, not at button press. Heat-up no longer eats the session.
- **F2 pull detection:** one adaptive detector and one threshold set across Heat meter, graph, counter, recap. "Draw sensor looks flat" message; Sensor check has a Cycle capture with CSV.
- **Ramp share:** link (`terpy://ramp?d=…`), QR, file; validated, clamped, all-or-nothing import with preview; saved only on explicit tap, never armed.
- **Cycle analysis:** heat-up time, pulls from dips, chamber-health grade (estimate, needs 3 similar cycles) in recap and session detail.
- **Staged connection check** with remediation (no new traffic); analyzer summary in exported log.
- **Session share card** (1080×1920 image, no consumption counts).

### Verification record
- **Tested (Windows, TerpyKit):** 621 XCTest, 1 skipped, 0 failures; 24 Swift Testing pass.
- **Compiled:** unsigned IPA run `46972902515` on `r6` (macos-15-intel) green; `build-output/r6/Terpy-unsigned-ipa/Terpy-2.0.0-unsigned.ipa` (7.8 MB; `com.terpy.app` 2.0.0 (8), iOS 26.0 min, widget extension embedded, `terpy` URL scheme registered).
- **NOT verified:** nothing has run on the phone or been rendered. Q21 (does device `elap` include preheat) is still open; the hold clock does not depend on it but assumes `tott` is hold length only. Draw thresholds (0.10 span, 5× jitter gate) and the A–D grade bands are tuned on synthetic data only. Share-card output size, QR scan by Camera, Files share, and Demo-mode flow are unseen.

### Likeliest mistakes
1. Pull still not registering if the real `led/dif` read doesn't change; steps 236–239 capture the data to settle it.
2. Hold clock fallback when the app joins a cycle already at temperature (uses device clock, may include heat-up).
3. SwiftUI layout of the new cards/sheets in the six themes.

### Next
- Owner: sideload, run `ON_DEVICE_TESTS.md` Phase 20 (230–239, timer and pulls first), Phase 18 (220–229), R6-B (210–219). Send a Sensor check cycle capture and the diagnostics export.
- See `docs/RECOMMENDATIONS.md` for deferred and refused items.

---

## v2 R4 — Alchemy (v1.7.0, build 7) · branch `r4` · not merged · not yet on the phone

Alchemy is the sixth theme: nine OPUS MAGNUM palettes, bundled Cormorant/Cinzel/IBM Plex Mono, a ruled instrument dial, plate controls (inverting buttons, ledger sliders, ✓/✕ toggles, stepped hold fill), glyph set, dither dissolve moments, dry mechanical sound cues, themed widgets and Live Activities, Alchemy app icon, three free starter accessories (Ruled Instrument, Dither Dissolve, Alchemy icon). No heat, Bluetooth, safety or protocol code changed. Details: `docs/THEMES.md`, DECISIONS 2026-11-27 (R4), `docs/UPDATE_NOTES.md`.

### Verification record (R4) — what each claim rests on
- **Compiled:** IPA run `45963543256` on `22a1c3f` (macos-15-intel) green. Two earlier archives failed on real compile errors (a dangling `.animation` in `TToggleStyle`, a type-check timeout in the dial, a missing `theme` in `RampView`) and were fixed; this is the first time all of R4 type-checks.
- **Tests (Windows, TerpyKit):** 557 XCTest, 1 skipped, 0 failures; 24 Swift Testing tests passed (new: contrast policy for all nine palettes, free-starter ownership). Linux CI `kit` green on the R4 push. TerpyKit was not changed after that run.
- **Gates:** `swiftc -parse` clean on all 150 app/extension/UI-test files; `check-spacing` and `check-haptics` exit 0. Asset script `--verify` passes (41 files, SHA-256 manifest). Widget palette helper assertions (22) and the mechanical-sound probe (16 cues, longest 0.177 s, peak 0.16) ran on Windows against the real renderer.
- **Independent review** found four issues (toggle compile error, Albedo locking the Appearance control, palette lost on backup restore, starters lost on restore) — all fixed and covered by code, not by a render.
- **NOT verified:** nothing has been rendered or run. **No screenshot run was made for R4** (owner chose to test it himself), so pixel parity of the five older themes, contrast with the CRT overlay on a real screen, Dynamic Type at accessibility sizes, widget and Live Activity layout, the instrument dial and sound character are all unconfirmed. Contrast figures are computed, not measured.

### Artifact
`build-output/r4/Terpy-unsigned-ipa/Terpy-1.7.0-unsigned.ipa` (7.7 MB; `com.terpy.app` 1.7.0 build 7; iOS 26.0 minimum; widget extension embedded; unlock key present; seven Alchemy alternate-icon entries present with the Alchemy icon; Plex Mono also in the widget). Sideload this one.

### Likeliest mistakes
1. Contrast or texture legibility on the real screen (Nigredo/Saturnus alarm, Azoth/Saturnus secondary are closest to the floor).
2. Layout at the largest Dynamic Type sizes and in fixed-size widgets, which no render has seen.
3. The dial's dither arc and fixed ticks at other device sizes; `ThemePicker` tile uses the sigil, not a dial.

### Next
- Owner: sideload, run `ON_DEVICE_TESTS.md` Phase 17 (195–205) and the regression steps 190–194. Merge `r4` only after that looks right.
- Then R5 (competitor gap analysis, document only), R6 (parity build).

---

## v2 R3 — Theme engine for Alchemy · `r3` · no release bump

Theme capabilities now include plate surfaces, stepped animation, dither patterns and transitions, segmented meters and gauges, a themed loader, Ritual/Laboratory modes, a static CRT overlay, glyph-set hooks and sub-palette preferences. The five registered themes keep their existing factories and default token values. No device, heat or protocol logic changed.

- Verify the prototype in the simulator with `-demo -screenshotMode -plate-engine-preview -screen home -appearance dark`, optionally `-variant Nigredo`; `-appearance light` resolves Albedo. This is not a selectable production theme. The prototype uses system mono, not the final Alchemy type stack.
- Core verification: Linux CI run `45957301280` passed (557 XCTest cases, 1 skipped, 0 failures; 21 additional Swift Testing cases passed). Windows ran the compiled package suite with `swift test --skip-build` with the same counts. A fresh Windows rebuild timed out; Linux CI rebuilt the package.
- App verification: IPA run `45958073655` passed on `c7d647c`; the app and widget are packaged in `build-output/r3/Terpy-unsigned-ipa/Terpy-1.6.0-unsigned.ipa` (6.9 MB, 1.6.0 build 6). Swift syntax, spacing and haptics gates passed. No R3 screenshot run; pixel-level parity of the five themes and contrast with the CRT overlay remain unverified.
- R4: register Alchemy, ship fonts and vector glyph assets, finish dial and control treatments, verify screens, widgets and Live Activities, and inspect dark and Albedo screenshots. R3/legacy regression steps: 190–194 in `ON_DEVICE_TESTS.md`.

---

## v2 R2 — Heat and Ramp are two pages (v1.6.0) · merged to `main`
R2 merged and pushed as `88b8486`. The Ramp tab and Settings gear still need their on-device check.

### What should now work
- Tabs Home · Heat · Ramp · Lights · 1v1; Settings is the gear at the top right of each tab and opens inside that tab.
- Heat has no ramp setup (one line links to Ramp). The Ramp page: status, curve with live marker, presets, my ramps, slot bindings, reset learning. Arming says what it did and offers Undo.
- Details: DECISIONS 2026-11-27 (R2), `docs/UPDATE_NOTES.md`.

### Verification record (R2)
- `swiftc -parse` clean on all Swift files, `check-spacing.ps1` and `check-haptics.ps1` exit 0; TerpyKit untouched. **CI IPA green on the first compile** (run 45954170827, `r2`, `macos-15-intel`, 6.8 MB, `com.terpy.app` 1.6.0 (6), iOS 26.0 min, widget extension embedded, unlock key present). Sideload `build-output/r2/Terpy-unsigned-ipa/Terpy-1.6.0-unsigned.ipa`. Not rendered, not on hardware, no screenshot run (R1 had the one).

### Next
- Owner: sideload, run `ON_DEVICE_TESTS.md` Phase 14 (160–176) and Phase 15 (180–189).
- See R3 above; next theme milestone is R4.

---

## v2 R1 — flow, feel and UI fixes · merged to `main` (v1.5.0) · IPA green, not yet on the phone

v1.4.0 runs well on the owner's Proxy (owner, 2026-11-27). R1 sits on top of it; branch `r1` is unmerged to `main`, no IPA built yet, no screenshot run yet.

### What should now work
- **Stop from any tab:** a live-cycle strip (phase, temperature, time left, Stop) above the tab bar while a cycle runs; action errors and heat toasts show on every tab.
- **Touch feedback:** touch-down haptic in every `TButton` (Stop firmer), a press style for tappable cards; Haptics Off stays silent.
- **One spacing scale** (4·8·12·16·24·32, `Space` + `theme.space`), checked by `scripts/check-spacing.ps1`.
- **Home:** Stop/Start no longer pushed down by errors; presets disabled with a reason; dial adjust only where it can write; "Edit <profile>" button.
- **1v1 / House:** scrolling live round with pinned controls, hold-to-start, confirmed exits, wager booked or warned on Ready, results and reasons beside controls.
- **Honest states with buttons** on Heat, Stats, Presets, lobby, pre-round, Quests, House; preheat confirmation shows the block reason; settings guards while a cycle runs; slot-write sheet can't be closed mid-write.
- **Care/Data/Collection:** results beside the control with Undo; 44 pt rows, steppers and fields; non-colour cues; accessibility-size layouts.
- **Widgets / Live Activities:** dominant Stop, computed label contrast, unit carried, stale gating, Demo marker, Faceoff Stop.
- Full list and the rest of the reasoning: `docs/UX_AUDIT.md`, DECISIONS 2026-11-27 (three entries).

### Verification record (R1)
- All Swift files in `App/` and `Extensions/` pass `swiftc -parse` (syntax only); `check-spacing.ps1` and `check-haptics.ps1` exit 0. TerpyKit was not touched (557 tests unchanged, not re-run this session).
- **CI:** the unsigned IPA compiled green on the merged R1 code (run 45949510588, `r1` @ `cde56c2`, 6.7 MB); one screenshot run inspected (run 45950429819, 69 shots; findings in DECISIONS). A follow-up commit fixed a duplicate Stop on Home/Heat and see-through strip glass; the second IPA run (45952015423, `r1` @ `561319e`, 6.7 MB) compiled green. **Sideload `build-output/r1b/Terpy-unsigned-ipa/Terpy-1.4.0-unsigned.ipa`** (the earlier `build-output/r1` IPA lacks the fix).
- Not on hardware. Screens outside the shot set (match flow, House, Care, Stats, Profiles, sheets, overlay, widgets) were not seen.

### Next
- Owner: approve pushing `r1`, one IPA build (CI) and the one R1 screenshot run (finds spacing faults, D2). Then sideload, run `ON_DEVICE_TESTS.md` Phase 14 (steps 160–176).
- Deferred from R1: B5 keep-tab-state, C6 screen diet (Settings/Lights/House/Stats/Care restructure), `.widgetURL`, Control Center Stop, trophy-shelf link, preheat overlay above sheets.
- Then R2 (Ramp page and the Settings gear).

---
## v1.4.0 — N2–N5 built (themes, moments/sound/haptics, progression, The House) · IPA built · awaiting the owner's device test

### What should now work (all of it in Demo mode)
- **N2 themes:** theme engine tokens (no per-theme special cases); **Sage** and **Grandaddy Purp** (dark only), five-tile live picker, widgets/Live Activities in the theme's palette, alternate icons (Sage, Purp + 4 cosmetic icons) with "Match icon to theme".
- **N3 moments:** Ready bloom, cycle recap card, score reveal, round/match bursts per theme, rank-up takeover, trophy reveal, personal bests, ladder-tier callout, Today card; synthesized sound effects (switch in Units & feel, obeys silent switch); Haptics Full patterns. Victory lights deferred.
- **N4 progression:** XP (technique and cadence only, first three matches a day), levels to 50 with titles, Daily done state + streak with freezes, three weekly quests, ~40 stickers, ~60 cosmetics that apply (accent, dial skin, win effect, lighting look, app icon, title).
- **N5 The House (play money):** wallet + ledger, stipend, wagers and prop bets, double or nothing, capsule machine with pity, weekly wheel, Terp Slots (92 %), scratch-offs (90 %), odds sheets, master switch.
- **Backup format 3** with progression and economy; restore/reset reload live stores.

### Verification record (v1.4)
- Windows `swift test`: 557 tests, 1 skipped, 0 failures. CI `kit` (Linux Swift 6.0) green on the merged foundations.
- IPA: run 44459537259, compiled on `macos-15-intel` with Xcode 26.3; app and widget 1.4.0 (5), 6.5 MB. The first full compile found one type-checker timeout (fixed). Inspected: `com.terpy.app`, iOS 26.0 min, widget extension embedded, 6 alternate icons registered, unlock key present (32 hex, not printed), Economy/Stickers/Cosmetics JSON bundled.
- Opus-high review of N2–N5: 8 findings fixed (DECISIONS 2026-11-19).
- Not on hardware. No screenshot run yet. Sound timbre, haptic feel and animation smoothness were never seen or heard.

### Owner: test v1.4
- Sideload `build-output/v1.4/…/Terpy-1.4.0-unsigned.ipa`, run `docs/SMOKE_TEST.md`, then `ON_DEVICE_TESTS.md` Phase 13 (steps 130–150). Send the diagnostics export, the Sensor check screenshots, and the failed step numbers.

### Open
- Draw meter on the Proxy (N1 §2.1 A vs B) is still unproven.
- Tag `v1.0.1` / `v1.4.0`: owner's call.
- One screenshot run after the device test (contrast of Sage/Purp over real glass).
- Numbers in §5–§6 (XP, Terps, odds): retune after a week of use.
- Sticker, cosmetic and title names need the owner's persona-rule check.

---

## Milestone: N1 — Stability (v1.0.1) · built, CI + IPA green · awaiting the owner's smoke test

### What should now work
- **Draw meters** (Heat `DrawMeter`, faceoff Rip Meter): integer-encoded `led/dif` values decode (they never could: candidate A, confirmed by test). If the sensor gives nothing for 2 s during a cycle, both meters say **No draw reading**.
- **Sensor check** (Settings → Advanced → Diagnostics): raw hex, decoded value, detected format, normalizer baseline/span/level, updates per second, last error, plus an optional WATCH on `led/dif` to test candidate B.
- **Connection:** one live event consumer per transport (S1); no stale session can cancel a newer link (S2); a drop during unlock reconnects instead of "legacy firmware" (S3); Bluetooth off marks the link down at once (S8); background pending connects arm after a disconnect (B4) and the background state watch re-arms on reconnect (B5).
- **Heat safety:** the stop guard arms only after an acknowledged Stop; a failed Stop stays one cycle and safety checks never pause (S4); Start waits for a pending slot select and reports the slot that heats (S5); Stop while reconnecting is queued (S6); Restore originals needs a known temperature (S7). No new path starts heat.
- **Records and reminders:** a quick mid-cycle reconnect resumes the same record (B6); due care reminders notify once (B2/B3); Bot's Rules restores each slot's own values (B1); restore/reset reload the live faceoff store (B9); app backups (format 2) keep the device backup byte-exact (B10); orphaned Live Activities end at launch (B11); Demo cycles stay out of the real widgets (B12); ramp begin/cancel races fixed (B7/B8).
- **UX:** Stats strip → real Stats, honest labels (U1/U2); Haptics Off is silent everywhere (U3, `scripts/check-haptics.ps1`); Care row on Home when due (U4); Lights Retry/Demo/Try again (U5); plain unlock rows (U6).
- **Docs:** `docs/SMOKE_TEST.md` (15 steps, ~10 min, run after every release); `ON_DEVICE_TESTS.md` steps 110–129; Q6 updated in `PROTOCOL_NOTES.md`; DECISIONS 2026-11-18.
- **Release:** `MARKETING_VERSION` 1.0.1, build 4. CI's duplicate macOS `App build` job removed (`ipa.yml` is the compile gate).

### Verification record (N1)
- Windows `swift test`: 398 tests, 0 failures (N1 adds `N1StabilityTests`, `N1RecorderResumeTests`, `N1BackupTests`, `N1ReminderTests`).
- `scripts/check-haptics.ps1`: passes.
- App code: reviewed (Claude Opus, high): no compile errors found; 5 logic bugs fixed (DECISIONS).
- CI on `a2e384b`: `kit` green (run 44365829049). Screenshots on the push ran only its free Linux gate (run 44365828976; the macOS job was skipped — it runs only when `.github/screenshots.trigger` changes). Unsigned IPA green (run 44373675385, artifact `Terpy-unsigned-ipa`, 3.7 MB). The IPA was not downloaded or inspected this session.
- Not on hardware. The owner runs `docs/SMOKE_TEST.md`; the draw meter must move on the real Proxy before N1 is done.

### Open for N1 (needs the owner)
- Diagnostics export + Sensor check screenshots during a pull (smoke steps 6, 7, 15) → decide §2.1 candidate B, answer Q6, retune `DrawNormalizer.Config` if needed.
- Anything else that misbehaved on the Proxy ("mostly works").
- Tag `v1.0.1` (owner approves the push).
- Vault: no Terpy note in the MASTER vault index; offer `/vault-update new Terpy`.

## Next: N2 — Themes (Sage, Grandaddy Purp) — after the owner's v1.0.1 smoke test.

---

## 2026-11-14 — post-M10 additions
- **Since the 11-11 record (already on `main`):** Tagged "T" app icon, credited Wikimedia Commons bot photos with a "Bot photos" off switch, tab-bar clearance fix, the 11-13 Demo fixes (ramp presets, pull calibration, sliders). See DECISIONS 2026-11-12 / 11-13.
- **New Shortcuts:** "Start a flavor in Terpy" (Slot 1–4) and "Start a faceoff in Terpy". Neither starts heat: the first selects the slot and shows the "Start heat?" confirmation, the second opens the 1v1 tab (DECISIONS 2026-11-14). Device steps 96 and 108 in `ON_DEVICE_TESTS.md`.
- **CI note:** the two `CI` manual runs on 11-13 (43481022427, 43483589922) show the macOS `App build` job *cancelled* at ~15 min with no log; the `kit` job was green. The unsigned-IPA archive job (same compile) is green on `860f1a0` (run 43491817050), so it is treated as the compile gate.
- **Windows `swift test`:** 372 tests, 0 failures (before the intents change, which is app-side only).

## Milestone: M10 — Hardening + release ✅ BUILT (2026-11-11) · v1.0.0 IPA ready · awaiting the owner's single live test

### What should now work
- **Wiring (built in parallel, now connected):**
  - Live Activities, widgets and `cycles.json` follow M4's `HeatStore` events (`subscribe`); a cycle gets a Heat Cycle activity when `source == .terpy`, or when it starts with Terpy open. Phase-stream inference is gone.
  - Faceoffs drive the Faceoff Live Activity (start at match start, update per round, end at match end or quit).
  - A round's Rip Score lands on the cycle it scored (`RecordedCycle.ripScore` → `CycleEntity` → Stats / session detail / export / backup), then `BackgroundServices.noteRipScore` updates `cycles.json` and the widgets with rank and rating.
- **Draw:** `DeviceStore` publishes the poll's draw (`latestDrawRaw`); live rounds reuse it (no extra BLE reads while heating), with a direct read only when it's stale. Calibration keeps its own reads; the device is idle then.
- **Settings:**
  - Onboarding's name screen offers **Calibrate draw sensor (optional)**, which opens `FaceoffCalibrationView`.
  - Settings → App → **Reset ramp learning** calls `RampStore.resetMemory()`.
  - The never-exceed cap now clamps the M5 profile editor, presets and ramps (`ProfileLimits.device(neverExceedF:)`), the Home dial (Demo), and Bot's Rules loads.
- **Backup/Restore** reads and writes M5's `ProfileArchive` (`Profiles.store`), reloads the library after a restore, and Reset clears it. The interim `Library.json` is removed.
- **Hardening:**
  - `DeviceSession.request` (raw frames from outside the session) now goes through `SafetyPolicy.validateRawFrame`: no auth, handle writes, watch/ack/prune, offset writes, mode writes or hard-blocked paths. Internal calls use the unguarded `dispatch`.
  - Faceoff/Profiles SwiftData stores pin `cloudKitDatabase: .none`.
  - One force-unwrap was removed.
- **Accessibility (code-level):**
  - Dial: one adjustable element, ±5 °F per step even in °C, phase and temperatures spoken with units, plus an "Edit profile" action.
  - 44 pt targets; Stop is labelled "Stop heat" everywhere; the hold-to-start hint explains how to start.
  - Rows stack at accessibility sizes on Heat, Stats, Care and Faceoff; widgets and Live Activities get spoken labels.
  - Counted/not-counted dots use shape, not only color; Reduce Motion gates the remaining slides and scales.
- **Release:** `MARKETING_VERSION` 1.0.0, build 2. `ipa.yml` runs on `v*` tags, names the IPA `Terpy-<version>-unsigned.ipa`, prints only the unlock key's length (a tag build with no key fails), and attaches the IPA to a **draft** release.
- **Docs:** `ON_DEVICE_TESTS.md` is one 104-step live-test script (sideload → claim → M3–M9 → wiring → battery → accessibility). `PROTOCOL_NOTES.md` lists every [UNCONFIRMED] Proxy assumption (Q1–Q30), each with the step that settles it.

### Not built (decided)
- "Start Flavor on Terpy" / "Start a faceoff against …" App Intents. Selecting a slot and then starting would race on a build only checked by compiling, and "Preheat in Terpy" already covers a confirmed start (DECISIONS 2026-11-11 M10).

### Verification record (M10)
- Windows `swift test`: 362 tests, 0 failures (M10 adds `M10WiringTests`: Rip Score codable/mapping/link, never-exceed limits, raw-frame guard).
- CI `kit` green on `e84fb65` (run 43156749988). macOS runs: 2. First, the tag `v1.0.0` IPA run 43156996680 **failed** on `c292488` (Swift type-checker timeout in `RampCurveEditor`), fixed in `64db15b`. Then the IPA run 43157286497 (manual dispatch on `main` @ `64db15b`) was **green**. Screenshot jobs: gated and skipped.
- IPA inspected at `.cię57286497\Terpy-1.0.0-unsigned.ipa`: `com.terpy.app` 1.0.0 (2), arm64 app and appex, MinimumOSVersion 26.0, `PlugIns/TerpyWidgets.appex` (`com.terpy.app.widgets`, widgetkit), both bundles ad-hoc signed, Bluetooth usage string, `UIBackgroundModes` bluetooth-central, `NSSupportsLiveActivities`, App Group key, and the unlock key present (32 hex chars, value not printed).
- **Open:** tag `v1.0.0` still points at the failed `c292488`, so there is no draft release yet. Moving the tag to `64db15b` (delete and re-push it) needs the owner's OK; the next tag push then builds the IPA and attaches it to a draft release.
- Not on hardware. Not screenshotted (owner rule). Accessibility was checked in code only; VoiceOver and Dynamic Type get checked in live-test phase 10.

### Likeliest mistakes (M10)
1. **App code is compile-checked only.** The wiring (heat events → activities, Rip Score link timing, the restore reload) first runs on the phone. If Stats shows no Rip Score after a round, check that the round's heat cycle started within 10 s before the live screen and before the round resolved (`RipScoreLink`).
2. **The Heat Cycle activity now also starts for device-button cycles while Terpy is foreground.** If that's unwanted, set `started` to `source == .terpy` only, in `BackgroundServices.deviceChanged`.
3. **Shared draw value timing.** Live rounds take the poll's draw if it is ≤ 0.45 s old. If the meter looks steppy, lower `faceoffDraw(maxAge:)` or raise the heating poll rate.

## Next: the owner's live test
- Install `Terpy-1.0.0-unsigned.ipa` with Sideloadly and run `docs/ON_DEVICE_TESTS.md` top to bottom. Send back the diagnostics and background-log exports.
- The next session folds the exports into `PROTOCOL_NOTES.md` (golden vectors) and fixes what failed (v1.0.1).

---

## Milestone: M3 — BLE connect, claim, auth, live dashboard ✅ BUILT (2026-11-11) · awaiting the owner's on-device run

### What should now work
- **Onboarding:** Bluetooth step shows the iOS permission prompt → live scan of nearby Puffcos (name, model guess, dBm; non-Proxy models badged "Untested") → tap to **claim** → connect + unlock → device info (firmware, chamber, Proxy detection) → **first-connect byte-exact backup** of all 4 slots + settings (saved once per device under Application Support/Terpy/Backups) → name it → Home.
- **Home** shows live state, chamber temp, target, countdown, battery and charging from whichever source is active (Demo or the claimed Proxy); status rail shows Connected / Reconnecting in Ns / Waiting for device / **Unlock key missing**. Stop is one tap away during any cycle, including one started from the device button.
- **Demo mode** now runs TerpyKit's real `DeviceSession` against `MockPuffco` + `MockTransport` (heat only on a direct tap). Screenshot mode keeps a frozen canned snapshot.
- **Reconnect:** foreground backoff 1/2/5/15 s; background = pending connect + state restoration (`com.terpy.central`, `UIBackgroundModes: bluetooth-central`). Auto-reconnect on launch to the claimed device.
- **Settings → Device** (name, status, firmware, chamber, backup note, Reconnect, Forget, Claim a device) and **Settings → Advanced → Diagnostics** (header, connection events, last frames, **Export log** via the share sheet; UNLOCK/SEED redacted, key hex scrubbed).
- **Access key** from `PUFFCO_ACCESS_KEY_HEX` → Info.plist `TerpyAccessKeyHex`; CI (`ci.yml` app job, `ipa.yml`) writes `Config/Secrets.xcconfig` from the secret. Without a key the app builds and Demo works.
- **iOS 26.0 deployment target** (owner, 2026-11-11); Liquid Glass only.

### Files
- `App/BLE/`: `CoreBluetoothTransport` (PuffcoTransport), `BLECentral` (CBCentralManager + restore), `ConnectionManager` (state, scan, claimed list, transports for claimed IDs only).
- `App/Stores/`: `DeviceStore` (the device surface for all screens), `DeviceSupport` (AccessKeyProvider, DemoKey, BackupStore, AppLogSink, ProfileChip, LinkStatus), `AppModel` (owns both; `activateSource()`, `claimAndConnect`, `startClaiming`).
- `App/Features/Onboarding` (ScanStep + new ConnectStep), `Home`, `Heat`, `Settings` (+ `DiagnosticsView`), `App/Components/DialPhase.swift`; `App/Demo/DemoDeviceSource.swift` deleted.
- TerpyKit: `Device/DeviceInfo.swift` (ChamberType, FirmwareInfo, DeviceInfo, ProfileSlotSummary, DeviceBackup, `readDeviceInfo` / `readProfileSummaries` / `readActiveProfile` / `selectProfile` / `readBackup`), `Device/Discovery.swift` (PuffcoScanFilter, ReconnectBackoff, DashboardState, DiagnosticsLog), `DeviceSession.prepareEncodings(info:)`; tests `M3ConnectTests` (14).
- Config: `Config/Terpy.xcconfig`, `Config/Terpy-Info.plist`; docs: `ON_DEVICE_TESTS.md` M3 steps 1–12, `PROTOCOL_NOTES.md` Q8–Q16.

### API notes for the M4–M7 integration sessions
- Get the live session from `model.device.session` (nil when not connected); never build a `UserHeatRequest` outside `DeviceStore.startHeat()`.
- Read UI values from `DeviceStore` (`dashboard`, `info`, `slots`, `link`, `timeUnit`); add new device actions as `DeviceStore` methods that call `DeviceSession`, set `actionError` with `TerpyError.userMessage` on failure.
- Transports come only from `ConnectionManager.transport(for:)` (claimed IDs). Frame logging: pass `DeviceStore`'s sink (already wired) — don't log raw bytes yourself.
- `canEditProfiles` gates real-device slot writes; M5 replaces it with `SlotSync` (backup already on disk).

### Verification record (M3)
- Windows `swift test`: 254 tests, 0 failures.
- CI app build (macOS, dispatched `ci.yml`) **green** on `f592af3`, run 43054956097 (kit job green in the same run). One macOS run used.
- Fixed a pre-existing Linux-only race in `QueueTests.testStopBurstIsThreeWrites45msApart` (it failed `kit` on `48abb81`, `14e8144` and `eefe454`): the test now advances mock time before waking the session clock.
- Screenshots: not run (owner rule).
- Not on hardware: the owner runs `docs/ON_DEVICE_TESTS.md` M3 steps 1–12 and sends the diagnostics export.

### Likeliest mistakes (M3)
1. **The Proxy may not answer like the mock** (firmware bytes, state enum, time unit, pairing prompt). Everything is logged and exported; first-run failures should come with the export (PROTOCOL_NOTES Q8–Q16).
2. **CoreBluetooth timing:** connect timeout 10 s, op timeouts 6 s, 5 failed polls = link lost. If reconnect feels slow or flappy on device, tune those in `CoreBluetoothTransport` / `DeviceStore.pollLoop`.
3. **Official Puffco app holding the link** or an old iOS bond can block the connect; force-quit the official app, and if pairing fails, forget the device in iOS Settings → Bluetooth and retry.

## Next session: M4 — Heat control (after the owner's M3 device run)
- Fold the M3 diagnostics export into `PROTOCOL_NOTES.md` (golden vectors for real frames), then heat start/stop/boost from Terpy, timers, interlock UX, Live Activity groundwork.

---


## Milestone: M1 — Protocol core + MockPuffco ✅ DONE (2026-11-10)

Done criteria met: golden-vector, auth (fixture key), queue and state-machine tests, plus a full simulated MockPuffco heat cycle, pass on Windows (`swift test`, Swift 6.4.2) and on the CI `kit` job (Linux, Swift 6.0).

### Built so far
- **M0:** XcodeGen `project.yml` (iOS 18.0, `com.terpy.app`), hello app `App/TerpyApp.swift`, CI `ci.yml` (`kit` on push; `app` manual) and `ipa.yml` (manual unsigned IPA), private repo `cemincey/terpy`, sideload verified on the owner's iPhone.
- **TerpyKit 0.1.0** (`Packages/TerpyKit/Sources/TerpyKit`, Foundation-only, no dependencies):
  - `Protocol/`: `Framing` (UUIDs, opcodes, `SequenceCounter`, Command/Reply/Event frames, payload builders, `DeviceLimits`, redacted `FrameLog`), `Paths` (full path table + slot/live helpers), `ValueCodecs` (dual `G`, chamber/profile temps f32|i10, `TimeUnit` + `TimeUnitLearner`, battery, dabs, firmware letters, api series, names, `FormatCache`), `Auth` (pure-Swift SHA-256, `AccessKey` (redacted), `PuffcoAuth.token`), `Errors` (`DeviceStatus` errno table, `TerpyError` with user text).
  - `Device/`: `PuffcoTransport` protocol; `DeviceSession` actor (connect ladder, unlock, serialized queue with a high lane, 2 s timeouts, read-only retries, write-with-response fallback, watch/ACK, typed reads, poll → state machine, start/stop/boost, verified temp/time writes); `Safety` (`ModeCommand` allowlist, `SafetyPolicy`: hard blocks, clamps, write guard).
  - `Heat/HeatStateMachine`: `OperatingState`, `HeatPhase`, events, `CycleSummary` (≥ 20 s and ≥ 450 °F to count), `Interlocks`, emergency stop.
  - `Util/`: `TerpyClock` (`SystemClock`, `ManualClock`), `SeededRNG`, `LogSink` (+ ring buffer), `Temperature`/`HeatLimits`.
  - `Mock/MockPuffco`: Lorax protocol incl. auth, path store, watches, first-order thermal model, draw dip, battery drain, device button, faults (dropped/corrupt/failed replies, silent temperature, runaway heater) + `MockTransport` (connect failures, link drop, no-response write rejection).
- **M5 core** (`Profiles/`, `Heat/Ramp*`): profile model + validation/clamp report, 8 built-in presets, slot-sync planner/executor with diff, backup, read-back rules and rollback offer, slot sets, `RampCurve`, MinceWare parametric shapes, pacer, adaptive governor, `RampEngine` (`RampSink`/`SlotIO` adapters wired at M5 integration). Handoff: `docs/handoff/M5-core.md`.
- **M6 core** (`Lighting/`): CBOR codec, legacy 8-byte encoder, Proxy color/gradient docs + 7 moods incl. lava/confetti particles, brightness/lantern/stealth planners, per-phase lighting, 10 looks, presets, sunset-fade planner. Handoff: `docs/handoff/M6-core.md`.
- **M7 core** (`Faceoff/`): draw normalizer, puff counter, temp-dip detector, quality gate, Rip Score + `ScoringConfig`, round engine, bot engine + 13 personas (156 original lines), match modes, Daily Challenge, Elo/ranks/daily cap, ladder/unlocks. Handoff: `docs/handoff/M7-core.md`.
- **Tests:** 241 total after the M5/M6/M7 merge (Windows, 0 failures). M1's set (67): `GoldenVectorTests` 18, `AuthTests` 9, `QueueTests` 11, `SafetyTests` 9, `StateMachineTests` 10, `HeatCycleTests` 6, `TerpyKitTests` 4.
- **Scripts:** `scripts/extract-protocol-constants.ps1` (written, **not yet run**); `Config/Secrets.example.xcconfig` now uses `PUFFCO_ACCESS_KEY_HEX` / secret `PUFFCO_ACCESS_KEY`.

### Verification record
- ✅ Windows `swift test`: 67 tests, 0 failures, three consecutive runs (no flakes). Run it in a terminal opened after the Swift install so `SDKROOT` is set.
- ✅ CI `kit` job green on `8d6fb48` (run 42920452244): Linux Swift 6.0, 67 tests, 0 failures.
- Not on hardware yet. Everything protocol-shaped is tested against the documented format and the mock; the Proxy confirms it at M3.

### Likeliest gotchas going forward
1. **Mock ≠ Proxy.** MockPuffco uses modern float32 encodings and a tuned-guess thermal model. Operating-state numbers (§13 #4), time units and the 3-byte watch event layout must be checked against real frames at M3; record them in `PROTOCOL_NOTES.md` and add them as golden vectors.
2. **Key setup before M3:** run `.\scripts\extract-protocol-constants.ps1 -SetActionsSecret` once `gh` is authenticated (or without the switch, then `gh secret set PUFFCO_ACCESS_KEY` with the hex on stdin). It prints only length and fingerprint. If the site layout changes the script throws with a clear message; update the regex.
3. **Stop waits behind an in-flight request** (≤ 2 s worst case) because the queue is strictly one-in-flight. If that feels slow on the device, revisit at M4 (e.g. a shorter timeout while heating).

4. **Windows Swift 6.4 is more permissive than CI's Swift 6.0.** The M6 merge passed locally but failed CI on literal-key type inference (fixed in `CBORValue.intMap`). Treat the CI `kit` job as the real gate before calling TerpyKit work done.

### Owner inputs still open
- ~~Proxy firmware version~~ → owner 2026-11-11: latest firmware (exact letters come from the M3 export).
- ~~iPhone model + iOS version~~ → iPhone 17 Pro Max, newest iOS; target raised to iOS 26.0.
- ~~Key setup~~ → `PUFFCO_ACCESS_KEY` secret set 2026-11-11 (fingerprint sha256:91242fa8).

### M2 — Theme system + component kit + app shell ✅ DONE (merged 2026-11-11)
- Three themes (Glassware default w/ Liquid Glass + material fallback, Soft Clay, Tagged dark-only with bundled OFL fonts), 10 themed components, custom 5-tab shell, Home per §7.2, onboarding UI (no CoreBluetooth yet), Demo mode via app-side `DemoDeviceSource` (not yet `MockPuffco`), `UITests/TerpyScreenshots` + `screenshots.yml`, `docs/THEMES.md`. Full record: `docs/handoff/M2.md`.
- Verified: screenshot run 2 (42922428757) — 49 shots inspected by the M2 session; CI app build green (42923745037). Open: Tagged at AX XXXL dial/tab fix was not re-shot; the app no longer imports TerpyKit (Demo → MockPuffco wiring is M3 work); iOS 18–25 fallback unshot (simulator is iOS 26).
- Screenshot cost ≈ 11–12 macOS min/run (×10 billed). On `main`, App/Theme/Features changes run it automatically.

### Parallel work (2026-11-10)
- M5/M6/M7 cores merged to `main` (owner-approved). M2 merged 2026-11-11.
- Next after M2: **M3** (BLE on the Proxy), **M4** (heat control), then M5/M6/M7 *integration* (adapters + UI) — sequential, each with an on-device round.

- **M8 core merged 2026-11-11** (`Care/`, `Persistence/`, `Stats/`): reminders, parts/maintenance log, fault-code decoder, device-settings models, versioned backup + migrations + restore preview, repository protocols, stats aggregation, CSV/JSON export. 297 tests on Windows. Handoff: `docs/handoff/M8-core.md`. M8 *screens* still to build.
- **M4 + M9 merged 2026-11-11.** M4: hold-to-start/stop/boost, `HeatStore` cycle events, `SessionStore` + SwiftData recording, reload/session timers, Ready/Done notifications. M9: `TerpyWidgets` extension (widgets, Heat/Session/Faceoff Live Activities, Stop/Boost intents, Control), App Group at runtime, signing-expiry countdown, ad-hoc signed extension in `ipa.yml`. 314 tests on Windows. Device steps now in `ON_DEVICE_TESTS.md`.
- **Still to wire:** M9 ⇄ M4 heat events, M7 → M9 faceoff activity + Rip Score, M7 → M4 `CycleEntity.ripScore`, M8 sessions ↔ M4 `CycleEntity` (see handoffs).
- **M6 + M7 merged 2026-11-11.** M6: Lighting Studio (color/gradient + live preview, 7 moods, brightness, lantern/stealth, looks, per-phase lighting, presets, sunset fade; large particle docs chunked by offset). M7: 1v1 lobby, roster/ladder, pre-round/countdown/live split screen/results, calibration, rating + unlocks, Ghost, Daily, own `Faceoff.store`. 332 tests on Windows; combined app compile on `main` green after renaming M9's app-side `CycleRecorder` → `BackgroundCycleLog`.
- **Wiring left for the integration pass:** M9 ⇄ M4 heat events; M7 → M9 `startFaceoff`/`noteRipScore`; M7 → M4 `CycleEntity.ripScore`; DeviceStore publishing `draw` (M7 polls `readDraw()` at 5 Hz instead); onboarding → calibration link; M8 sessions ↔ M4 `CycleEntity`.
- **M8 screens merged 2026-11-11.** Stats (charts, session detail, exports), Settings → Device (caps, charge limit, low-battery, clock sync, rename, trip, fault log, firmware, forget pairings, restore originals, sleep/power-off/sweep), Care, Notifications, Data & privacy (backup/auto-backup/restore preview/reset), Advanced (path browser, allowlisted writes, TERPY-locked raw console, diagnostics), About. 341 tests on Windows.
- **M5 → M8 wiring left:** point `AppDataStore` profile/preset/slot-set backup at M5's store; profile editor clamps to `neverExceedF`.
- **M5 integration merged 2026-11-11.** Profile library (CRUD, tags, search, undo, JSON import/export) in `Profiles.store`, presets with clamp badges, Device Slots (diff → confirm → backup → verified write → rollback offer), slot sets, restore originals, ramp editor, `RampStore` driving `RampEngine` from `HeatStore` events, slot bindings ("ramp follows the slot"), Home chip + dial edit on real profiles. Adapters `SessionSlotIO`/`SessionRampSink`/`RampCycleDriver` live in TerpyKit. 352 tests on Windows.
- **All feature milestones M0–M9 are built.** Remaining = M10: cross-module wiring (M9⇄M4 heat events, M7→M9 faceoff activity + Rip Score, M7→M4 `ripScore`, DeviceStore publishing draw, onboarding→calibration, M8 backup → M5 `ProfileArchive`, never-exceed clamp in the profile editor, Settings "reset ramp learning" row), hardening, accessibility pass, v1.0.0 IPA, then the owner's single live test.
- **2026-11-13 owner Demo report fixed:** Heat tab "Temperature ramps" (15 built-in ramp presets with intent + mini curve, tap to arm on the active slot, intensity 50–150 %; TerpyKit `BuiltInRampPresets`); pull calibration completes in Demo (gesture-in-ScrollView release bug; steps, progress, result card, retry, auto-pull); Home/edit-sheet sliders cleaned up (track alignment, 5-step grid, °C detail, dial target unit). Device steps 105–107 in `ON_DEVICE_TESTS.md`.
