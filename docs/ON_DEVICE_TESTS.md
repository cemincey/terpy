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

## M4+ (to be written)
- Start / stop / boost a heat cycle from Terpy.
- Write a profile and read it back.
- Lighting; Live Activity; notifications; a faceoff round.
