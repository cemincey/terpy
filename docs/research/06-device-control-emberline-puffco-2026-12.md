# 06 — How Emberline and other controllers drive the device (2026-12-10)

Why: the owner reported that Terpy "will usually heat to some random or older temperature" while
Emberline works on the same Proxy. Report 01 covered Emberline's product only and skipped device
control on purpose. This report covers the device side, plus what other public Puffco controllers
and Puffco's own pages add.

Method: static reading only. Emberline `index.html` at HEAD `5857525` (2026-12-07), shallow clone,
never executed. The repo has **no license file**, so nothing is copied; behaviour, paths and
constants are described so Terpy's own code can follow the same sequence. Key material is not
recorded anywhere. Tags: CONFIRMED (read in source, line given), INFERRED, UNVERIFIED (secondhand).

## 1. Heat start — the finding that matters

| Step | Emberline (`#bStart`, L6871; also L9025, L9694, L10181) | Terpy before R16 |
|---|---|---|
| 1 | write `/p/app/hcs` = `[slot]`, wait for the ack | — |
| 2 | write `/p/app/mc` = `[7]` | write `/p/app/mc` = `[7]` |

- CONFIRMED: no temperature is written at Start. The temperature is already in the slot.
- CONFIRMED: no temporary or override profile. `/p/app/thc/*` is only used for lights.
- CONFIRMED: `saveProfile` (L4468–4485) writes name → temp → time → boost temp/time → vapor level →
  colours, and **finishes by writing `hcs` = `[N]` again when N is the active slot**.
- INFERRED: the re-select is what makes the device reload the slot into the copy it heats from.
  puffsn0w does the same after an idle temperature write (report 03, L514).
- CONFIRMED, second source: `magikh0e/puffco-peak-control` `startHeatCycle(i)` writes
  `selectedHeatCycle` = i, then `modeCmd` = 7. The code comment in Emberline says this mirrors the
  official app.
- CONFIRMED: every command goes through one strict FIFO queue, each waiting for a reply with status
  0 before the next is sent (L2586). Nothing can overtake anything else.

**Why Terpy heated the wrong temperature** (all three fixed in R16):
1. Start was sent alone, so the device heated what it latched at its last select.
2. The active slot was read on connect and after a cycle only. A profile changed with the device
   button, or by another app while Terpy was away, left a stale profile on the dial.
3. No slot write was followed by a re-select, so an edit could keep heating the old values.
4. `readActiveProfile` clamped any value above 3 to slot 4. `ha-puffco-peak` v0.1.4 documents a
   "Temp" selection outside the four slots; Terpy showed slot 4's temperature for it.

## 2. Mid-cycle changes (Emberline, CONFIRMED)

- Temperature ±5 °F (`adjustLive`, L7925–7937): read `/p/app/tmpo`, compute the new offset, write
  it. `tmpo` is a **delta on top of the profile temperature**, not an absolute target. Clamp
  400–644 °F total; refuse above 150 °C of offset.
- Time ±10 s (L7940–7947): same on `/p/app/timo`; total kept within 15–180 s.
- Boost: Peak sends `mc` = 9. On a Proxy it adds the profile's boost values to running totals and
  writes them to `tmpo` / `timo` (L4449–4455).
- Terpy status: not built. The owner excluded mid-cycle override from R15; it needs a decision.

## 3. Encodings and detection (Emberline, CONFIRMED L2607–2643, L3828–3843)

- Series from `/p/sys/fw/api`: upper 16 bits = 1 means Proxy. Fallbacks: raw temperature bytes,
  then the device name.
- Peak Pro: float32 LE. **Proxy: int32 LE, scaled** — temp/btmp/tcmd ×10, time/btim/elap/tott ×200,
  tmpo ×10, timo ×200, intn ×256, battery ×100. On writes it uses int32 for every value on a Proxy.
- Terpy detects the format from the value already stored and learns the time unit by vote, so it
  writes the same bytes; its Lorax fallback when the vote is inconclusive is float32 seconds
  [UNCONFIRMED on the Proxy — check `Time unit: learned` in the Diagnostics header].
- Stop on a Proxy: `mc` = 8, then 100 ms later `mc` = 2 (L4460). Terpy sends 8 three times.

## 4. Connection and state (Emberline, CONFIRMED)

- Attach order (L2537–2551): connect → service → read the version characteristic (triggers
  bonding, 25 s allowed first time) → command and reply characteristics → notifications → unlock.
  One retry on a failed first attach (disconnect, wait, 700 ms, again; L3164–3173).
- After unlock (L3216–3235): series, then `stat/id`, `hcs`, `bat/soc`, **then go live**. Profiles,
  device info and the slow poll load in the background. Cached profiles show at once. This is why
  it feels fast.
- Polling only, no data notifications: `stat/id` every 450 ms; the rest every 3rd tick while idle;
  a slow poll every 14th tick (chamber, battery, charge state/ETA, odometer, dabs per day, stealth).
- `hcs` is part of the poll. After a slot change made in the app the device's answer is ignored for
  1.5 s so the UI does not flip back (L3910).
- Reconnect: 6 tries (0.6 / 1 / 1.8 / 3 / 4.5 / 6 s), then every 20 s for 30 min.
- States: 4 sleep, 5 idle, 6 selecting, 7 preheating, 8 ready, 9 fading (L2482).
- Remaining time = `tott − elap`, with elapsed resetting at each phase change (L3899–3908). This
  agrees with Terpy's own hold clock (R5 F1).

## 5. Hit detection (Emberline, CONFIRMED L3426–3491)

- Proxy: `/p/app/led/dif` every 160 ms in states 7–8; `/p/app/led/dia` once a second and a 0 there
  zeroes the reading. Hit at ≥ 0.90, ends below 0.88, timestamps corrected −550 ms / −600 ms.
- Older Peaks: heater duty `/p/htr/duty` averaged over 4 samples (start ≥ 50 %, end < 42 %, 1 s).
- Terpy already samples faster (50 ms) and learns a per-cycle floor (R11–R13). No change needed.

## 6. App shape (Emberline, CONFIRMED L1995–2023, L2190–2194)

- Tabs: Session · Profiles · Stats · Social · Settings. Lights is a sub-view.
- Session: one gauge (target, state, timer, hit line), **profile chips on the screen (one tap
  selects)**, ±5° / ±10 s during a session, Start / Boost / Stop. Start is one tap and connects
  first if needed.
- Profiles: sliders for name, temperature, time, boost, vapor and colour, one Save per slot.

## 7. Other public controllers and Puffco's own pages

- `magikh0e/puffco-peak-control` (CONFIRMED): select-then-start; stop = 8 then 2; commands time out
  unless the link is bonded and encrypted; one connection at a time.
- `magikh0e/ha-puffco-peak` v0.1.4 (CONFIRMED): the "Temp" selection; do not fall back to a slot.
- `Fr0st3h/PuffcoBLE` (CONFIRMED): chamber type enum, charge source/state enums, show-battery mode.
- `Jen88uk/melt-linux` (CONFIRMED README): a device renamed in the official app may stop
  advertising the default name; find it by manufacturer data. Its `protocol.js` path names
  (`/p/app/hcp`, decicelsius everywhere) contradict report 02 — treat as unreliable.
- `SoyMilkIsOk/puffco-py` (UNVERIFIED paths): path names do not match report 02.
- Puffco (CONFIRMED, puffco.com Proxy support): light codes — 3 white flashes = no chamber;
  red-white-red-white = chamber connection error; solid red 5 s = overheat. About 15 dabs per
  charge. "Don't heat up more than 4 times consecutively."
- Puffco 2026: Proxy Core and a new Hot Knife (2026-03-19); the app page lists no dated app changes.
- User complaints (UNVERIFIED, reviews only): cannot adjust temperature mid-session; the countdown
  and the real heat disagree; app lag and reconnect trouble.

## 8. What Terpy should take from this

Built in R16: select-then-start, re-select after an edit, the idle slot poll with a 1.5 s hold,
unknown selections no longer shown as slot 4.

Candidates, in order of value (each needs the owner's go-ahead; see STATUS):
1. Profile chips and a direct temperature control on the Dab screen (no review sheet for a
   temperature/time change inside the caps).
2. Go live before the profile reads finish; show cached profiles at once.
3. Mid-cycle ±5 °F / ±10 s through `tmpo` / `timo`, clamped.
4. Vapor level per profile (`intn`: 0 / 0.5 / 1 / 1.5).
5. Chamber-missing check before Start (`/p/htr/chmt` = 0), matching Puffco's light code.
6. Battery detail (voltage, time to full) and the device's own dabs-per-day / dabs-left estimates.
7. The Proxy stop tail (`mc` = 2 after 8).

Refused, unchanged: accounts, leaderboards, premium, tokens (D5/D8); firmware, reset, heater
tuning (§12.1).
