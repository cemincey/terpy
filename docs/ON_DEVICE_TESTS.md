# Terpy — Live test script (v1.0.0, one session)

One pass through every device feature, in order, on your iPhone 17 Pro Max and Proxy. Each step: **do** → **expect** → *If not:* what to capture. Steps are numbered 1–104 across phases. Write pass/fail per step in the table at the end. The research questions these steps answer are listed in `docs/PROTOCOL_NOTES.md` ("Open [UNCONFIRMED] Proxy assumptions").

> **v2 R2:** the tabs are now Home · Heat · Ramp · Lights · 1v1. Settings is the **gear** at the top right of each tab (Home: next to the battery). Wherever a step says "Settings → …", use the gear. Ramps live on the **Ramp** tab, not on Heat.

## What you need
- iPhone (Bluetooth on, charged), the Proxy charged above 50 % and cold, a few dabs' worth of material, swabs.
- The IPA `Terpy-1.0.0-unsigned.ipa` (CI artifact `Terpy-unsigned-ipa-encrypted`, decrypted by `scripts/fetch-ci-artifacts.ps1`). It must come from the `Unsigned IPA` workflow so it carries the unlock key.
- Windows PC with Sideloadly, iTunes, iCloud (desktop versions) and the USB cable. See `docs/SIDELOAD.md`.
- Time: about 60–90 min for phases 0–8 and 10 (plus a 15 min sunset-fade wait in phase 5). Phase 9 runs across one day.

## Rules
- **Force-quit the official Puffco app before you start**, and again any time you open it. It holds the Bluetooth link.
- **Don't force-quit Terpy** (swipe it away) unless a step says so. Backgrounding and locking are fine.
- **Stop is always on screen while a cycle runs.** If anything heats when you didn't ask it to, tap Stop, then write down the step number. That is a fail even if everything else works.
- **On any failure:** note the step number, take a screenshot, then export both logs and send them with the screenshot:
  - Settings → Advanced → Diagnostics → **Export log** (needs "Show advanced" on; step 16 turns it on)
  - Settings → Background & Lock Screen → **Export background log**
- **Checkpoints** (between phases) ask for a diagnostics export even when everything passed. The frame list only holds recent traffic, so export at each one.

---

## Phase 0 — Sideload and launch

1. **Developer Mode.** iPhone: Settings → Privacy & Security → Developer Mode → On → Restart → **Turn On** + passcode.
   → Developer Mode is on. *If not:* the option appears after the first sideload attempt (step 2); come back here after it.
2. **Install.** If an older Terpy is on the phone, delete it first (fresh onboarding). Plug in, unlock, **Trust This Computer**. Sideloadly: drop in the IPA, type your Apple ID, open Advanced options and make sure **"Remove app extensions" is NOT ticked**, leave App Group handling on → **Start** → password/2FA.
   → Sideloadly says "Done". *If not:* screenshot Sideloadly's log.
3. **Trust.** iPhone: Settings → General → VPN & Device Management → your Apple ID → **Trust**.
   → Developer app trusted. *If not:* "Untrusted Developer" on launch means this step didn't take.
4. **Launch.** Open Terpy.
   → Welcome screen, no crash. *If not:* screenshot; note whether it closes instantly (send the Sideloadly log).

## Phase 1 — Onboarding, claim, unlock, first-connect backup (M3)

5. **Bluetooth permission.** Get started → pick a theme (all three preview live) → Bluetooth → **Continue** → Allow.
   → iOS asks once; then "Nearby devices" with "Scanning for Puffco devices…". *If not:* screenshot.
6. **Scan.** Press the Proxy's button once to wake it, hold it within 1 m.
   → Within ~10 s it appears with its name, "Puffco Proxy" and −40 to −70 dBm. No "Untested on hardware" badge, no non-Puffco devices. *If not after 30 s:* note it and send diagnostics later (scan filter question).
7. **Claim, connect, unlock.** Tap your Proxy. If iOS shows a Bluetooth **pairing request**, tap Pair and note that it appeared.
   → "Connected" within ~10 s, then "Name your device": Model "Puffco Proxy", Firmware letters + `api x.y`, "Chamber: Proxy", "Backed up 4 of 4 profile slots and N values". *If not:* "Unlock key missing" = wrong IPA (rebuild); "refused Terpy's unlock key" = stop here, send diagnostics.
8. **Name it.** Type a name (e.g. "Proxy") — don't tap Finish yet.
   → Under the name field there's **Calibrate draw sensor (optional)**. *If not:* screenshot.
9. **Calibration from onboarding (optional).** Tap **Calibrate draw sensor (optional)**.
   → A sheet opens the **Faceoff calibration screen** (same as 1v1 → Calibrate). Either calibrate now (step 55's instructions; write down resting level + span) or tap Done. The Proxy never heats. Back on the name screen, tap **Finish** → Home. *If not:* note what opened instead.
10. **Home.** Finish onboarding.
    → Home: your device name, green "Connected", battery % within a few % of the official app. *If not:* screenshot.

## Phase 2 — Live dashboard and reconnect (M3)

11. **Live values.** Watch Home for 30 s without touching the Proxy.
    → Dial shows chamber temperature (≈70–80 °F cold), phase "Idle"; profile chip = the device's active profile; the 4 quick chips = your 4 device profile names. *If not:* screenshot Home.
12. **Profile switch.** Idle: tap a different quick chip.
    → Chip highlights; the Proxy's light/profile changes to that slot within ~1 s. *If not:* note whether the device changed at all.
13. **Reconnect, out of range.** Walk away until Home says "Reconnecting…", then come back.
    → Badge counts "Reconnecting in 1s / 2s / 5s / 15s" and reconnects by itself within ~15 s of being back. No heat. *If not:* note how long it took.
14. **Reconnect, background.** Lock the phone 2 min, turn the Proxy off and on, unlock, open Terpy.
    → Connected again within a few seconds (may already be). No heat. *If not:* export both logs.
15. **Relaunch (force-quit OK here).** Swipe Terpy away, reopen.
    → Connects to the claimed Proxy automatically: no scan, no onboarding. *If not:* screenshot.
16. **Diagnostics.** Settings → Advanced → turn on **Show advanced** → Diagnostics.
    → Header: Source Device, Link Connected, Unlock key present yes, Firmware, Chamber, **Time unit (write down "learned" or "default")**, RSSI, counters; "Connection events" lists steps 7–15; "Latest frames" shows `TX`/`RX`. **Export log** → Save to Files. In the file, UNLOCK reads `<redacted 16 B>` and the SEED reply `<redacted …>`. *If not:* screenshot the header.

**Checkpoint A:** keep the step 16 export (file A).

## Phase 3 — Heat start/stop/boost, device button, notifications (M4)

Proxy cold and idle for a few minutes. Home shows Connected.

17. **Tap doesn't start.** On Home, tap **Hold to start** quickly once.
    → Nothing heats; "Press and hold for a moment to start…". *If not:* tap Stop; this is a safety fail.
18. **Hold to start.** Press and hold ~1 s.
    → Button fills over ~0.7 s, light haptic, dial goes to Preheat at once, Proxy heats within ~1 s. iOS asks once for notifications → Allow. *If not:* if Terpy shows "Didn't take" but the Proxy is heating anyway, note it (start-confirm timeout).
19. **Live telemetry.** Open the **Heat** tab.
    → Graph climbs to a dashed target line; Preheat → Ready → Active; "Elapsed m:ss · Ns left · Boosts 0" updates; "Ready" toast + haptic. Take a draw: meter rises, puff count goes up, graph shows a shaded band and a dip. *If not:* note if the draw meter never moves or sits at full.
20. **Boost.** While Active on a profile ≤ ~500 °F, tap **Boost**.
    → Target rises by the boost amount (write down the amount and the official app's boost setting for that profile), "Boosts 1". *If not:* note the numbers.
21. **Stop.** Tap **Stop**.
    → Within ~1 s Cooldown, Proxy stops. Start shows "Cooling down…". Recent cycles: new row "stopped", **Not counted** if under 20 s. *If not:* note how long the stop took.
22. **Hot interlock.** Right after, look at the start button.
    → Disabled with "Chamber is still hot (over 480 °F)…" or "Cooling down…"; unlocks by itself when cool. *If not:* screenshot.
23. **Full cycle.** Hold to start and leave it to the end, hands off.
    → Ends by itself; Recent cycles shows **Counted** with duration and peak; Home → Today → Dabs +1. *If not:* screenshot Recent cycles.
24. **Device-button cycle.** Press the Proxy's button to start. After Ready, tap **Stop** in Terpy.
    → Toast "Cycle started on the device", "Device button" badge, Stop works within ~1 s; the row has a small hand icon. *If not:* note which part was missing.
25. **Notifications in background.** Hold to start, then lock the phone right away. Let it run.
    → "Ready" notification when preheat ends; "Cycle done" at the end with duration and peak. *If not:* export both logs; look for "background state watch armed" / "failed".
26. **Timers.** Heat tab → Timers → **Reload countdown** on, 1:00. Run a short cycle and stop it.
    → Reload ring counts down from 1:00; Session timer shows elapsed and "N cycles · M counted"; a new cycle cancels the countdown. Nothing heats when it ends. *If not:* screenshot.
27. **Never starts by itself.** Leave Terpy open on Home 2 min, background it 2 min, reopen.
    → The Proxy never heats unless you held Start or pressed its button. *If not:* safety fail, send both logs.

**Checkpoint B:** Diagnostics → Export log (file B: start/stop/boost frames and state values for idle, preheat, active, fade, cooldown).

## Phase 4 — Profiles, presets, device slots, ramps (M5)

Proxy cold. Settings → Device shows "First-connect backup on file".

28. **Presets.** Home → Profiles → Presets.
    → 8 presets. Max Vapor shows **Clamped** with "Ramp: … → …"; Warm Q-tip shows "Device minimum (350 °F)" and a Care badge. *If not:* screenshot.
29. **Library basics.** Presets → Balanced → **Add to library**. Long-press it → Duplicate, Rename (type 20 characters), Favorite.
    → "Balanced 2" appears; the name is cut to ≤ 16 bytes; star shows; Favorites filter and search "bal" work. *If not:* screenshot.
30. **Delete + Undo.** Long-press a profile → Delete → **Undo** within 8 s.
    → It returns in the same place. *If not:* screenshot.
31. **Edit + ramp.** Open "Balanced 2" → **Edit ramp** (Ramp page editor), drag the last point up, the first down, add a point. **Save ramp**.
    → Points snap to 5 °F / whole seconds with a tick; nothing above 560 °F or below 350 °F; row shows **Terpy-enhanced**. *If not:* screenshot the editor.
32. **Never-exceed clamp.** Note your current never-exceed, set Settings → never-exceed to **540 °F**. Reopen "Balanced 2" and try to drag temperature and ramp points higher.
    → Nothing goes above 540 °F (warn limit drops to ≤ 540 too). Set never-exceed back afterwards. *If not:* note the highest value it accepted.
33. **Write to a slot.** Profiles → Device slots → drag "Balanced 2" onto **slot 4** → review → **Write N changes**.
    → Review lists old → new; "Written and verified." + buzz; slot 4 card shows "From your library: Balanced 2"; the Proxy's slot 4 has the new name/temp. *If not:* screenshot the review (mismatch / rollback offer).
34. **Write interlock.** Start a cycle, open Device slots → Write to slot.
    → "A cycle is running. Stop it first." and the button is disabled. Tap Stop. *If not:* safety fail.
35. **Ramp follows the slot.** Select slot 4 on the device, start with the **device button**. Watch the Ramp tab.
    → Status shows "Running"; after Ready the setpoint follows your curve and the marker moves along it (write down the status text shown). At the end: "Last: Balanced 2 — Finished with the cycle". Terpy never starts heat. *If not:* note whether the curve ran early by about the preheat length.
36. **Stop ramp.** Start slot 4 from Terpy (hold) → after Ready tap **Stop ramp**.
    → Cycle keeps running at the device's own target; card says "Stopped by you". *If not:* screenshot.
37. **Ramp interrupted.** Start slot 4, after Ready turn the phone's Bluetooth off (Control Center) for 30 s, then on.
    → Device finishes its base cycle; after reconnect the Ramp page shows ⚠ "Ramp interrupted (link lost)". *If not:* export diagnostics.
38. **Home quick edit.** Home → long-press the dial → move temp/time → **Review and save to slot N** → write.
    → Review shows only temp/time; Home chip shows the new values. *If not:* note whether the review sheet appeared at all.
39. **Slot set.** Profiles → Slot sets → New → assign two slots → Save → **Write set**.
    → One review with both slots; one write; both verified. *If not:* screenshot.
40. **Reset ramp learning.** Ramp tab → Slot bindings → **Reset ramp learning** → confirm.
    → Confirms ramp memory is cleared; profiles and device slots are unchanged. *If not:* note if the button is missing.
41. **Export / import.** Profiles → ⊕ → Export library → Files. Delete one profile; ⊕ → Import JSON… → the file.
    → "Imported N profiles · …"; name clashes get a "2" suffix; nothing overwritten. *If not:* screenshot.
42. **Restore originals.** Device slots → **Review restore…** → Write.
    → Diff shows your changes going back; afterwards all 4 slots match the first-connect backup. *If not:* screenshot; note any "Not restored" fields.

**Checkpoint C:** export diagnostics (file C: slot write/verify, "governor …" and "ramp interrupted" lines).

## Phase 5 — Lighting (M6)

Open the **Lights** tab.

43. **Status.** → Card shows the device name, "Proxy lighting", lantern/stealth badges match the device. *If not:* screenshot.
44. **Lantern.** Pick Ember, Lantern on, then off.
    → Lights in the Ember gradient within ~1 s, "Lantern on · verified on device"; then dark. *If not:* note whether the toggle shows the wrong state at connect.
45. **Brightness.** Lantern on, Brightness 30 %, then 100 %.
    → LEDs dim and brighten; "Brightness 30% · verified on device". *If not:* note mismatch text.
46. **Stealth exclusion.** Lantern on → Stealth on; then Lantern on again.
    → Stealth turns the lantern off (toggle flips); lantern on turns stealth off. *If not:* screenshot.
47. **Live preview.** Live preview on, lantern off, idle: tap palette colors.
    → The device shows each color ~0.3 s after each tap. *If not:* note if nothing shows (CBOR vs RGBT).
48. **Gradient moods + looks.** Mood → Disco, Fade, Spin, Slide, Split with Aurora → **Show on lantern**; Tempo 0 → 100 % and re-show; then 3–4 looks.
    → Each animates on the device by itself; tempo speeds it up; colors match the strips. *If not:* note which mood.
49. **Particle moods (chunked).** Lava, then Confetti, Density min and max → Show on lantern.
    → Device animates, no error. *If not:* note which mood and the error text ("too big…" or an errno).
50. **Per-phase lighting.** Heat phases → "Change with the heat phase" on; Preheat = red still, Ready = green, Active = Disco, Cooldown = violet (**Use studio** each). Start a cycle from Home.
    → Light changes at each phase; Stop responds as fast as without lighting. *If not:* note whether colors show with the lantern off.
51. **Profile color.** Idle, still color → **Use as <profile> color**.
    → "Profile N color saved · verified on device"; the device shows it for that profile; disabled during a cycle. *If not:* screenshot.
52. **Presets.** Save current as "Test", change everything, tap "Test".
    → Colors, brightness and phase set come back. Leave "Test" saved (checked again at step 80). *If not:* screenshot.
53. **Sunset fade (15 min, keep Terpy open).** Lantern on at 100 %, 15 min, Start.
    → "now N%" steps down every 30 s; after 15 min the lantern is off. Then start again and move Brightness: "Sunset fade cancelled". Start again and switch the Proxy off: "stopped: the device disconnected". *If not:* note the time it stopped.

**Checkpoint D:** export diagnostics (file D: lighting frames, particle chunks).

## Phase 6 — 1v1 Faceoffs (M7)

54. **Disclaimer.** Open 1v1.
    → Parody disclaimer once → **Got it**. *If not:* screenshot.
55. **Calibrate.** 1v1 → Calibrate draw sensor → Start. No draw for 4 s, then three normal pulls, device idle (no heat). Skip if done at step 9 and you have the numbers.
    → "Calibrated" with resting level + span. **Write down both numbers.** The device never heated. *If not:* note whether the meter moved at all.
56. **Roster.** Quick Faceoff.
    → Tier 1 (Martha Stewart, Seth Rogen) open; Tier 2+ locked "Beat every Tier 1 bot"; Final Boss locked; a bot card shows stats, signature, preferred preset. *If not:* screenshot.
57. **Round 1 (Your Rules).** Seth Rogen → Start → **Ready** → 3-2-1 (three haptic taps + buzz). On "Start the heat" wait 10 s, then press the **device button**. Take 2–3 steady pulls and one hard pull over 1 s.
    → No heat during the 10 s wait; live screen shows Preheating → "Window open" with a tap; bot meter starts; hard pull buzzes "too hard". *If not:* if the window never opens, note "preheat cap" (state mapping).
58. **Faceoff Live Activity.** On the round-result screen, lock the phone.
    → Lock Screen shows the Faceoff activity: round 1 of 3, both scores, status, the bot's line, last Rip Score. Unlock. *If not:* export the background log ("live activity: faceoff refused").
59. **Rounds 2–3.** **Next round** → start heat with the live screen's **Start heat**. In round 3 (if any) tap **Stop** mid-cycle, then **End round**.
    → Breakdown, bot line, scores each round; Stop works; match result shows rating change (rated only if each round ran ≥ 20 s and reached 450 °F), rank, Rematch/Done. Activity ends ~2 min later. *If not:* screenshot the result.
60. **Rip Score wiring.** Stats → open a cycle from that match. Then add Terpy's **medium** Home Screen widget and **rectangular** Lock Screen widget.
    → Session detail shows that cycle's Rip Score; the widgets show it (medium: last session + Rip Score + rank; rectangular: last Rip Score) within ~1 min. *If not:* screenshot both.
61. **Bot's Rules.** Quick vs Martha Stewart → Bot's Rules → **Load Flavor on profile N…** → confirm shows your profile → Flavor 455 °F / 50 s → Load. Play one round, quit, lobby → **Restore**.
    → Slot temp changes on the device; Restore puts the old temp/time back. *If not:* note if only temperature changed (time unit unknown).
62. **Steady Hand and Precision.** One round each.
    → Result note shows the mode score. *If not:* screenshot.
63. **Daily.** Lobby row names today's bot; play it.
    → Plays; same bot/rules after a relaunch today (checked at step 80). *If not:* screenshot.
64. **Ghost.** After a counted best-of-3, race the Ghost.
    → Unlocked; race is unrated. *If not:* note whether any best-of-3 counted.
65. **Trophies and names.** Trophy shelf; Roster names → rename a bot, toggle parody aliases.
    → Beaten bots on the shelf; names change in roster and pre-round card. *If not:* screenshot.
66. **Disconnect mid-round.** Start a round, switch the Proxy off.
    → "Waiting for the device…", then after ~15 s the round resolves with what was captured. No crash. *If not:* export diagnostics.

**Checkpoint E:** export diagnostics (file E). Send the calibration numbers and one round breakdown screenshot.

## Phase 7 — Stats, Settings, Care, Advanced, Backup/Restore (M8)

67. **Settings.** Open every row.
    → Each navigates back and forth without errors. *If not:* note the row.
68. **Stats.** Counts vs Home's Today; 7/30/90/365; tap a session; odometer; export each CSV/JSON to Files.
    → Counts match; charts render; curve shows draws/boosts; odometer shows device lifetime dabs next to Terpy's count; files open. *If not:* screenshot.
69. **Device settings.** List the rows shown. Charge limit 80 → 90 → back; low-battery warning; stealth on/off.
    → Each shows a green "saved"; stealth shows on the LEDs in a cycle. *If not:* send the row list (missing rows = failed reads, e.g. the "AV"-gated light setting).
70. **Clock and faults.** Sync now; open the fault log.
    → Drift "In sync"; fault entries with sensible dates. *If not:* screenshot the log (one entry or garbage = cursor protocol needed).
71. **Rename.** Rename to a 16-byte name, reconnect; then an emoji name.
    → Name persists; the "saved as" preview shows how the emoji is stored. *If not:* note "didn't keep the new value" (padding).
72. **Trip reset.** → Trip 0; lifetime unchanged. *If not:* screenshot.
73. **Warn cap.** Warn 520 °F; start a 510 °F profile; tap Boost. Then a profile ≥ ~552 °F with warn 560.
    → Boost refuses with the reason in both cases. Set warn back to 560 °F. *If not:* safety fail.
74. **Power.** Battery LED sweep, Sleep, Power off (each needs a confirm).
    → Lights show battery; device sleeps (wake with the button, Terpy reconnects); device turns off. *If not:* note which.
75. **Restore original profiles.** Open the official app, change one slot's temp, **force-quit it**. Terpy: Device settings → Restore original profiles.
    → Slots return; diagnostics lists a `before-restore-*.json` backup. *If not:* note any "Not restored" fields.
76. **Care.** Reminder 2 dabs / 1 day; run 2 cycles; "I cleaned it". Add a chamber part, log Cleaned/Replaced.
    → Ring due after 2 cycles, resets on "I cleaned it"; log entries appear; battery chart fills after ~1 h connected. *If not:* screenshot.
77. **Warm Q-tip.** Begin → start a low cycle yourself (device button).
    → "Swab now" + haptic after it ends; Done swabbing logs it. Terpy never started heat. *If not:* safety fail if it heated.
78. **Notifications.** Ready off, Cycle done on; background Terpy; run a cycle.
    → Only "Cycle done" arrives. Daily challenge on → pending for 10:00. *If not:* note what arrived.
79. **Advanced.** Path browser: read `/p/bat/soc`, watch it; write stealth `01` then `00`. Unsafe writes → type TERPY → console: readShort `/p/sys/fw/ver`; try writeShort `/p/app/mc`. Scroll the full path list.
    → Reads/writes work; `/p/app/mc` write is refused; **no `/p/app/facr`, `/p/htr/tun/…` or `/p/htn/…` path appears anywhere** and no mode 10 is offered. *If not:* safety fail, screenshot.
80. **Relaunch persistence (force-quit OK here).** Swipe Terpy away, reopen.
    → Heat history, profile library, lighting preset "Test", 1v1 rating/record/trophies/renames/calibration date and today's Daily all still there; the disclaimer doesn't return; Unsafe writes is off. Delete preset "Test". *If not:* list what was lost.
81. **Demo sweep.** Settings → Demo mode on. Home; Heat (hold to start, Demo **Device button**, **Take a draw**); Profiles (write slot 4); Lights (any control); 1v1 (one round with Start heat + Hold to draw). Demo off.
    → Demo badge; 3 sample cycles; everything reports success against the virtual Proxy; the real Proxy never changes. Demo off → real history back, reconnects. *If not:* note the screen.
82. **Back up.** Data & privacy → **Back up now** → Files.
    → A backup file saved. *If not:* screenshot.
83. **Reinstall.** Delete Terpy. Repeat steps 2–3 (Sideloadly), open Terpy, claim the Proxy again (steps 5–10, skip calibration).
    → Onboarding and claim work again. *If not:* note the step.
84. **Restore.** Data & privacy → Choose a backup file → preview → **Replace**. Open the Profiles tab right away; then force-quit and reopen once.
    → Sessions, care log, caps, notification choices back; **Profiles tab shows the library profiles, presets and slot sets without a restart**; after the restart 1v1 rating/trophies and lighting presets are back; Device settings offers Restore original profiles. *If not:* list what's missing.

**Checkpoint F:** export diagnostics (file F).

## Phase 8 — Background, Live Activities, widgets, Shortcuts, Control (M9)

85. **Background settings.** Settings → Background & Lock Screen. Turn **Show Proxy on Lock Screen** off for now.
    → "Signing: Expires in 6–7 days (date)"; "Widgets: Sharing data". *If not:* "App Group missing" = Sideloadly stripped or renamed the group; screenshot Sideloadly options.
86. **Heat Live Activity from the app.** Home → hold to start → swipe up to the Home Screen.
    → A Heat Cycle activity is in the Dynamic Island within ~2 s of Start. Long-press it → **Stop**: heater stops within ~2 s. *If not:* export the background log.
87. **Heat Live Activity from the device button.** Terpy open in the foreground, press the device button; then go to the Lock Screen and let it finish.
    → Activity appears too; it dismisses ~90 s after the cycle ends. *If not:* export the background log.
88. **Session activity.** Turn **Show Proxy on Lock Screen** on.
    → Lock Screen and Dynamic Island show "Idle · NN% battery". *If not:* check iOS Settings → Terpy → Live Activities is on; screenshot.
89. **Widgets.** Add the small Home Screen widget and the circular Lock Screen widget (re-add medium/rectangular if the reinstall removed them).
    → Battery and status within ~1 min. *If not:* screenshot (placeholder = no snapshot/App Group).
90. **Locked device-button cycle.** Lock the phone, Terpy in the background. Press the device button; watch the Lock Screen for the whole cycle.
    → Session activity goes Preheating → Ready/Heating; temperature and ring move; countdown ticks; it keeps updating to the end. *If not:* note the minute it froze; export the background log.
91. **Stop from the Dynamic Island.** Start another device-button cycle, unlock to the Home Screen, long-press the Dynamic Island → **Stop**.
    → Heater stops within ~2 s; activity shows Cooling down/Idle. *If not:* export the background log.
92. **Boost from the activity.** Start from Terpy, go to the Home Screen, tap **Boost** in the activity once (after Ready).
    → "Boost ×1"; target rises. Stop the cycle. *If not:* export the background log.
93. **Widgets after cycles.** Look at the medium widget; Settings → "Cycles logged".
    → "Last session" shows profile, peak °F, duration; Cycles logged went up. *If not:* screenshot.
94. **Control Center Preheat.** Add "Preheat in Terpy" to Control Center; tap it.
    → Terpy opens with "Start heat?". **Cancel** → nothing heats (wait 10 s). Repeat → **Start** → heat starts. Stop it. *If not:* safety fail if it heated before the tap.
95. **Siri / Shortcuts.** "Puffco battery in Terpy"; start a cycle and say "Stop heat in Terpy"; run the Preheat shortcut.
    → Battery % answered; Stop stops the cycle; Preheat opens Terpy and asks to confirm, heat only after the tap. *If not:* note the phrase.
96. **Shortcut list and the two new intents.** Open the Shortcuts app → Terpy's actions. Offered: **Stop heat**, **Puffco battery**, **Preheat in Terpy**, **Start a flavor in Terpy** (Slot 1–4) and **Start a faceoff in Terpy**. Run **Start a flavor** with Slot 3: Terpy opens, the "Start heat?" sheet shows slot 3's profile selected. **Cancel** → wait 10 s: nothing heats (safety fail if it does). Run it again → **Start heat** → heat starts; Stop it. Say "Start slot 2 in Terpy" once. Run **Start a faceoff**: Terpy opens on the 1v1 tab and **nothing heats**. Cold-launch check: force-quit Terpy, run Start a flavor again: the sheet still appears and shows the chosen slot once connected. *If not:* screenshot the sheet and note the phrase / whether Terpy was already running.
97. **Logs.** Export the background log and diagnostics.
    → Background log shows background launch/wake lines, `cycle started (deviceButton, background)`, `cycle ended … logged`, and whether a background Live Activity start was refused. *If not:* send it anyway.

## Phase 9 — Battery over a day

98. **Morning.** Charge the phone, leave Terpy in the background (not force-quit), Session activity on. Write down time, iPhone %, Proxy %.
    → (Record only.)
99. **Evening.** Use the Proxy normally during the day. In the evening write down time, iPhone %, Proxy %, and Terpy's share in iPhone Settings → Battery.
    → Terpy is not near the top of the battery list; all the day's cycles are in Recent cycles. *If not:* export the background log (frequent wake-ups point to WATCH pushing every period).

## Phase 10 — Accessibility spot-check

100. **VoiceOver dial.** Turn VoiceOver on. On Home, focus the dial; swipe up, then down.
     → Each swipe changes the target by 5 °F and reads the new value; nothing heats. Turn VoiceOver off. *If not:* note what it read.
101. **Largest Dynamic Type.** Settings → Accessibility → Display & Text Size → Larger Text → largest. Check Home and Stats.
     → No clipped or overlapping text; everything reachable by scrolling. Reset the size. *If not:* screenshot.
102. **Reduce Motion.** Settings → Accessibility → Motion → Reduce Motion on. Use Home, run a 1v1 countdown.
     → Animations become fades or stop; everything still works. Turn it off. *If not:* screenshot.

## Phase 11 — Owner-report fixes (2026-11-13: ramp presets, calibration, Home sliders)

105. **Ramp presets.** Ramp tab → Presets. Every row shows a name, a one-line intent and a mini curve. Tap **Rise**: the row gets a check and "Armed: Rise"; the Status card now says the next cycle on this slot runs it, and a note under the presets says what was armed (and Undo). **No heat starts.** Drag Intensity to 50 % and back to 150 %: the mini curves flatten / deepen, and the armed ramp follows. Hold-to-start a cycle: the ramp runs (status "Running"). While running, the ramp rows are greyed out ("Stop the cycle to change the ramp"). Stop. Tap **Remove ramp** in Status: the ramp is gone, the slot itself is unchanged. Repeat once with a §7.4 curve (e.g. **Session step**).
106. **Pull calibration.** 1v1 → Calibrate (or Onboarding step 4). Start: step 1 "Rest" counts down 4 s with the progress bar filling to a quarter. Step 2: take three normal pulls (Demo: hold "Hold to draw" ~1.5 s, let go fully, three times — or tap **Do the pulls for me (Demo)**). The counter goes 0/3 → 3/3 and the result card shows **Resting level**, **Span** and **Pulls 3**. Then tap Start, hold the demo button for > 10 s: it fails with "A pull never ended…" and a **Try again** button. On the real Proxy: note the resting level and span you got.
107. **Home temperature sliders.** Home → long-press the dial → Edit sheet. Temperature and Time sliders: value text sits right-aligned on one line, thumb is never clipped at either end, the fill lines up with the track, range ends show under each track. Every drag step is 5 °F / 5 s. Switch Settings → Units to °C: the value reads in °C with "… °F on the device" under it, and the dial reads "Target NNN °C". Check all three themes (Glassware, Soft Clay, Tagged) and one accessibility text size (title and value stack instead of overlapping). With no device connected the dial shows "--" instead of 0°.
108. **Start-flavor sheet follows the slot.** With the Proxy connected and idle, run **Start a flavor** for a slot other than the active one. The sheet's text names that slot's profile and temperature within ~2 s of connecting (the chip row highlights it). Start a cycle from Home, then run the shortcut: the sheet opens but the slot does **not** change mid-cycle and Start is disabled until the cycle ends.
109. **Home dial rings.** Idle: the thick ring is empty (a tiny dot at most) and the thin outer ring is all grey with a small grey dot at the 1 o'clock-ish quarter mark. Both rings start and stop on the same two angles (lower left, lower right). Start a cycle: the thick heat ring grows smoothly with the temperature and a glowing head at its end pulses; the thin ring fills through Preheat (first quarter), the dot lights at Ready, then it fills with time through Active; in Cooldown it is full and dim while the thick ring shrinks as the heater cools. Boost / Stop: no jumps. Turn Reduce Motion on: the head stops pulsing but the rings still move. Check all three themes.

## Phase 12 — v1.0.1 stability (N1, 2026-11-18)

110. **Draw meter on the Heat tab.** Start a cycle; once Ready, take three normal pulls.
     → The meter moves with each pull and the puff count rises. If the sensor gives nothing for 2 s it shows **No draw reading** (icon + text), never a frozen empty bar. *If not:* screenshot + step 111.
111. **Sensor check.** Settings → Advanced → Diagnostics → Sensor check. Take a pull with the device idle, then during a cycle.
     → Raw hex and Decoded change during the pull; Format shows `float32` or `int32 ÷ 4096`; updates / s > 0; the normalizer level rises. Screenshot during a pull (this settles Q6 and §2.1 A vs B).
112. **Sensor check → Watch led/dif.** Turn it on, take a pull, turn it off.
     → Pushes count up and decode, or the screen says the device refused. Screenshot either way.
113. **Rip Meter.** 1v1 → one Quick round.
     → The Rip Meter moves with your pull, or says **No draw reading**. The result's unlock rows show plain text (no `persona.` slugs, no hex).
114. **Bluetooth off mid-link.** Connected and idle: Control Center → Bluetooth off.
     → Home shows the Bluetooth problem at once (S8); Bluetooth on → reconnects by itself.
115. **Reconnect ×5.** Settings → Device → Reconnect, five times in a row, waiting for Connected each time. Then Start and Stop one cycle.
     → Each reconnect reaches Connected; Start and Stop answer straight away; no "Start refused" while heating; Diagnostics shows no burst of timeouts (S1/S2).
116. **Drop during unlock.** Tap Reconnect and immediately walk out of range (or cover the device) for ~15 s, then come back.
     → Terpy keeps retrying and reconnects; it never says "legacy firmware" (S3).
117. **Mid-cycle reconnect = one record.** Start a cycle, then force a drop (walk away until Reconnecting) and come back while it still heats.
     → The cycle carries on; Stats shows **one** record for it (B6). Stop it.
118. **Stop while reconnecting.** During step 117's countdown, tap Stop.
     → Banner "Reconnecting — Stop is queued"; when the link returns the device stops (S6). If it was already stopped, nothing happens.
119. **Select then Start.** Tap another quick preset and hold Start at once. Also: Shortcuts → "Start a flavor in Terpy" (slot 2) → confirm.
     → The device heats the slot you picked; the confirmation says "Switching…" and holds Start until the switch lands (S5).
120. **Failed Stop stays one cycle.** Hard to force: if a Stop ever shows "Stop didn't reach the device", press the device button. Stats should show one cycle, and no ramp re-starts on it (S4).
121. **Care reminder once.** With a cleaning due (Care → set the rule to 1 dab, run one counted cycle), background and reopen Terpy three times.
     → One "Time to clean" notification, not one per open (B2). Log a clean: no more. Remove a tracked part with a pending reminder: its notification never arrives (B3).
122. **Restore originals interlock.** Right after connecting (before the first temperature shows), Settings → Device → Restore original profiles.
     → Refused with "chamber temperature unknown" until a reading arrives; after it, the restore runs and Terpy stays connected (no reconnect) (S7/S2).
123. **Bot's Rules on two slots.** Load Bot's Rules on slot 1, switch to slot 2, load again, then restore each.
     → Each slot gets its own original values back (B1).
124. **Backup round-trip.** Data & privacy → Back up now; Restore from that file.
     → Faceoff rating and trophies match before/after without a restart; the next match doesn't revert them (B9). Restore originals afterwards still writes complete colours (B10).
125. **Kill mid-cycle.** Start a cycle with a Heat Live Activity showing; swipe Terpy away; wait for the cycle to end on the device; reopen Terpy.
     → The Lock Screen activity is gone within ~45 s of reopening (B11). Same for a kill mid-faceoff (ended at launch).
126. **Demo cycles stay out of widgets.** Turn Demo on, run a Demo cycle, turn Demo off.
     → The Home Screen widget's Today and Last session show only real cycles (B12).
127. **Haptics Off.** Settings → Units & feel → Haptics Off; tap tabs, chips, the dial, Lights colours, a ramp keyframe, a care task.
     → No vibration anywhere (U3).
128. **Home entries.** Tap the Stats strip → real Stats. With a cleaning or part due, a **Care** row shows on Home and opens Care (U1/U4). The strip labels read "Dabs today", "Best Rip Score", "Faceoffs W–L" (U2).
129. **Lights disconnected.** Forget nothing; just let the device sleep until Terpy shows not connected, open Lights.
     → Retry now / Use Demo mode buttons are there; after a failed write, "Try again" clears the error (U5).

## Phase 13 — v1.4.0 (N2–N5: themes, moments, progression, The House), 2026-11-19

Run these in **Demo mode** first (everything works without the device), then the device-only ones (133, 146) on the Proxy.

130. **Themes: Sage.** Settings → Theme → Sage. Moss backdrop with faint dark leaf shadows swaying slowly (still with Reduce Motion); serif titles; dark-only note under Appearance; pale-green capsule primary buttons. Start a Demo cycle: a few leaf specks drift above the dial; heat ring runs mint → yellow → orange → red.
131. **Themes: Grandaddy Purp.** Violet void drifts slowly; glass cards have a violet tint and a bright top-left bevel; selected tab, chips, toggles that are on and the slider thumb glow. While a cycle runs the dial glow breathes and Stop stays fully visible. Increase Contrast halves the glow. A pressed primary button sinks ~2 pt.
132. **Themes: Reduce Transparency + large text.** Reduce Transparency on in Sage and Purp: solid surfaces, flat backdrop, Purp keeps its bevel. Largest Dynamic Type: the five theme tiles and the Theme card wrap without clipping.
133. **Alternate icons.** Settings → Theme → Match icon to theme on: iOS asks once; the icon becomes the theme's (Sage leaf, Purp drop; others keep the T). Settings → App icon: once unlocked (Demo: Collection → Open everything), pick Kief / Gold Leaf / Resin Drop / Lungs of Steel; a theme change no longer overrides it until 'Follow the theme again'. *This settles open question 3: alternate icons on a free-signed sideload.*
134. **Widgets / Live Activities follow the theme.** In Sage and Purp the widget and the Live Activity backgrounds follow the theme and text stays readable; Glassware looks as before.
135. **Moments: Ready + recap.** Demo cycle: at temperature the ring flashes, the head pulses once, the Ready chime plays; the temperature stays visible. When the cycle ends a recap card (time at temperature, peak, pulls, steadiness) shows under the controls; one tap or 8 s closes it.
136. **Moments: faceoff.** Round result: your score counts up while five bars fill, then the bot's, then the winner stamp (~3 s, tap to skip). A win plays the theme's burst (match > round). Rank-up takeover with one Continue; Trophy earned card on a first win over a bot; new-tier callout's See roster opens the roster with Stop at the top. Reduce Motion: fades only.
137. **Sound and haptics.** Units & feel → Sound effects off: silent. On: countdown ticks, score ticks, round win/loss, match win. Silent switch on: nothing plays; your music keeps playing. Haptics Full: Ready, score ticks, win, rank up feel distinct; Subtle as before; Off silent.
138. **Today card.** Home shows counted sessions today, the Daily Challenge state and streak, and a Next up line (due care item or next quest); tapping opens Stats.
139. **Progression.** 1v1 lobby: level card (level, title, XP bar, 'Matches that still pay XP today: n of 3'), streak + freezes card, Sticker book and Weekly quests. Play a Daily: Rewards section on the result; the lobby Daily row says Done; a replay pays nothing. A 4th match in a day shows the plain daily-limit line and pays no match XP or Terps.
140. **Stickers and quests.** Sticker book: hidden stickers are dashed silhouettes; emblems follow the theme. Quests: three with 'n of m' progress, the week label, no countdown. Cycle through all five themes: the 'every theme tried' sticker arrives.
141. **Collection.** Settings → Appearance → Collection (Demo: Open everything). Use an accent colour (e.g. #1F6F8B) on each theme: text and buttons stay readable. Each dial skin: same arc extent and numbers. Win-effect previews; Reduce Motion shows a still frame. Lights → Unlocked: a persona look changes the studio colours; nothing is written while heating.
142. **The House: wallet.** 1v1 → The House: 'Play money. No cash value.' shown once; balance 200, earn card, free daily pull and weekly spin, the three games, stats, ledger (last 50), Odds for every game with pity counters.
143. **Capsule and wheel.** Free pull, then a 100 pull: the capsule cracks in the rarity colour, VoiceOver says the rarity; Use now equips, Later keeps it. A duplicate converts to Terps. Kill the app mid-animation and relaunch: the same result shows, no new charge. Weekly wheel: the pointer lands on the booked segment; then 'This week's spin is used.'
144. **Slots and scratch-offs.** Slots at 5/10/25: reels stop left to right with a sound and haptic each; the result matches the middle row; the balance counts up after the last reel; hold-to-spin works, there is no auto-spin. Scratch-off: scratch with a finger, and 'Reveal all' on another card; winning cells get a ring and check; the prize matches the Odds table.
145. **Wagers.** Demo Quick vs a bot: on the pre-round card pick 50 ('Stake 50 → win pays N'), add a Clean-sheet prop, place it. Win: settlement line and a quiet 'Rematch, double or nothing (N)' option. Keep it close on, or a Ghost race: no wager card. More than 3 wagered matches in a day is refused.
146. **Wager edge cases.** Real device, wagered match: walk out of range mid-round past the 15 s grace: the match ends with a 'Match ended' note and the stake comes back. Swipe-kill the app mid-match and reopen: the stake is forfeited (quitting by choice).
147. **House switch.** Settings → 1v1 → The House off: the House rows on 1v1 and Home, the wager card and double-or-nothing all disappear; XP, stickers and level cosmetics still work.
148. **Care pay rule.** Log a clean while the reminder is due: it pays once. A second clean within 7 days pays nothing. The Warm Q-tip routine pays nothing.
149. **Demo isolation and backup.** Demo on, play a match, Demo off: real XP and balance unchanged. Back up now: the file says schemaVersion 3 with progression and economy sections; Reset (type RESET) then Restore: level, balance and owned cosmetics return without a restart.
150. **Accessibility pass (v1.4).** VoiceOver on the lobby, Quests, Sticker book, Collection, House and result screens: labels read as one element; slot results and capsule rarity are spoken. Dynamic Type AX3–AX5: data rows stack, nothing clipped. Stop appears on House screens while a cycle runs.

## Phase 14 — v2 R1: flow, feel and UI fixes (steps 160–176)

Run after sideloading the R1 build. Nothing here starts heat; where a step needs a cycle, use an empty chamber or a cleaning swab.

160. **Stop from every tab.** Start a cycle (hold Start on Home). Visit Heat, Lights, 1v1, Settings and a pushed screen (Care, Stats).
     → A strip with the phase, temperature, time left and **Stop** sits above the tab bar on every tab and shrinks away when the cycle ends. Stop on the strip stops heat within ~2 s. *If not:* screenshot, note the tab.
161. **Errors and toasts everywhere.** Start a cycle, then turn the Proxy off with its button or walk out of range. On Lights, then on Settings, watch for the toast or banner.
     → The emergency-stop / refusal message shows above the tab bar or at the top on whichever tab you are on, and the banner has a working Dismiss. *If not:* which tab.
162. **Touch feedback.** Haptics on Subtle: tap Stop, Boost, a Quick preset chip, a card link (Profiles, Today), a theme tile. Then set Haptics to Off.
     → Each tap ticks at touch-down (Stop firmer). Off is silent everywhere, including these. *If not:* which control.
163. **Home honesty.** Start a cycle: the preset chips grey out with "Stop the cycle to switch presets." Turn Demo off with no device: chips grey out with "Connect your device…".
     → No chip looks live but does nothing. The dial's up/down VoiceOver adjust only appears in Demo; "Edit <profile>" under the dial opens the editor on a real device.
164. **Spacing sweep.** Home, Heat, Lights, 1v1, Settings, Care, Stats in your favourite theme.
     → Headers, section labels and cards share one left edge; gaps feel even; nothing clipped. Send a screenshot of anything that looks off (screen + what).
165. **1v1 live round.** Start a Bot match. In the live round, with Dynamic Type at AX3 if you can.
     → The round scrolls; the controls are pinned at the bottom; Start is hold-to-start; Stop is one tap; End round and Quit are away from Stop. Quit asks first and says the device may still be heating and a stake is forfeited. Countdown "Back" returns to the pre-round card.
166. **Wager on Ready.** House → pick a stake, then tap the main Ready button without placing it.
     → Terpy asks to place the wager, start without one, or cancel. Double-or-nothing and scratch failures show a note, not silence.
167. **Preheat confirmation.** Use the Preheat Shortcut or control.
     → The card shows why Start is blocked (cooldown, hot chamber, low battery) before you tap, Cancel is large, VoiceOver treats it as modal, and confirming switches to Heat. Heat starts only after your tap on Start heat.
168. **Settings guards.** While a cycle runs, open Settings.
     → Sleep, Power off, Restore, Show onboarding again and Claim a device are disabled with a reason. Forget this device and Show onboarding again ask first.
169. **Slot write sheet.** Write a profile to a slot.
     → The close button is disabled while it writes; the write button stays at the bottom; the sheet opens tall. A failed write still offers "Restore previous values".
170. **Results beside the control.** Data & privacy (Back up now), Collection (use an item), App icon, Lights (apply a look), Care (log a clean, remove a part, Undo).
     → The result note appears next to the control you tapped, with "Working…" on the button while it waits. Undo restores the removed part or log entry.
171. **Empty and offline states have buttons.** Disconnect (or Demo off): Heat, Stats, Presets, the 1v1 lobby, Quests.
     → Each says what is wrong and offers Connect, Try Demo or Retry.
172. **Onboarding exit.** Settings → Claim a device, then Cancel. On the scan step with Bluetooth off.
     → Cancel returns to the app and keeps your claimed device. The scan error has Retry and Open Settings; Demo is the quiet button.
173. **Tab re-tap.** Open a pushed screen (Profiles), tap its tab again.
     → It returns to the tab's root. Home no longer has a duplicate profile chip.
174. **Live Activity and widgets.** Start a cycle and lock the phone.
     → Stop is the big control, Boost smaller, both readable; temperature follows your °F/°C setting; a widget that has not updated for 2 minutes says "Last seen …" instead of "Heating". Demo is marked on all widget sizes.
175. **Accessibility (R1).** VoiceOver on Home, the strip, the score reveal and a Care screen; Dynamic Type AX3–AX5 on Heat, Care and Settings.
     → The strip reads "Heat cycle, <phase>, <temperature>, seconds left" with a Stop button. Steppers are 44 pt and adjustable. Segmented controls announce their group. Sheets scroll. Nothing clipped.
176. **Score reveal text.** Finish a 1v1 round with VoiceOver on.
     → Both sides' component values are spoken; the rank-up announcement plays once.

## Phase 15 — v2 R2: Heat and Ramp are two pages (steps 180–189)

Nothing here starts heat. Use Demo mode for anything you don't want on the real Proxy.

180. **Tabs and gear.** Look at the tab bar and the top of each tab.
     → Home · Heat · Ramp · Lights · 1v1. A gear sits top right on every tab (on Home, next to the battery). Tapping it opens Settings inside that tab with a back button; the cycle strip stays visible during a cycle. Re-tapping the tab returns to its root and leaves Settings.
181. **Heat has no ramp setup.** Open Heat.
     → Live status, graph, Start/Stop/Boost, timers, preset and Edit slot, recent cycles. No ramp card and no ramp list. With a ramp armed, one line "Ramp armed: <name> ›" opens the Ramp tab.
182. **Ramp page.** Open Ramp.
     → Status (slot, toggle, what is armed or "No ramp. This slot holds one temperature."), Curve (when a ramp exists), Presets, My ramps, Slot bindings with Reset ramp learning.
183. **Arm says what it did.** Arm a preset on a slot whose profile has a custom ramp.
     → A note says it replaced that ramp, with **Undo**; Undo restores the old ramp. Arming on a slot with no library profile says Terpy added one. No heat starts, nothing is written to the device.
184. **Curve and editor.** Tap the curve.
     → The editor opens (drag points, add/remove, snap 5 °F / 1 s). Save ramp: "Saved." The armed badge no longer names a preset you changed by hand. Back with unsaved edits asks first.
185. **My ramps.** New custom ramp; then Duplicate, Rename and Remove ramp from a row's menu.
     → New opens the editor on a profile mirroring the slot. Remove shows Undo and restores the curve.
186. **Slot bindings.** Choose a ramp for a different slot; then "No ramp".
     → The row says "Follows <name>" / "No ramp"; nothing is written to the device; choices are greyed with a reason while a cycle runs.
187. **Live marker.** Start a cycle (hold) on a slot with a ramp; open the Ramp tab after Ready.
     → Status "Running", the setpoint matches the device, "Next: <temp> at <s> s", and the marker moves along the curve. Note whether the marker leads or lags the real target (it is approximate). Stop ramp: the cycle keeps running.
188. **Home and Profiles.** Home with a ramp armed; the profile editor.
     → Home shows one line "Ramp armed: <name> ›". The profile editor has no inline curve: "Edit ramp" opens the same editor and a saved ramp is kept when you then Save the profile.
189. **Reset learning.** Ramp tab → Reset ramp learning → confirm; then with no device claimed.
     → "Ramp learning reset…" appears under the button and it stays usable; with no device it says there is nothing to reset.

## Phase 16 — v2 R3: existing-theme regression (steps 190–194)

Use Demo mode. Alchemy is not selectable in this milestone.

190. **Existing themes.** Switch through Glassware, Soft Clay, Tagged, Sage and Grandaddy Purp. Check that selection, surfaces, dial and tab styling match the previous build.
191. **Activity.** Open Heat and a screen that shows a loading indicator. Check that meters and the spinner retain their familiar appearance in the five themes.
192. **Accessibility.** Repeat with Reduce Motion and Increase Contrast. Check that the active-cycle Stop control stays visible and VoiceOver still reads meters and badges.
193. **Backup.** Export and restore a settings backup in Demo. Check that the current theme is restored and that a backup from before R3 still opens.
194. **R4 simulator follow-up.** Launch the plate-engine preview in dark and light. Check for crisp plate rules, readable text and a CRT overlay that never blocks a tap. The screenshot harness forces Reduce Motion; check stepped motion separately once Alchemy is selectable. Confirm the overlay is absent under Increase Contrast. Measure contrast from the actual captures during R4.

## Phase 17 — v2 R4: Alchemy (steps 195–205)

195. **Select Alchemy.** Settings gear → Theme → Alchemy. Check all five tabs, a sheet, Profiles, Stats, Care, House and a 1v1 result. Square plates, mono controls, no glass/glow; Stop remains the strongest action in an active cycle.
196. **Nine palettes.** Settings → Palette. Try all nine; Albedo switches to light, other palettes to dark. Reopen the app and export/restore a backup. The selected palette survives and no heat starts.
197. **Instrument.** Home/Heat dial: phase is named, temperature/target/time readable; fixed ticks and segmented heat/cycle scales. Check °C and °F and the VoiceOver adjustable target action. No part spins. Device/profile colors must not tint the instrument.
198. **Handling.** Buttons invert on press, sliders snap over a visible ledger and toggles show ✓/✕ cells. Hold-to-start fills stepped cells only while holding; a quick tap or release still does not start heat. Stop is one tap, not a hold.
199. **Texture and contrast.** Switch CRT texture off/on; Increase Contrast turns it off regardless. Check dark and Albedo readability outdoors/on the real screen. Rubedo secondary text is intentionally full ink. Scanlines/grain remain static.
200. **Accessibility.** Largest Dynamic Type, VoiceOver, Reduce Motion, Reduce Transparency and Increase Contrast. Controls and details stay reachable. Reduce Motion holds the loader beside “Working…” and makes reveals instant.
201. **Data swatches.** Lights, profile editor and slot lists keep real colors in framed swatches only. Surrounding charts/controls remain duotone. Changing a theme never writes lighting to the device.
202. **Moments and sounds.** Demo result/Ready/House: no spinning or blurred ornament; reveals use dither or invert. Sounds are brief/dry and obey silent mode and Sound effects. Haptics Off is silent; no effect blocks Stop.
203. **Widgets and activities.** Add the status widget; start a cycle yourself and inspect Heat and 1v1 activities/Dynamic Island. The chosen palette follows the app. Albedo uses a readable inverted treatment on the Island’s system-black background. Stop is labelled with △ and remains reachable; a stale widget says Last seen.
204. **Art, fonts and icon.** About → Font licenses lists five families; Art provenance opens the public-domain plate and sigil. Settings → App icon includes Alchemy; selecting it changes only the icon (iOS may ask). No missing fonts/assets or stretched dither.
205. **Free accessories / regression.** Collection includes Ruled Instrument, Dither Dissolve and Alchemy icon as free starters, also after upgrading an existing archive. Other equipped items are kept; Alchemy retains its duotone treatment. Switch back to a legacy theme and check its previous appearance and controls.

## Phase 20 — v2 R6 Group A: hold clock and pull detection (steps 230–239)


230. **Timer starts at Ready.** Start a cycle yourself. During preheat the dial shows the full hold time (e.g. 0:20) and does not count down. At the Ready chime it starts counting from the full value. Pass: the number you see at Ready ≈ the profile time, not profile time minus preheat.
231. **Strip and Live Activity agree.** Lock the phone mid-cycle: the Live Activity / Dynamic Island remaining time matches the dial within 1 s, and the cycle strip on other tabs matches too.
232. **Q21 settled.** Write down: (a) seconds from pressing start to Ready, (b) the "Elapsed" value on a second screen if you have one (Ramp page marker), (c) what the dial said at Ready. If the Ramp marker runs ahead of the dial by about the preheat length, Q21 answer is "elap counts from the button press"; record it in PROTOCOL_NOTES.
233. **Boost extends the hold.** Boost once during Active: remaining time grows by about 10 s and keeps counting down smoothly.
234. **Joined mid-cycle.** Press the device button, force-quit Terpy during preheat, reopen after Ready. Pass: a time is shown (device clock) and it is not obviously wrong; the strip does not read negative or stuck. Expect it may include the heat-up here — that is the labelled fallback.
235. **Multi-dab session time.** Do two dabs. Heat tab → Session · at temperature adds only the time at temperature of each cycle (about 2 × profile time), not the heat-up or the gap between dabs.
236. **Weak pull registers.** On a cycle, take a gentle pull. The Draw meter moves, "Drawing" shows, and Pulls in the recap counts 1. Take two firmer pulls; the meter reaches high levels after the first pull (span adapts).
237. **No false pulls.** Hold the device still for 20 s during Active without pulling: pull count stays 0.
238. **Flat sensor message.** If Settings → Advanced → Diagnostics → Sensor check shows the raw value never changing for a whole cycle, the Heat tab shows "Draw sensor looks flat" after about 5 s. If it moves normally this message must never appear.
239. **Cycle capture.** After a cycle, Sensor check → Cycle capture lists samples, min/max and the last raw values (long-press to copy). Screenshot it with a pull in the middle and send it back; this is the data to tune thresholds.

## Phase 18 — R6 group C: cycle analysis, connection check, share card (steps 220-229)

These read recorded data and existing app state only. None of them starts heat or sends anything to the device.

- [ ] Step 220: Run 3 or more cycles at about the same temperature from a similar start. Open the 4th cycle in Stats > session. "Heat analysis" shows heat-up to Ready, time at temperature, pulls from temperature dips, and a chamber-health grade A-D labelled "(estimate)" with a plain reason.
- [ ] Step 221: Open the 1st or 2nd cycle at a new temperature. Chamber health reads "Not enough data" and says how many more cycles it needs. No letter is shown.
- [ ] Step 222: In a cycle with a few pulls, compare "Pulls from temperature dips" with the draw sensor's Draws count. Write both numbers down; they may differ.
- [ ] Step 223: After a completed cycle, the recap card shows "Heat-up m:ss" (and "Chamber health X (estimate)" once enough earlier cycles exist). Nothing else new.
- [ ] Step 224: Settings > Diagnostics > Check connection, connected and idle: every stage passes; the draw reading may show Unknown until a pull or Sensor check. Screenshot.
- [ ] Step 225: Turn Bluetooth off in Control Center with Diagnostics open. Bluetooth shows Failed with its remediation line and the later stages show Unknown. Turn it back on; stages recover.
- [ ] Step 226: Move the device out of range or let it sleep. The list shows Device found or Connected as Failed with advice, and no new connection traffic is started by opening the list.
- [ ] Step 227: Export log. The text file has "## Connection check" and "## Latest cycle analysis" sections, with the grade labelled as an estimate, and no key or auth bytes.
- [ ] Step 228: Session detail > Share as image. The share sheet offers a tall picture (check it is 1080x1920 when saved to Photos) showing temperature, time at temp, steadiness (if known) and the date only. No pull count, no app or brand name.
- [ ] Step 229: Repeat step 228 in each of the six themes, and in Demo mode. The card uses that theme's colours and type and is readable.

## Wrap-up (optional, destructive, do last)

103. **Reset app data.** Data & privacy → Reset → type RESET.
     → History, care and settings gone; device still claimed. *If not:* screenshot.
104. **Forget pairings.** Device settings → Forget pairings; then iOS Settings → Bluetooth → forget the Puffco; claim again in Terpy.
     → Device forgets bonds; claim works again. *If not:* export diagnostics.

---

## What to send back
- [ ] Diagnostics exports A–F and the step 97 pair (diagnostics + background log)
- [ ] Any extra exports + screenshots from failed steps, each named with the step number
- [ ] Step 7: did a pairing prompt appear? Step 16: time unit "learned" or "default"
- [ ] Step 20: boost amount seen vs the official app's setting
- [ ] Step 35: ramp path name shown, and whether the curve ran early
- [ ] Step 55: calibration resting level + span; one round breakdown screenshot (step 59)
- [ ] Step 69: list of device-setting rows shown
- [ ] Step 98–99: battery numbers
- [ ] Steps 111–112: Sensor check screenshots during a pull (read and watch)
- [ ] The pass/fail table below

## Pass/fail table

| Step | Pass / Fail | Note |
|---|---|---|
| 1–4 Sideload | | |
| 5–10 Onboarding / claim | | |
| 11–16 Dashboard / reconnect | | |
| 17–27 Heat | | |
| 28–42 Profiles / ramps | | |
| 43–53 Lighting | | |
| 54–66 Faceoff | | |
| 67–84 Stats / Settings / Backup | | |
| 85–97 Background / Live Activities | | |
| 98–99 Battery | | |
| 100–102 Accessibility | | |
| 103–104 Wrap-up | | |
| 105–109 Ramp presets / calibration / sliders / start-flavor / dial rings | | |
| 110–129 v1.0.1 stability (draw, reconnect, stop, care, backup, haptics) | | |
| 130–150 v1.4 themes, moments, progression, House | | |
| 160–176 v2 R1 flow, feel, UI fixes | | |
| 180–189 v2 R2 Ramp page, Settings gear | | |
| 190–194 v2 R3 theme-engine regression | | |
| 195–205 v2 R4 Alchemy | | |
| 200–209 v2 R6 Group A hold clock / pull detection | | |

| 210–219 v2 R6-B Ramp share | | |

| 220–229 R6 C analysis, connection check, share card | | |
| 250–269 R7 Lights: lantern hero, colour ladder, ledger, self-test | | |

| 240–249 R7 early-stop fixes + timing capture | | |
| Failed step numbers | | |

## v2 R6-B: Ramp sharing (link, QR, file)

Compile-checked only (`swiftc -parse`); the codec is unit-tested. Nothing here may start, arm or write to the device. Demo mode works for all steps.

210. Ramp tab → My ramps → long-press a ramp with a curve → Share…. The sheet shows the curve, a QR code, Share link and Share as file. Check on all six themes (QR stays dark on white).
211. Share link → send to yourself (Messages/Notes). The text is `terpy://ramp?d=…` and under about 200 characters.
212. Share as file → Save to Files. A `<name>.terpyramp.txt` is created containing the same link.
213. Tap the received `terpy://ramp?d=…` link outside Terpy. Terpy opens on the Ramp tab with the import preview (curve, name, summary). Nothing is saved yet.
214. In the preview tap Save to My ramps. It appears in My ramps, not armed, no slot bound, nothing written to the device, heat not started.
215. Ramp → Import a ramp → Paste (link on clipboard) shows the preview. Cancel saves nothing.
216. Import a ramp → Choose file → pick the file from step 212. Same preview. A large or non-Terpy file shows an error and saves nothing.
217. Edit one character of a link and paste it. It shows "damaged or incomplete" and offers no Save.
218. Import a link made with a hotter ceiling than your warn limit (or lower your max temp in Settings first). Preview shows the clamp note and the curve at the clamped values.
219. With the heater on or the device disconnected, repeat 213–214. Import never changes heat state; the QR can be scanned with the system Camera, which opens the preview in Terpy (in-app scanning is deferred).

## v2 R7 Lights: the lantern works and says what it did (steps 250–269)

Compile-checked (`swiftc -parse`) and the kit logic is unit-tested against the mock; **nothing here has run on a device yet.** Use a real Proxy (not Demo) except where it says Demo. Never start a heat cycle for these steps unless a step says so. Export the diagnostics log (Settings → Advanced → Diagnostics → Export log) after step 269 and send it back: its "Lighting: last writes" section is the evidence for every answer below.

250. Lights tab with the device connected. The top of the screen is one large colour display, a big Lantern on/off button, a Brightness slider and a small Stealth switch. Everything else is collapsed: Looks, Motion, Auto-off and sunset fade, Per-phase lighting, Presets and profile colour, Last writes. Check on all six themes.
251. With the lantern off, tap Lantern off (the big button). It turns on. The display says one of: "Colour on the device" (solid ring), "Sent, not confirmed" (dashed ring, question mark) or "Colour unknown". **Write down which.** Open Last writes and note the `cmd`, `time` and `colr` lines (path, bytes, result).
252. Drag the hue ring. After you stop, the lantern changes colour on the device within about a second (one write, not a flood). Does the lantern really show the colour? Does the display say confirmed or sent-not-confirmed?
253. Last writes → the newest `colr` line shows `format cbor`, read-back `matched` / `differs…` / `unreadable`. Note which. If the lantern did not change colour: tap Try another format (or Retry) in the top card and repeat 252. Note which format finally worked; the line "This device took colour as…" shows it.
254. Type a hex colour (for example `00ff9c`) in the hex field. The lantern changes. Type `zzz` and press Done: "Use six hex digits" appears and nothing is written.
255. Tap two quick colours and a favourite (star next to the hex field). They appear in "Favourites and recent" (max 12, favourites first). Close and reopen Terpy: the shelf is still there.
256. Press the lantern button on the device itself to turn the lantern off, then switch back to Terpy. The big button reads Off without you touching anything (state is re-read on foreground and when the screen opens). Pick a colour: the lantern turns on again by itself.
257. With the lantern already on, pick another colour. Only `colr` is written (no new `cmd` or `time` line): the auto-off timer does not restart.
258. Brightness slider: drag, release. One `lbrt` write. Change brightness with the device's own controls (if it has any), then move the slider again: the other bytes of the `lbrt` array are kept (compare the read and write lines).
259. Stealth switch on: the lantern turns off, stealth reads on. Stealth off. Pick a colour while stealth is on: Terpy turns stealth off first and says so under the controls.
260. Last writes: any `cmd`/`stlm` line whose read-back differs is a warning (triangle), not an error, and the lantern still worked. Note whether any appear.
261. Auto-off: set 15 minutes, turn the lantern off and on. Last writes shows a `time` write. Note its bytes: float32 (900 s = `00 00 61 44`) or a whole number ×200 (900 s = `20 bf 02 00`). **This tells us the real timer encoding.** If a `time` write shows `errno 22`, Terpy retried in the other encoding; note both lines. After 15 minutes the lantern should turn itself off.
262. Test lantern (Last writes). It shows red, green, blue, white in turn (about 1.5 s each), then restores the previous colour and on/off state. Each step reports what the device answered. Write down, per colour, whether you saw the right colour and what the line said.
263. Looks: tap Aurora and Sunset. The lantern shows the gradient (Proxy). Note whether it is a real gradient or one colour; if one colour the card says "first colour only".
264. Motion: Mood → Disco, then Lava; move Tempo. The lantern animates on the device and keeps going with Terpy closed. React to inhale: note whether it does anything.
265. Per-phase lighting: turn on for the active profile, set Heat = red, Ready = green, Active = blue, Idle = leave alone, with the lantern ON in your own colour first. **Owner starts a cycle on the device (not from Terpy).** The lantern changes at each phase; **after the cycle ends it goes back to your colour** (not left on the last phase colour). Repeat with the lantern OFF beforehand: it ends off.
266. Open a library profile that uses "Terp glow" or "Ember breathe" (Profile editor shows "Lighting: Terp glow. Loads into Lights when you switch to this profile…"). Switch the device to that profile slot. Lights shows the preset in the picker; the lantern changes only if it was already on. Nothing starts heating.
267. Collection → an unlocked lighting look → Use. The message says it was "sent to your lantern" and Lights shows the confirmed / not confirmed state.
268. Disconnect (turn the device off or leave range). The Lights top shows Not connected with Retry and Try Demo mode; the colour display shows no device colour and the controls are disabled. Turn Demo on: a "Demo mode" line shows; picking colours confirms in the display.
269. Diagnostics export contains "Lighting: last writes" with path, bytes, result, errno, read-back and format for each step above, plus the remembered colour format. Send the file back.


## R7-A: early-stop fixes and timing capture (steps 240–249)

Compile-checked only (`swiftc -parse`); the logic is unit-tested in TerpyKit. Nothing here starts, extends or restarts heat, and nothing new is written to the device. Capture steps need the real Proxy; the rest also work in Demo.

240. Settings > Advanced > Diagnostics > Cycle timing capture. Before any cycle it reads "Nothing captured yet" and Copy CSV is disabled.
241. Start a cycle from Terpy with a 30 s slot (hold to start, as usual). During it watch the capture card: rows appear about once a second with state, `elap`, device "left" and Terpy "hold". Write down the state and `elap` while the dial says Preheat, and `elap` at the first Ready/Active row. This is the Q21 answer: `elap` above 0 during Preheat means the device clock counts from the button press.
242. When the cycle ends, Copy CSV and paste it into Notes. Header is `t_s,state,device_elap_s,device_tott_s,device_remaining_s,hold_remaining_s,temp_f`. Also Export log: the same CSV is under "Cycle timing capture (CSV)". Send both back.
243. Repeat 241-242 with a 60 s slot. Compare the time from button press to the device fading in both runs against `tott` (see PROTOCOL_NOTES Q21).
244. On the Heat tab, while a cycle runs and the device's `tott - elap` differs from Terpy's countdown by more than 5 s, a line "Device says Ns left. The device counts its own clock, which may include heat-up. Terpy counts from Ready." shows under the timing line. It does not show when they agree. Note whether the device actually faded at its number or Terpy's.
245. Link loss: start a cycle, then move the phone out of range (or turn the Proxy's Bluetooth off by walking away) for 10-20 s while it heats. The Heat tab keeps the phase and counts down, with "Link lost, device may still be heating". Terpy does not stop the heater. Stop stays tappable and queues until the link returns.
246. Come back in range inside about 90 s with the cycle still running. The warning disappears, the countdown carries on from where Terpy's own clock was (no jump back to the device's number unless it differs by more than 5 s), and the cycle in History is one record, not two.
247. Queued stop dropped: with the link down, tap Stop (it says "Stop is queued"). Before the link returns, press the device button to end the cycle and start a new one with the device button. On reconnect, the new cycle keeps heating. Diagnostics > connection events shows "queued stop dropped: dropNewCycle" (or "dropNotHeating" if the device was idle). A queued Stop with the same cycle still running is still sent ("sending the queued stop").
248. Stop sources: end one cycle each from the Heat card Stop, the cycle strip Stop and the lock-screen/Live Activity Stop. Diagnostics header shows "Last cycle: stoppedFromTerpy · stopped by Heat card / Cycle strip / Live Activity / widget" and the connection events have a "cycle ended: ... stopped by ..." line each. A device-button end shows "none from Terpy".
249. Stale-temperature confirm: normally invisible. After any heat session, open Diagnostics: the Session line shows "stale confirms N (cleared M)". N above 0 with M equal to N means a slow temperature read that the old code would have treated as an emergency stop. A "Heater stopped" notice with stale confirms N > M means the confirm read also failed and the stop was real. Send back the log lines "stale temperature confirm: ...".
