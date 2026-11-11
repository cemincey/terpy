# Terpy — On-device test scripts

Numbered steps the owner runs on the iPhone + Proxy, each with an expected result. Filled in per milestone as device features land. On any failure, export the diagnostics log (Settings → Advanced → Diagnostics → Export log) and send the file back.

## M0 — Hello app
1. Sideload the IPA (see SIDELOAD.md). **Expected:** Terpy launches. (Since M2 the hello screen is replaced by onboarding / Home.)

## M3 — Connect, claim, unlock, live dashboard

**Before you start:** build the IPA with the `Unsigned IPA` workflow (it writes the unlock key from the `PUFFCO_ACCESS_KEY` secret; the log shows `key: 32 hex chars`). Sideload it. Charge the Proxy above 20 %. Have the official Puffco app closed (force-quit it) so it isn't holding the Bluetooth link. Delete and reinstall Terpy if you've run an older build, so onboarding starts fresh.

1. **Bluetooth permission.** Open Terpy → Get started → pick a theme → Bluetooth → **Continue**.
   **Expected:** iOS asks to allow Bluetooth for Terpy (once). Tap Allow. The "Nearby devices" screen appears with "Scanning for Puffco devices…".
2. **Scan.** Press the Proxy's button once to wake it, hold it within 1 m.
   **Expected:** within ~10 s your Proxy appears with its name, "Puffco Proxy" and a signal reading in dBm (−40 to −70 close up). No "Untested on hardware" badge on a Proxy. Nothing that isn't a Puffco appears. _If nothing appears after 30 s: note it (it answers PROTOCOL_NOTES Q1), export diagnostics later from Settings._
3. **Claim + connect + unlock.** Tap your Proxy.
   **Expected:** "Connecting" screen → within ~10 s "Connected", then the screen title becomes "Name your device". iOS may first show a **Bluetooth pairing request** — tap Pair. The card shows Model "Puffco Proxy", a Firmware value (letters like `AV`, plus `api x.y`) and "Chamber: Proxy", and the line "Backed up 4 of 4 profile slots and N values."
   _If it says "Unlock key missing": the IPA was built without the secret — rebuild it. If it says "The device refused Terpy's unlock key": stop and send the diagnostics export._
4. **Name it.** Change the name (e.g. "Proxy") → **Finish**.
   **Expected:** Home opens. The status rail shows your name, a green "Connected" badge and the battery %, matching the official app within a few %.
5. **Live values.** Watch Home for 30 s without touching the device.
   **Expected:** The dial shows the chamber temperature (room temp ≈ 70–80 °F when cold), phase "Idle", and the profile chip shows the device's active profile name. The 4 quick-preset chips show your device's 4 profile names.
6. **Live heat values (device button).** Press the Proxy's button to start a heat cycle **on the device** (don't use Terpy's Start for M3).
   **Expected:** within ~1 s Home shows Preheat and the temperature climbs; then Active with a countdown; then Cooldown and back to Idle. **Stop** is visible while it runs; tapping it stops the cycle within ~1 s.
7. **Profile switch.** While idle, tap a different quick-preset chip.
   **Expected:** the chip highlights and the device's light/profile changes to that slot within ~1 s (the only write M3 makes).
8. **Reconnect (out of range).** Walk away from the Proxy (or put it in another room) until Home shows "Reconnecting…", then come back.
   **Expected:** the badge counts down "Reconnecting in 1s / 2s / 5s / 15s" and reconnects on its own within ~15 s of being back in range. No heat starts.
9. **Reconnect (background).** With Terpy connected, lock the phone for 2 minutes, turn the Proxy off/on (or walk out of range and back), then unlock and open Terpy. Do **not** force-quit Terpy.
   **Expected:** Terpy is connected again within a few seconds of opening (it may already be connected). No heat starts.
10. **Relaunch.** Swipe Terpy away (force-quit is OK for this one step), reopen it.
    **Expected:** Home connects to the claimed Proxy automatically (no scan, no onboarding).
11. **Diagnostics export.** Settings → Advanced → turn on **Show advanced** → Diagnostics.
    **Expected:** the header shows Source: Device, Link: Connected, Unlock key present: yes, Firmware, Chamber, Time unit, RSSI, session counters; "Connection events" lists the connect/reconnects from steps 3–10; "Latest frames" scrolls with `TX`/`RX` lines. Tap **Export log** → share sheet → Save to Files.
    **Expected:** a `terpy-diagnostics-….txt` file. Open it: the UNLOCK line reads `<redacted 16 B>` and the SEED reply reads `<redacted …>`. Send this file back — it answers the open protocol questions.
12. **Demo still works.** Settings → Demo mode on.
    **Expected:** Home shows "Proxy" with a Demo badge; Start heat runs a simulated cycle (preheat → active → cooldown). Turn Demo off → Terpy reconnects to the real Proxy.

## M4 — Heat control, session recording, notifications

**Before you start:** sideload an IPA built from this branch (merged). Proxy charged above 20 % and cold (idle for a few minutes). Terpy connected (Home shows "Connected").

1. **Start needs a hold.** On Home, tap **Hold to start** quickly once.
   **Expected:** nothing heats; a line appears: "Press and hold for a moment to start…".
2. **Hold to start.** Press and hold **Hold to start** for about a second.
   **Expected:** the button fills over ~0.7 s, a light haptic, the dial switches to Preheat immediately, and the Proxy starts heating within ~1 s. iOS asks once to allow notifications — tap Allow.
3. **Live telemetry.** Open the **Heat** tab during the cycle.
   **Expected:** the graph draws the temperature rising to a dashed target line; phase badge Preheat → Ready → Active; "Elapsed m:ss · Ns left · Boosts 0" updates; a "Ready" toast + success haptic when preheat finishes. Take a draw: the draw meter rises and the puff count goes up; the graph shows a shaded band and a temperature dip.
4. **Boost.** While Active, tap **Boost** (on a profile whose temp + boost stays ≤ 560 °F, e.g. a 500 °F profile).
   **Expected:** the target rises by the boost amount, "Boosts 1". On a profile at ≥ ~552 °F the Boost button is disabled and the text says it would pass your 560 °F warn limit.
5. **Stop.** Tap **Stop**.
   **Expected:** within ~1 s the dial shows Cooldown and the Proxy stops heating. Start stays locked ("Cooling down…") until it's idle again. In Recent cycles a new row appears: "stopped", with **Not counted** if it ran < 20 s.
6. **Full cycle + counted.** Hold to start again and let the cycle run to the end without touching Terpy.
   **Expected:** the cycle ends on its own; Recent cycles shows it as **Counted** with its duration and peak; Home → Today → Dabs goes up by one.
7. **Device-button cycle.** Press the Proxy's own button to start a cycle.
   **Expected:** a toast "Cycle started on the device", the Heat screen shows a "Device button" badge, **Stop** is on screen and works. Afterwards the row in Recent cycles has a small hand icon.
8. **Ready / Done notifications.** Hold to start, then immediately lock the phone (or go to the Home Screen). Don't force-quit Terpy.
   **Expected:** a "Ready" notification when preheat finishes and a "Cycle done" notification at the end (with duration and peak). If none arrive, export diagnostics and look for "background state watch armed" / "failed".
9. **History survives relaunch.** Swipe Terpy away and reopen it.
   **Expected:** Recent cycles on the Heat tab still lists the cycles from steps 5–8.
10. **Interlocks.** Right after a cycle ends (chamber still hot), look at the start button.
    **Expected:** it's disabled with "Chamber is still hot (over 480 °F)…" or "Cooling down…", and unlocks by itself once the chamber cools.
11. **Timers.** Heat tab → Timers: turn on **Reload countdown**, set 1:00. Run a short cycle and stop it.
    **Expected:** the Reload ring counts down from 1:00; the Session timer shows elapsed time and "N cycles · M counted"; starting a new cycle cancels the reload countdown. Nothing heats on its own when the countdown ends.
12. **Never starts by itself.** Leave Terpy open on Home for 2 minutes, then background it for 2 minutes, then reopen; also toggle Demo on and off.
    **Expected:** the Proxy never starts heating unless you held Start or pressed its button.
13. **Demo.** Settings → Demo mode on → Heat tab.
    **Expected:** Recent cycles shows 3 sample cycles (Today → Dabs = 3). Hold to start runs a simulated cycle; **Device button** on the Demo card starts one too (hand icon in the list); **Take a draw** moves the draw meter. Turn Demo off: the real history (steps 5–9) is back and the Demo cycles are gone.

## M9 — Background, Live Activities, widgets

Prereqs: install the IPA from `ipa.yml` with Sideloadly (keep extensions), claim the Proxy (M3), and don't force-quit Terpy.
1. **Settings → Background & Lock Screen:** "Signing" shows "Expires in 6–7 days (date)", and "Widgets" shows "Sharing data".
2. Turn on **Show Proxy on Lock Screen**. A Live Activity appears on the Lock Screen and in the Dynamic Island showing "Idle · NN% battery".
3. Add the **Terpy widget** (small and medium) to the Home Screen and the circular/rectangular ones to the Lock Screen. Battery and status appear within about a minute.
4. **Lock the phone** with Terpy in the background. **Press the device button** to start a cycle. Expected: the Live Activity switches to Preheating, then Ready/Heating, with the temperature and ring moving and the countdown ticking.
5. While it heats, long-press the **Dynamic Island → Stop**. Expected: the heater stops within ~2 s and the activity shows Cooling down/Idle.
6. Start another cycle **from Terpy** (Home → Start), background it, and tap **Boost** in the activity once. Expected: Boost ×1.
7. After the cycles end, unlock and open the **medium widget**: "Last session" shows the profile, peak °F and duration. Settings → "Cycles logged" went up.
8. Turn the Session toggle **off**, start a cycle from Terpy in the foreground, and go to the Lock Screen. A separate Heat Cycle activity appears and dismisses ~90 s after the cycle ends.
9. **Control Center:** add "Preheat in Terpy" and tap it. Terpy opens with "Start heat?". Tap **Cancel** first (no heat), then repeat and tap Start (heat starts).
10. **Siri/Shortcuts:** "Puffco battery in Terpy" answers with the percentage. "Stop heat in Terpy" during a cycle stops it.
11. **Settings → Export background log** and send it. It should show the background launch/wake lines, `cycle started (background / device button)`, `cycle ended … logged`, and whether a background Live Activity start was refused.

## M6 — Lighting Studio

Before: sideload the build from this branch (or `main` after merge). Proxy charged > 20 %, official app force-quit, Terpy connected (Home shows Connected). Open the **Lights** tab. After the run, Settings → Advanced → Diagnostics → **Export log** and send it.

1. **Status.** Expected: the card shows the device name, "Proxy lighting", and the lantern/stealth badges match the device (lantern off unless you left it on).
2. **Lantern on.** Pick the Ember look, tap **Lantern** on. Expected: the Proxy lantern lights in the Ember gradient within ~1 s; the card says "Lantern on · verified on device".
3. **Lantern off.** Toggle off. Expected: the lantern goes dark.
4. **Brightness.** Lantern on, drag Brightness to 30 %, then 100 %. Expected: the LEDs dim and brighten; "Brightness 30% · verified on device"; no error.
5. **Stealth exclusion.** With the lantern on, turn **Stealth** on. Expected: the lantern turns off and the Lantern toggle flips off. Turn the lantern on again: stealth turns off.
6. **Live preview.** Live preview on, lantern off, idle: tap different palette colors. Expected: the device shows each color briefly (preview), ~0.3 s after each tap.
7. **Gradient moods.** Mood → Disco, Fade, Spin, Slide, Split, each with Aurora, then **Show on lantern**. Expected: each animates on the device by itself; moving Tempo 0 → 100 % and re-showing speeds it up.
8. **Looks.** Tap 3–4 looks with the lantern on and Show on lantern. Expected: colors match the strips.
9. **Particle moods (chunked).** Mood → Lava, then Confetti, Density min and max, Show on lantern. Expected: the device animates; no error. If it errors or shows garbage, note which and send the export (decision 1).
10. **Sunset fade.** Lantern on at 100 %, choose 15 min, Start. Expected: the line shows "now N%" stepping down every 30 s; after 15 min the lantern is off. Repeat and move Brightness by hand: "Sunset fade cancelled". Repeat and switch the Proxy off (or walk out of range): "stopped: the device disconnected".
11. **Per-phase lighting.** Heat phases → turn on "Change with the heat phase"; set Preheat = a red still, Ready = green, Active = Disco, Cooldown = violet (pick in the studio, select the phase, **Use studio**). Start a heat cycle from Home. Expected: the device light changes at each phase. Heat behaves exactly as without lighting (no delay to Stop).
12. **Profile color.** Idle, studio still color, **Use as <profile> color**. Expected: "Profile N color saved · verified on device"; the device shows that color for that profile. During a heat cycle the button is disabled.
13. **Presets.** Save current as preset "Test", change everything, tap "Test". Expected: colors, brightness and the phase set come back; force-quit and reopen Terpy: "Test" is still listed. Delete it: it's gone.
14. **Demo mode.** Settings → Demo on, Lights tab: every control works and reports "verified on device" against the virtual Proxy; no real device lights change.

## M7 — 1v1 Faceoffs

Prereqs: build from this branch merged, Proxy charged and claimed (M3), official Puffco app closed.

1. **Disclaimer:** open 1v1. The parody disclaimer shows once; tap **Got it**. Relaunch the app → it doesn't come back.
2. **Calibrate:** 1v1 → Calibrate draw sensor → Start. Don't draw for 4 s, then take three normal pulls with the device idle (no heat). Expect "Calibrated" and a resting level + span. **Write down both numbers.** Confirm the device never heated.
3. **Roster:** 1v1 → Quick Faceoff. Tier 1 (Martha Stewart, Seth Rogen) open; Tier 2+ locked with "Beat every Tier 1 bot"; Final Boss locked. Open a bot: stats, signature, preferred preset.
4. **Full best-of-3, Your Rules:** pick Seth Rogen → Start. Pre-round shows his intro line, Your Rules selected, your profile. Tap **Ready** → 3-2-1 with three haptic taps and a success buzz. Live screen says "Start the heat" — **Terpy must not heat on its own; wait 10 s to confirm.** Press the device button (round 1) — the live screen picks it up, "Preheating", then "Window open" with a tap when the chamber reaches temperature; the bot's meter/ghost curve start then. Take 2–3 steady pulls; one deliberately hard pull > 1 s should buzz a warning and show "too hard". Let the cycle finish. Round result: breakdown, bot line, scores. **Next round** → round 2: start heat with the live screen's **Start heat** button instead. Round 3 if needed (tap **Stop** once mid-cycle on a third cycle to confirm Stop works, then **End round**). Match result: rating change (rated only if each round ran ≥ 20 s and reached 450 °F), rank, unlocks if you won, Rematch/Done.
5. **Bot's Rules:** Quick vs Martha Stewart → Bot's Rules → **Load Flavor on profile N…** → confirm dialog shows your profile → Flavor 455 °F / 50 s → Load. Check on the device (or Home after the next cycle) that the slot's temp changed. Play one round, quit, and in the lobby tap **Restore** → the old temp/time come back.
6. **Steady Hand** and **Precision:** one round each; the result note shows the mode score.
7. **Daily:** the lobby row names today's bot; play it; relaunch → same bot/rules today.
8. **Ghost:** after a counted best-of-3, Ghost unlocks; race it (unrated).
9. **Trophies / names:** Trophy shelf shows any beaten bot. Roster names → rename a bot, toggle parody aliases → names change in the roster and pre-round card.
10. **Persistence:** force-quit and relaunch: rating, record, trophies, renames, calibration date persist.
11. **Disconnect:** mid-round, switch the Proxy off. Live screen shows "Waiting for the device…"; after ~15 s the round resolves with what was captured. No crash.
12. **Demo:** Settings → Demo mode on. Play a round using **Start heat** + **Hold to draw (Demo)**. Scores appear; nothing touches the real Proxy.

Send: the calibration numbers, a screenshot of one round breakdown, and the diagnostics export if anything misbehaves.

## M8 — Stats, Settings, Care, Advanced, Backup/Restore, About

Prereqs: IPA from `ipa.yml`, Proxy claimed (M3), a few real cycles logged (M4).

1. **Settings** opens; every row navigates; Demo on/off still works.
2. **Stats:** counts match Home's Today; charts render for 7/30/90/365; tap a session → curve with draws/boosts; odometer shows device lifetime dabs next to Terpy's count. Export each CSV/JSON to Files and open them.
3. **Device settings:** note which rows appear (send the list + a diagnostics export if any expected row is missing). Change charge limit 80 → 90 → back; low-battery warning; stealth on/off (check LEDs during a cycle). Each shows a green "saved".
4. **Clock:** Sync now → drift reads "In sync". Fault log lists entries with sensible dates.
5. **Rename** to a 16-byte name, reconnect, check the name persists; try an emoji name and check the "saved as" preview.
6. **Trip reset** → trip 0; lifetime unchanged.
7. **Warn cap:** set warn to 520 °F, start a 510 °F profile, Boost should refuse with the reason.
8. **Power:** Battery LED sweep (lights show battery), Sleep (device sleeps; wake with the button; Terpy reconnects), Power off (device off). Each needs the confirm.
9. **Restore original profiles** after changing a slot in the official app: slots return; a `before-restore-*.json` exists (Diagnostics export lists backups).
10. **Forget pairings** (last, optional): device forgets bonds; forget the Puffco in iOS Bluetooth; claim again.
11. **Care:** set reminder 2 dabs/1 day → after 2 cycles the ring is due; "I cleaned it" resets. Add a chamber part, log Cleaned/Replaced. Battery chart fills after ~1 h connected.
12. **Warm Q-tip:** Begin → start a low cycle yourself (device button) → "Swab now" with a haptic after it ends → Done swabbing logs it. Confirm Terpy never started heat.
13. **Notifications:** turn Ready off/Cycle done on, background Terpy, run a cycle → only "Cycle done". Battery low at the device's level (if convenient). Daily challenge on → pending at 10:00.
14. **Advanced:** Show advanced → Path browser → read `/p/bat/soc`, watch it; write stealth `01` then `00`. Toggle Unsafe writes, type TERPY → raw console: readShort `/p/sys/fw/ver`. Try writeShort to `/p/app/mc` → refused. Restart Terpy → Unsafe writes is off again.
15. **Backup → delete app → reinstall → restore:** Data & privacy → Back up now → save to Files (or set an auto-backup folder and Back up to folder). Delete Terpy, reinstall the IPA, claim the Proxy again, Data & privacy → Choose a backup file → preview shows sessions/care/settings to add → Replace → sessions, care log, caps and notification choices are back; restart Terpy → 1v1 rating/trophies and lighting presets are back; Device settings → Restore original profiles is offered (first-connect backup restored).
16. **Reset app data:** type RESET → history/care/settings gone, device still claimed.

## M5 — Profiles, presets, device slots, ramps

**Before you start:** sideload an IPA from this branch (merged). Proxy charged, cold, connected (Home shows Connected). Have the M3 first-connect backup (Settings → Device shows "First-connect backup on file").

1. **Presets clamp.** Home → Profiles → Presets.
   **Expected:** 8 presets. Max Vapor shows **Clamped** with a "Ramp: … → …" line (its 590 °F end held to your 560 °F warn limit). Warm Q-tip shows "Device minimum (350 °F)" and a Care badge.
2. **Library basics.** Presets → Balanced → **Add to library**; back to Profiles. Long-press it → Duplicate, Rename (type 20 characters), Favorite.
   **Expected:** "Balanced 2" appears; the rename keeps ≤ 16 bytes; the star shows; Favorites chip filters to it; search "bal" finds both.
3. **Delete + undo.** Long-press a profile → Delete → tap **Undo** in the banner within 8 s.
   **Expected:** it comes back in the same position. Force-quit and relaunch: the library is still there.
4. **Edit + ramp.** Open "Balanced 2" → turn on **Ramp through the cycle**, drag the last point up and the first down, add a point.
   **Expected:** points snap to 5 °F / whole seconds with a light tick; nothing goes above 560 °F or below 350 °F; the preview line updates. Save → the row shows **Terpy-enhanced**.
5. **Write to a slot (diff → confirm → verify).** Profiles → Device slots → drag "Balanced 2" onto **slot 4** (or Write to slot → pick it).
   **Expected:** the review lists old → new for name/temp/time (and boost if changed). Tap **Write N changes**: a progress line, then "Written and verified." with a success buzz. Slot 4's card shows the new values and "From your library: Balanced 2" + Terpy-enhanced. The Proxy's own slot 4 shows the new name/temp.
6. **Interlock.** Start a cycle, open Device slots → Write to slot.
   **Expected:** the review shows "A cycle is running. Stop it first." and the write button is disabled.
7. **Ramp follows the slot (device button).** Select slot 4 on the device; press the **device button** to start.
   **Expected:** Heat tab → ramp card "Running", then the target line on the graph moves along your curve after Ready; "N writes · path live". Terpy never starts heat on its own. When the cycle ends: "Last: Balanced 2 — Finished with the cycle".
8. **Stop ramp.** Start slot 4 again from Terpy (hold to start) → after Ready tap **Stop ramp**.
   **Expected:** the cycle keeps running at the device's own target; card says "Stopped by you".
9. **Ramp interrupted.** Start slot 4, wait for Ready, then switch Bluetooth off on the phone (or walk out of range).
   **Expected:** the device finishes its base cycle. After reconnecting, the Heat card shows ⚠ "Ramp interrupted (link lost)". Diagnostics export contains "ramp interrupted".
10. **Home quick edit.** Home → long-press the dial → move temp/time (haptic detents) → **Review and save to slot N**.
    **Expected:** the review sheet appears with only temp/time changes; after writing, the Home chip shows the new values; if the slot is bound, the library profile shows them too.
11. **Slot set.** Profiles → Slot sets → New → assign two slots → Save → **Write set**.
    **Expected:** one review with both slots' changes; one write; both verified.
12. **Restore originals.** Device slots → **Review restore…** → Write.
    **Expected:** the diff shows your changes going back to the factory/first-connect values; after writing, all 4 slots match the first-connect backup (names and temps as before M5 testing).
13. **Export / import.** Profiles → ⊕ → Export library → save to Files. Delete one profile; ⊕ → Import JSON… → pick the file.
    **Expected:** "Imported N profiles · …" — copies arrive with "2"-suffixed names where names clash; nothing overwrites existing profiles.
14. **Demo.** Settings → Demo mode on → repeat 5, 7 (Demo card → Device button) and 12.
    **Expected:** same behaviour against the virtual Proxy; the real device is untouched.

Send: the diagnostics export after steps 5, 7 and 9 (ramp log lines + slot write/verify lines), and a screenshot of any review sheet that shows a mismatch.

## M10 (to be written)
- Start / stop / boost a heat cycle from Terpy.
- Write a profile and read it back.
- Lighting; Live Activity; notifications; a faceoff round.
