# Terpy — Protocol notes (device-verified)

Record here what the Proxy actually does, with captured BLE frames, as features land. This is where the research's open questions (TERPY_MASTER_PROMPT.md §13) get resolved against real hardware. The research baseline is in `docs/research/` (03 = protocol source; 02 = official-app confirmation).

## Open questions to answer on the Proxy (§13)
- [ ] 1. Does the Proxy advertise the Lorax service UUID or manufacturer ID `0x0C03` (so CoreBluetooth can filter the scan)?
- [ ] 2. Ramp executor: are mid-session `/p/app/thc/temp` and `/thc/time` writes honored? Cap/sign of `/p/app/tmpo`? Is `/p/app/htr/tcmd` reliable for verification?
- [ ] 3. Do profile edits need a `/p/app/hcs` re-select to take effect?
- [ ] 4. Confirm the numeric `/p/app/stat/id` operating-state values.
- [ ] 5. Proxy lighting byte layout (CBOR color/mood fields: particle states, `phcl`/`accl`, `intn`, 3DXL requirement).
- [ ] 6. Scale and meaning of the draw sensor `/p/app/led/dif` (and `dia`) — for faceoff scoring calibration.
- [ ] 7. Default factory profiles (for "restore originals" and first-run presets).

## New device questions from M3 (answer from the M3 diagnostics export, `docs/ON_DEVICE_TESTS.md` step 11)
- [ ] 8. **Firmware encoding:** what bytes does `/p/sys/fw/ver` return (ASCII letters, one byte, or a u32)? `FirmwareInfo.decode` accepts all three; the export header prints `raw=`. And `/p/sys/fw/api` (series/version)?
- [ ] 9. **Advertisement:** does the scan match on the Lorax service UUID, manufacturer ID, or only the name prefix (§13 #1)? Terpy scans broadly and filters in software, so it works either way; record which (add the match kind to the scan log at M4 if the export doesn't show it).
- [ ] 10. **Pairing:** does reading the version characteristic trigger an iOS pairing prompt, and does unlock work before/after pairing?
- [ ] 11. **Operating-state raw values** (§13 #4): the export header shows `Operating state raw:`; capture idle, preheat, active, fade, cooldown, sleep from step 6.
- [ ] 12. **Time unit:** does the slot vote decide (export says `learned`) or does Terpy fall back to float32 seconds (`default`)? Latest firmware should read float32.
- [ ] 13. **Backup window:** any path in the first-connect backup flagged `possiblyTruncated` (value ≥ 128 bytes, e.g. Proxy CBOR colors)? Then backups need offset reads.
- [ ] 14. **Write-without-response:** does the command characteristic accept no-response writes, or does the session fall back to with-response (diagnostics shows no error either way; a slower link suggests fallback)?
- [ ] 15. **Battery / charging encodings** on the Proxy (`/p/bat/soc` size, `/p/bat/chg/stat` values while charging vs not).
- [ ] 16. **Profile select:** does writing `/p/app/hcs` while idle switch the device's active profile immediately (step 7)?

## Open [UNCONFIRMED] Proxy assumptions — settled by the live test

Every place the code guesses about the Proxy (or about iOS + sideloading), with the step in `docs/ON_DEVICE_TESTS.md` that settles it. Q-numbers point to the lists above; Q17–Q30 are new. When an export answers a row, tick the Q above (or add it there) with the date and the captured frames, and fix the code default if it was wrong. "Diag" = Settings → Advanced → Diagnostics export; "BG log" = background log export.

| # | Assumption | Where in code | Default / guess | Settled by step | What to look for in the export |
|---|---|---|---|---|---|
| Q1, Q9 | Scan filter: does the Proxy advertise the Lorax service UUID or mfr ID `0x0C03`? | `App/BLE/BLECentral.swift` (`scanForPeripherals(withServices: nil)`), `TerpyKit/Device/Discovery.swift` (`PuffcoScanFilter.match`) | Scan everything, match name prefix / service UUID / mfr data in software | 6 | Diag connection events: the match kind and advertised services/mfr bytes for the Proxy |
| Q8 | Firmware version encoding (`/p/sys/fw/ver`, `/p/sys/fw/api`) | `TerpyKit/Device/DeviceInfo.swift` (`FirmwareInfo.decode`) | Accepts ASCII letters, one byte or u32 | 7, 16 | Diag header `Firmware … raw=` |
| Q10 | Pairing prompt on first read; unlock before/after pairing | `App/BLE/` session setup | Works either way | 7 | Whether iOS showed Pair; UNLOCK/SEED frame order in Diag A |
| Q4, Q11 | Operating-state enum on `/p/app/stat/id` | `TerpyKit/Heat/HeatStateMachine.swift`, `TerpyKit/Faceoff/FaceoffSignals.swift` | 0/5/13 idle, 1 off, 2 booting, 3 sleep, 6 select, 7 preheat, 8 active, 9 fade, 10 ready, 11 cooldown, 12 error; others kept as `unknown(n)` | 11, 18–24, 74 (sleep) | Diag header `Operating state raw:`; RX values on `/p/app/stat/id` per phase; any `unknown(n)` |
| Q12 | Time unit for `time` / `btim` | `TerpyKit/Protocol/ValueCodecs.swift` (`TimeUnit`, `TimeUnitLearner`) | float32 seconds (current firmware); slot vote can override | 16, 33, 61 | Diag header `Time unit: learned/default`; slot times match the official app; step 61 writes time too |
| Q17 | WATCH push behaviour in the background (on change vs every period) | `App/Stores/DeviceStore.swift` (`backgroundStateWatch = true`) | Pushes only on change, so Ready/Done wake Terpy without draining battery | 25, 90, 99 | BG log "background state watch armed/failed"; wake-up frequency while idle; Terpy's battery share |
| Q18 | Start confirms within 4 s (optimistic start timeout) | `TerpyKit/Heat/HeatControl.swift` (`startConfirmTimeoutS = 4`) | Proxy reports a heating state < 4 s after mode 7 | 18, 23 | Time from TX `/p/app/mc` = 7 to the first heating `stat/id`; any "Didn't take" while it heated |
| Q19 | Boost delta `btmp` encoding | `TerpyKit/Device/DeviceSession.swift` (`readBoostDeltaF`), slot IO in `TerpyKit/Profiles/SessionAdapters.swift` | °C delta, ×9/5 for °F | 20, 33, 73 | Boost amount vs the official app; raw `btmp` bytes in the first-connect backup; boost write/read-back lines |
| Q20 | Slot / device name padding and read-back | `TerpyKit/Profiles/SessionAdapters.swift` (`SessionSlotIO.readBack(.name)`), `TerpyKit/Device/DeviceInfo.swift` | Trailing zeros trimmed, then exact compare | 29, 33, 71 | "mismatch" / "didn't keep the new value"; raw name bytes on read-back |
| Q2 | Mid-session `/p/app/thc/temp` honoured; `/p/app/tmpo` cap and sign; `/p/app/htr/tcmd` for verification | `TerpyKit/Heat/RampGovernor.swift`, `RampCycleDriver.swift`, `App/Stores/RampStore.swift` | `thc/temp` writes work; after 2 failed verifications fall back to `tmpo`, then stop ramping (cycle continues) | 35, 36 | Diag "governor …" lines; path name on the Heat card; `htr/tcmd` reads vs the written target |
| Q3, Q16 | `/p/app/hcs` switches profile at once; edits need a re-select? | `App/Stores/DeviceStore+Slots.swift` | Select takes effect immediately; no re-select after an edit | 12, 33, 35 | Device shows the new slot within ~1 s; ramp/target after a write matches the new values |
| Q21 | `elap` semantics (does elapsed include preheat?) | `TerpyKit/Heat/RampCycleDriver.swift`, `App/Stores/RampStore.swift`, `App/Stores/HeatStore.swift` | Elapsed counts the heating phase, not preheat | 19, 35 | Ramp log write times vs the graph; curve running early by the preheat length |
| Q6 | Draw sensor `/p/app/led/dif` (and `dia`) scale and rate. **v1.0.1:** the decoder could never decode an int32-encoded value (every small int is also a denormal float, so `dual` called it ambiguous); fixed, and the format is now learned per link. Still open: is it int or float on the Proxy, and do reads return live values or only WATCH pushes (§2.1 B)? | `TerpyKit/Device/DeviceSession.swift` (`readDraw`, `noteDrawBytes`), `TerpyKit/Protocol/ValueCodecs.swift` (`draw`), `TerpyKit/Faceoff/ScoringConfig.swift` | Rest ≈ 0.03, pull 0.1–0.3 of 1.0; 5 Hz sampling is enough | 19, 55, 57, 110–112 | Sensor check screenshot: raw hex, decoded value, format, updates/s, watch pushes; calibration resting level + span |
| Q5 | Lighting colour format: CBOR docs vs `rgbtApi2` on `ltrn/colr` | `TerpyKit/Lighting/ProxyLighting.swift`, `LanternControl.swift` | CBOR; lantern `cmd` bytes other than the toggle round-trip untouched | 44, 47, 48 | Device refuses / ignores colour writes; errno on `ltrn/colr`; lantern state wrong at connect |
| Q5, Q22 | Particle moods: offset-chunked WriteShort (~600 B docs > 512 B ATT) | `TerpyKit/Lighting/LightingIO.swift`, `ParticleMoods.swift` | Chunk at `min(maxPayload, 512) − 3 − overhead`, truncate flag on the first chunk; meaning of states A/B/C | 49 | "too big…" or errno replies; chunk frames; garbage on the device |
| Q23 | Per-phase colour via `ltrn/colr` shows mid-cycle with the lantern off | `TerpyKit/Lighting/LightingModel.swift` (`PhaseLighting.write`) | Proxy shows it | 50 | Colour changes per phase or not; if not, switch target to `hc/N/colr` |
| Q24 | Lantern auto-off time scale | `TerpyKit/Lighting/LanternControl.swift` | uint32 seconds × 200 | 44, 53 | Auto-off setting read-back; lantern turning off at the chosen time |
| Q13 | Backup window: values ≥ 128 B truncated | first-connect backup (`App/Stores/DeviceStore+Slots.swift`) | No path needs offset reads | 7, 16 | Paths flagged `possiblyTruncated` in Diag |
| Q25 | Fault log: one packed `/p/logv/flt/entr` read vs the `begn/end/sel` cursor | `App/Stores/DeviceStore+Settings.swift` (`readDeviceSettings`), `TerpyKit/Care/FaultLog.swift` | One 64 B read, little-endian entries | 70 | One entry only or garbage dates; raw `flt/*` bytes |
| Q26 | `/u/app/lbws` (and other optional rows) gated by firmware | `TerpyKit/Care/DeviceSettingsModels.swift`, `TerpyKit/Protocol/Paths.swift` | Gated on firmware "AV"; a row hides when its read fails | 69 | Row list vs the official app; read errors per path; odometer `/p/app/odom/0/nc` length |
| Q21, Q6 (R6 F1/F2) | Terpy keeps its own hold clock from `reachedTemperature` (no reliance on `elap`; device `tott` is only the hold length, grown by boosts) and one adaptive pull detector (`DrawNormalizer.Config.live`: first-pull span 0.10, adapts after 1 pull, resting-jitter gate, baseline frozen in a pull). Read-only; no new BLE traffic | `TerpyKit/Heat/HoldClock.swift`, `Device/Discovery.swift` (`DashboardState`), `Faceoff/FaceoffSignals.swift`, `Heat/DrawSignalMonitor.swift` | `tott` is the hold length (not preheat + hold); a weak sensor lifts ≥ 0.012 raw on a pull; "flat" = < 0.002 range over 25 samples / 5 s | 200–209 | Dial value at Ready vs profile time; Sensor check capture min/max with and without pulls |
| Q21 (R7) | Read-only per-second capture of device `elap`/`tott`/state/temperature next to Terpy's HoldClock, copyable CSV in Diagnostics; Heat tab shows the device's own remaining time when it differs by more than 5 s. Early-stop fixes (stale-temperature confirm read, link-lost hold clock, queued-stop drop, stop source tag) are Terpy-side and need no device answer | `TerpyKit/Heat/CycleTimingCapture.swift`, `Device/Discovery.swift` (`DashboardState`), `Device/DeviceSession.swift` (`confirmStaleTemperature`), `Heat/StopSource.swift` | `elap` may start at the button press, not at Ready | 240–249 | See the Q21 section below |
| Q27 | Live Activity: background start refused; how long background updates keep going | `App/Background/LiveActivityController.swift`, `App/Background/BackgroundServices.swift` (~30 s background task) | iOS refuses a new Heat Cycle activity from the background; Session activity updates continue on BLE wakes after the ~30 s task | 86, 87, 90 | BG log "live activity: heatCycle refused (background start attempt)" or a start; minute updates stopped in step 90 |
| Q28 | `LiveActivityIntent` Stop/Boost run in Terpy's process while backgrounded | `Extensions/Shared/TerpyIntents.swift`, `Extensions/TerpyWidgets/HeatLiveActivity.swift` | Run via `TerpyRuntime.handler` in the app process | 86, 91, 92 | Heater stops ≤ 2 s; BG log intent lines; Stop/Boost frames in Diag |
| Q29 | App Group rewritten by Sideloadly | `Extensions/Shared/AppGroup.swift` | Profile groups → `ALTAppGroups` → `TerpyAppGroupID`; first writable wins | 85, 89 | "Widgets: Sharing data" vs "App Group missing"; widgets show data |
| Q30 | Safety-pause signal (device pauses mid-cycle) | `TerpyKit/Faceoff/FaceoffSignals.swift`, `FaceoffRound.swift` | Never produced; a pause ends the round via cooldown/idle | 57–59, 66 | Any unexpected `stat/id` value during a round |
| Q7 | Factory default profiles | `App/Stores/DeviceStore+Slots.swift` (restore originals) | First-connect backup = the originals | 7, 42, 75 | First-connect slot values vs the official app's factory set |
| Q14 | Command characteristic accepts write-without-response | `App/BLE/` session | No-response, fall back to with-response | 16 | Write-type lines in Diag; link speed |
| Q15 | Battery / charging encodings (`/p/bat/soc`, `/p/bat/chg/stat`) | `TerpyKit/Device/DeviceSession.swift` (`readBattery`), `TerpyKit/Protocol/ValueCodecs.swift` (`battery`) | `soc` decoded tolerantly (u8, u16, float32 0–1 or 0–100, i32); `chg/stat` first byte ≤ 1 = charging | 10, 79 | Battery % vs the official app; raw `chg/stat` while charging vs not |

Not in this table (tuned from real use, not protocol): faceoff scoring and bot balance (`ScoringConfig.swift`, `BotEngine.swift`), Warm Q-tip timing (`WarmQtipPlanner.swift`), fault-fix wording (`FaultLog.swift`), Control Center `openAppWhenRun` behaviour on iOS 26 (step 94).

## Q21 capture (R7): what it settles, and the early-stop triage

Read-only. Diagnostics > Cycle timing capture records, once a second from cycle start: state, device `elap`, device `tott`, device remaining (`tott - elap`), Terpy HoldClock remaining and chamber temperature. Values come from the normal poll; no new BLE traffic. Copy CSV (or Export log) after a run.

**What the capture settles** (run twice, 30 s and 60 s slots, from a cold start):
1. **Does `elap` include preheat?** `device_elap_s` above 0 during Preheat rows = counted from the button press. Staying 0 until Ready/Active = counted from Ready (the mock's assumption).
2. **Is the device stopping at `tott` from the press?** Compare the row where the state leaves Ready/Active (Fade) with `device_tott_s`: Fade near `tott` seconds after the press = press-based clock (early-stop cause C1 confirmed, device-side). Fade near Ready time + `tott` = hold-based; then the early stop is not the device clock.
3. **Does `tott` equal the slot time or slot time plus preheat?** Compare `device_tott_s` with the slot time shown on the card. Two slot times separate a fixed allowance from a counted-from-press clock.
4. **Is HoldClock right?** `hold_remaining_s` should reach 0 when the device fades if the clock counts from Ready; if the device fades while `hold_remaining_s` is still large, HoldClock overstates the hold and a clamped, owner-approved time-extension control is the follow-up (not built; needs Q2, mid-session `thc/time` writes, confirmed first).
5. Decision rule: if `device_elap_s` > 0 in Preheat and Fade lands near `tott` from the press, Q21 closes as "press-based" and the only fixes are an owner-approved profile-time allowance or the reviewed one-write control. Nothing in the capture writes to the device.

**Triage list for a short session** (from `docs/research/05-early-stop.md`):
- C2 stale temperature (Terpy-side, fixed in R7): "Heater stopped" notice, or "emergency stops >= 1" with "stale confirms N (cleared M)" in the Diagnostics Session line. Now a stop needs a failed high-priority confirm read, and the stale limit is longer while reads time out and is not tripped by one slow tick after a wake.
- C3 link drop (display bug, fixed in R7): dial dropped while the device still glowed. Now the Heat tab keeps counting with "Link lost, device may still be heating"; a reconnect inside about 90 s adopts the clock. Whether the Proxy itself ends a cycle on disconnect is still unknown.
- C4 stray Stop (fixed in R7): the Diagnostics header and connection events name the stop source (Heat card, strip, faceoff, Live Activity, safety, queued, other). A queued Stop is dropped if a cycle began after the tap.
- C1 device clock (device-side, open): none of the above and the device faded near `tott` from the press. Needs the capture.
- Neither of the above and no Terpy stop: the cycle record shows "none from Terpy" as the stop source.

## Confirmed from the official app (report 02) — treated as settled
- Opcode map = MinceWare's (SEED 0x00 … prune 0x27); WATCH params `[handle, period, ackTimeout÷1.25, offset, size]`.
- Brightness `/u/app/ui/lbrt` = uint8 array, value at index [2] (not semantic zones).
- Charge limit `/u/bat/msoc` = float32 %. Times = float32 seconds on current firmware (keyed per firmware api-series).
- Mode codes: 0 power-off, 1 sleep, 2 idle, 5 battery-sweep, 7 start, 8 stop, 9 boost, 10 factory-test (HARD-BLOCK).
- Two generations: Flat (legacy) vs Lorax (modern), gated at firmware ≥ "AB". Proxy = Lorax.
- Hard-block paths: `/p/app/facr`, `/p/htr/tun/*`, `/p/htn/*`, mode 10.

## Owner facts (2026-11-11)
- Device: Puffco Proxy on the **latest firmware** (exact letters unknown until the M3 export). Terpy defaults to the official app's current-firmware encodings (float32 seconds) and keeps runtime detection as the fallback.
- Phone: iPhone 17 Pro Max on the newest iOS (deployment target raised to iOS 26.0).
