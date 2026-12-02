# 05 - Why heat sessions still stop too early (read-only trace)

Scope: every path that can end or shorten a cycle, on Terpy v2.0.0 (main) after R6 HoldClock. No code was edited.
Tags: **[CONFIRMED]** = read in code or tests. **[UNCONFIRMED]** = inferred; needs a device capture.
Paths are relative to the repo root. `TK` = `Packages/TerpyKit/Sources/TerpyKit`.

## 0. Verdict

- Terpy has **one** automatic path that sends Stop (`[8]` to `/p/app/mc`): the safety emergency stop (C2). Every other Stop write is a direct user tap.
- Terpy never writes the session length (`/p/app/thc/time`) or the profile time during a cycle. Start is just `[7]` (section 1). The device's own timer therefore decides when a normal cycle ends.
- The most likely cause is **device-side (C1)**. `elap` probably runs from the button press, so the Proxy fades at `tott` after press, not after Ready. R6 HoldClock only changes what Terpy *displays*, so the owner sees a countdown that outlasts the real heat. **[UNCONFIRMED]**: nobody has captured `elap` through preheat on the real Proxy (PROTOCOL_NOTES Q21 is still open).
- The most likely Terpy-side bug is **C2**: the stale-temperature emergency stop fires after one failed temperature read.
- C3 (link drop) can make a still-heating device look "stopped" in the app.

## 1. How Start is performed

- UI: hold-to-start calls `DeviceStore.startHeat()` (`App/Stores/DeviceStore.swift:666`).
- `startHeat` waits for any pending slot select, then calls `DeviceSession.startHeatCycle` (`TK/Device/DeviceSession.swift:551-563`).
- `startHeatCycle` runs `Interlocks.checkStart`, then writes a single `[7]` to `/p/app/mc` at high priority. It is never retried. It then reads `/p/app/hcs` to learn which slot is heating.
- A slot choice is a separate earlier write: `selectProfile` writes `/p/app/hcs` (`DeviceStore.swift:784`). It is blocked while a cycle runs.
- Start never writes `/p/app/htr/ttag`, `thc/temp`, `thc/time` or `/u/app/hc/N/time`.
  - The Proxy heats the slot's stored temperature and time.
  - Golden vector: `GoldenVectorTests.swift:21-22` pins the mode write to `/p/app/mc`.
- Result: Terpy cannot shorten a cycle through Start. A wrong slot time could only come from an earlier profile edit or ramp slot write, not from the Start press.

## 2. Ranked root-cause candidates

### C1 - Device ends the cycle at `tott` counted from the button press [device-side, UNCONFIRMED; most likely]
- Evidence for:
  - The earlier report was "~10 s at target", which matches a heat-up that is counted inside the profile time.
  - `docs/research/04b-terpy-inventory.md` section 2 ranks this first.
  - MinceWare's curve governor does not trust the device clock: "elapsed = wall clock since preheat completed" and it stops at the planned duration itself (`03-minceware-and-puffsn0w.md:580-581`). It also detects a device-side early end ("ENDED_EARLY", `:583`).
  - `docs/research/02-puffco-official-protocol.md:186` calls `elap`/`tott` only "session clock / length". Nothing documents whether preheat is inside it.
- Evidence against: the mock zeroes `elapsedS` when preheat finishes (`TK/Mock/MockPuffco.swift:397-401`). That is Terpy's own assumption, not device behaviour.
- Why R6 did not fix it: `HoldClock` (`TK/Heat/HoldClock.swift`, `DashboardState.timeRemainingS` at `TK/Device/Discovery.swift:111-120`) is display-only.
  - The Proxy still fades and cools when its own `elap` reaches `tott`.
  - The dial then drops out of Ready/Active early. The owner reads that as "stopped early" even though Terpy sent nothing.
  - `holdDurationS` (`Discovery.swift:87`) prefers the device's `tott`. If `tott` equals the profile time, the countdown length is right but the device ends it earlier than the clock says.
- Terpy-side contributions on the same theory:
  - The ramp driver also runs on `elap` (`TK/Heat/RampCycleDriver.swift:53-55`). If `elap` includes preheat, the curve runs ahead by the preheat length and cools the chamber early.
  - `profile.seconds` is shown as the hold, which may overstate it.
- Fix proposals:
  1. **Read-only, inside guardrails, ship first.** While heating, show the device's own `tott - elap` as "device ends in", next to the HoldClock value, and flag any disagreement. This is honest and adds no BLE traffic (both values are already polled, `DeviceSession.swift:528-529`).
  2. **Reviewed clamped control, only if the capture confirms C1.** At the first Ready/Active sample, if device `elap` at Ready is above about 2 s, write `/p/app/thc/time` once. The target value is `profileTime + elapAtReady`. Rules:
     - Use the existing `setProfileTime`-style path: `policy.clampTimeS` (15-120 s), proven time unit, read-back within +-0.5 s, `DeviceSession.swift:657-668` as the model.
     - One write per cycle, never retried. On read-back failure, restore and log.
     - This never starts heat. It depends on Q2, "are mid-session `thc/time` writes honoured on the Proxy?", which is **[UNCONFIRMED]**.
     - If the sum is clamped (over 120 s), tell the user.
  3. **No in-cycle write at all.** Offer a "heat-up allowance" setting that adds the measured preheat to the slot time before a cycle, through the existing verified, interlocked `setProfileTime`. This is a flash write that changes the owner's profile, so it needs explicit consent.
- Confirm on device:
  - The Diagnostics export should log one line per second from button press to Fade end: state, `elap`, `tott`, temperature, HoldClock remaining, and wall time since press. This is read-only; the values are already polled.
  - Pass/fail: if `elap` is above 0 during Preheat, or the state leaves Ready/Active near `tott - elapAtPress` rather than `tott - elapAtReady`, C1 is confirmed.
  - Run it twice with different slot times (for example 30 s and 60 s) to separate a fixed device allowance from a counted-from-press clock.

### C2 - Terpy's stale-temperature emergency stop [Terpy-side bug, CONFIRMED path, trigger frequency UNCONFIRMED]
- Chain:
  - `DeviceSession.poll` reads the chamber temperature with `try?`, so a failed read just yields `nil` (`DeviceSession.swift:525`).
  - A read retries twice with a 2 s timeout each (`Config.readRetries = 2`, `requestTimeoutS = 2`, `DeviceSession.swift:44-48`). One fully failed temperature read therefore takes up to about 6 s.
  - The state machine raises `.staleTemperature` when no temperature has arrived for over 4 s while the device state is heating (`TK/Heat/HeatStateMachine.swift:279-280`; staleness limit at `:177`).
  - `DeviceSession.ingest` answers by calling `stopHeatCycle()`, three `[8]` writes (`DeviceSession.swift:536-544`, `:592-605`).
  - The emergency repeats at most every 3 s (`HeatStateMachine.swift:178, 269`).
- Triggers (all plausible, none measured):
  - BLE contention. The loop reads six values serially (state, temp, target every 4th tick, draw, `elap`, `tott`) and then sleeps 200 ms (`DeviceStore.swift:415-418`, `DeviceSession.swift:520-533`). Draw or time reads that time out delay the next temperature read.
  - A slow tick after an iOS background wake.
  - A temperature value that fails decoding. `ValueCodec.chamberTemp` rejects an f32 outside -80...520 C and an i32 above 6000 (`TK/Protocol/ValueCodecs.swift:109-116`).
- Tests lock the behaviour in: `HeatCycleTests.swift:158-174` expects a stop about 4 s after the first nil, and `StateMachineTests.swift:68-72` expects it too.
- Observable symptoms:
  - The app shows a "Heater stopped" notice (`TK/Heat/HeatNotices.swift:47-49`).
  - The cycle ends with `endReason == .emergencyStop`.
  - Diagnostics header shows "emergency stops N" (`DeviceStore.swift:849`).
  - The BG log has "EMERGENCY STOP - staleTemperature" (`App/Background/BackgroundServices.swift:149-150`).
- The owner can check this today with no new code: do the Diagnostics export and read those lines.
- Fix (guardrail-safe, no new traffic):
  1. Before stopping on staleness, make one high-priority read-only temperature read with a short timeout. Stop only if that also fails.
  2. Make the stale limit link-aware. Do not count time while the read tick itself is overrunning, or while `consecutiveTimeouts > 0` and the link is failing. The existing 5-timeout path already handles link failure.
  3. Keep over-temperature (600 F) and target-above-limit as the hard stops.
  4. Prefer the temperature WATCH, or drop the lowest-value reads (`elap`/`tott` every Nth tick) while heating. This is a traffic reduction, not an increase.
  5. Add the tick duration and the failing path to the cycle log, so a stop can be traced.
- Whether the stale check is needed at all is a safety decision for the owner. The Proxy's firmware has its own cut-offs **[UNCONFIRMED]**. Do not remove the check; make it harder to trigger by accident.

### C3 - Link drop mid-cycle makes a still-heating device look stopped [Terpy-side perception bug, partly UNCONFIRMED]
- Chain:
  - Five consecutive failed ticks call `handleFailure` (`DeviceStore.swift:455-461`). That calls `session.disconnect()`, `heat.linkEnded()` and `dashboard.markDisconnected()` (`DeviceStore.swift:519-528`).
  - `HeatStore.linkEnded` clears the cycle and elapsed time, parks the record, and resets the optimistic state (`App/Stores/HeatStore.swift:166-181`).
  - The dial and Live Activity fall to idle or disconnected while the device keeps heating.
  - A reconnect inside the 45 s resume window re-joins the cycle (`TK/Heat/CycleRecorder.swift:144, 221`). After that, `DashboardState.joinedMidCycle` means only the device clock is available.
  - `RampStore.step` ends the ramp as "interrupted" on any new session (`App/Stores/RampStore.swift:131`).
- `disconnect()` writes nothing: it cancels the pump and drops the transport (`DeviceSession.swift:202-208`). Terpy does not stop the heater on a drop. **[CONFIRMED]**
- Whether the Proxy itself ends a cycle when its BLE central disconnects is **[UNCONFIRMED]**.
- Fix: keep showing "link lost, device still heating" while `lastDeviceState.isHeating`, and keep the HoldClock running from the last known Ready time. This is display-only. Do not let `linkEnded()` wipe the cycle until the device is seen non-heating or a long timeout passes.
- Confirm: the BG log lines "failed:" and "reconnecting", plus whether the cooldown starts on the device at the same moment.

### C4 - User-initiated Stop paths that fire without the owner meaning to [Terpy-side UX; each is a direct tap]
All of these call `DeviceStore.stopHeat()` (`DeviceStore.swift:693-718`), which sends `[8]` three times, 45 ms apart:
- Heat card stop (`App/Features/Heat/HeatComponents.swift:124, 155, 159`), the cycle strip (`App/Components/CycleStrip.swift:40`), the faceoff Stop button (`App/Features/Faceoff/FaceoffMatchViews.swift:488`), and "Stop heat and leave" (`:35`).
- The Live Activity or widget Stop intent (`App/Background/BackgroundServices.swift:386-393`, via `Extensions/Shared/TerpyIntents.swift`). It runs while backgrounded and can be tapped by accident on the lock screen.
- A queued stop: a Stop tapped while the link was down is replayed on reconnect for up to 60 s (`DeviceStore.swift:108, 720-734`). That can stop a cycle the owner started again, or one that is still running after a reconnect.
- Fix: keep the queued-stop window, but drop it if a new cycle started after the tap (compare cycle start with `queuedStopAt`). Add a "stopped by: card / strip / intent / queued / emergency" tag to the cycle log. No new BLE traffic.

### C5 - Weak candidates
- **`targetAboveLimit` emergency** (`HeatStateMachine.swift:281`). It fires when `/p/app/htr/ttag` reads above `min(590, userMaxF) + 5` = 595 F. `userMaxF` comes from the default `SafetyPolicy` (`DeviceSession.swift:122`, `HeatLimits` max 590). It only trips if a slot, a boost or a ramp offset pushes the target there. Boost is pre-checked against the ceiling (`DeviceSession.swift:614-627`). Low probability, and it would show as an emergency stop.
- **Ramp writes** (`App/Stores/RampStore.swift`, `TK/Heat/RampEngine.swift:239-249`). They write only `thc/temp` and `/p/app/tmpo`, clamped, never a stop and never the time. Ramp cancel and link loss leave the cycle running (`RampStore.swift:131-141, 175-208`). A ramp that cools the target early can feel like a short session but does not end it.
- **Sleep and power-off** (`App/Stores/DeviceStore+Settings.swift:160-167`) are not blocked while heating (only the battery sweep is). They sit behind a confirm in Settings, so they are user-initiated.

## 3. Checked and found clean (no stop, no shortening)

- `OptimisticHeat` start/stop timeouts and reverts (`TK/Heat/HeatControl.swift:100-135`): UI only. `refused()` and the 4 s timeouts change the display and show a toast. They write nothing.
- `startHeat` cancellation (`DeviceStore.swift:677-680`): drops a Start that has not been sent yet. It sends nothing.
- `tearDownSession`, `tearDown`, reconnect, and `sendQueuedStop`: the only Stop in the reconnect path is the queued, user-tapped one in C4.
- Background and foreground changes (`App/Background/BackgroundServices.swift`, `enteredBackground`, `becameActive`): no writes. A background state WATCH only triggers read ticks (`DeviceStore.swift:474-485`).
- `ReloadCountdown` and `MultiDabSession` (`TK/Heat/HeatTimers.swift`): pure timers, "never start heat", never stop.
- Faceoff round and calibration code (`TK/Faceoff/FaceoffRound.swift`, `App/Stores/FaceoffStore.swift`): no direct stop calls, only the user buttons in C4.
- `DeviceSession.send` rejects `.start/.stop/.boost` (`DeviceSession.swift:398-405`). `SafetyPolicy.validateWrite` refuses raw `/p/app/mc` writes outside the heat API (`TK/Device/Safety.swift:106-112`).
- Stop guard (`HeatStateMachine.swift:203-208, 238-239`): after a stop, heating states show as cooldown for 2.5 s, then the device's own state wins. It never sends a write.

## 4. Diagnostics to add before the next device session (read-only, no new BLE traffic)

1. Per-second heat log (state, `elap`, `tott`, temperature, HoldClock remaining, wall time since press and since Ready, last read errors). Settles C1.
2. A cycle-end record with a `stopSource` tag: user card, strip, intent, queued, emergency(reason), device-ended (device left heating with no Terpy stop). The recorder already separates `.stoppedFromTerpy`, `.emergencyStop` and `.completed` (`TK/Heat/CycleRecorder.swift:330`), but not which path or why a `.completed` happened.
3. For each emergency stop: the reason, the time since the last good temperature, the last tick duration, and the diagnostics timeouts at that moment (`DeviceSession.Diagnostics`).
4. Link events with timestamps next to the cycle timeline (C3).

## 5. Fast triage for the owner's next failed session

- "Heater stopped" notice or "emergency stops >= 1" in the Diagnostics header: C2.
- The dial dropped to idle or disconnected while the device still glowed: C3.
- Neither, and the device faded near `tott` counted from the button press: C1 (device-side).
- A Stop was tapped or fired from the lock screen: C4.
