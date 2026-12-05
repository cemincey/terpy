# Terpy — 10-minute smoke test

Run this after **every** release you sideload (v1.0.1 onward). It's a short subset of
`ON_DEVICE_TESTS.md`; that full 109+ step script stays for major versions.

**You need:** the Proxy charged above 30 %, the official Puffco app force-quit, Bluetooth on,
Terpy installed and already claimed to the Proxy. Keep the chamber empty or use a cleaning swab;
no material is needed for any step.

**Where things are (v2.3):** four tabs — **Dab · Live · Tune · Play**. Lights lives inside
**Tune** (Profiles · Ramps · Lights). Settings is the gear at the top right of each tab. Themes are
under Settings → Theme.

**If a step fails:** note the step number, take a screenshot, finish the rest if you can, then do
step 16 and send the export with the step numbers that failed.

| # | Do this | Pass when |
|---|---|---|
| 1 | Launch Terpy. | **Dab** shows **Connected** within ~10 s, with the chamber temperature and battery. |
| 2 | Turn Bluetooth **off** in Control Center, wait 3 s, turn it back on. | Dab shows a Bluetooth problem **at once** (not after ~5 s of freezing), then reconnects by itself within ~20 s. |
| 3 | Tap a different quick preset, then **immediately** hold **Hold to dab**. | The device heats the preset you just tapped (check the dial colour/name and the device). |
| 4 | While it preheats, take 2–3 normal pulls once it's Ready. The graph and draw meter are on **Dab** now. | The draw meter **moves** with each pull and the puff count goes up. It never shows a frozen empty bar; if the sensor gives nothing it says **No draw reading** instead. |
| 5 | Tap **Stop**. | Heat stops within ~2 s; the dial shows cooldown. One cycle in Stats (not two). |
| 6 | Settings → Advanced → Diagnostics → **Sensor check**. Take a pull while it's open (device idle is fine). | Raw hex changes during the pull; **Decoded** changes; **Format** shows float32 or int32 ÷ 4096; updates / s is above 0. Screenshot this screen during a pull. |
| 7 | On Sensor check, turn on **Watch led/dif**, take one pull, turn it off. | Either pushes arrive (count goes up) or the screen says why not. Screenshot it either way. |
| 8 | Start a cycle; once Ready, walk away until Terpy shows **Reconnecting** (or switch the Proxy's Bluetooth off by moving out of range), then come back. | After the reconnect the same cycle continues on **Dab** and **Live**; Stats shows **one** record for it, not a "link lost" one plus a second one. Stop it. |
| 9 | During step 8's reconnect countdown, tap **Stop** (if you catch it). | A banner says Stop is queued and to use the device button; when the link is back the device stops. |
| 10 | **Play** → Quick match vs any bot → play one round (start heat from the round screen, pull). | The **Rip Meter moves** with your pull; the round scores; the result screen's unlock rows show no raw codes like `persona.` or `#1F6F8B`. |
| 11 | **Tune** → **Lights** → pick a different colour. | The device's light changes and the screen shows no error. Back on Tune, all three rows push. |
| 12 | Set Settings → **Dab** → Haptics to **Off**, then tap tabs, chips and the dial. | No vibration anywhere. Set it back to Subtle. |
| 13 | **Dab** → tap the **Today** card. | The real Stats screen opens (charts and your history), not a placeholder. |
| 14 | Start a cycle, press the Home button to background Terpy, wait for Ready. | A **Ready** notification arrives. Open Terpy and stop the cycle. |
| 15 | Settings → Theme: try **Signal** and **Foundry** (dark), then **Vellum** in both appearances. Look at Dab and Tune in each. | Text is readable, cards have edges (not a flat wash), the dial fill and **Stop** are unmistakable, and nothing clips at large text. If time allows, run one short cycle on Signal and one on Vellum; the recap appears under the controls. |
| 16 | Settings → Advanced → Diagnostics → **Export log**. | The share sheet opens. Send the file (plus any screenshots) back. |

**Pass/fail to send back:** the step numbers that failed, the export from step 16, and the
step 6 and 7 screenshots. For a theme problem, send a screenshot and say which theme and screen.
