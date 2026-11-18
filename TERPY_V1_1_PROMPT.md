---
title: Terpy — v1.1 Build Prompt (Stability, Sage + Grandaddy Purp, Moments, Progression, The House)
version: 1.0
date: 2026-11-18
owner: the owner
extends: TERPY_MASTER_PROMPT.md (v1.0, 2026-11-09)
status: ready for N1
---

# Terpy — v1.1 Build Prompt

> **How to start:** open Claude Code in `<local path>` and say: *"Read TERPY_V1_1_PROMPT.md and docs/STATUS.md, then run milestone N1."* (Later sessions: N2 … N5.)
>
> This file **extends** `TERPY_MASTER_PROMPT.md`. Everything there still applies (working rules §0, architecture §5, protocol §6, guardrails §12) unless a section here says it amends it. Where the two disagree, this file wins; where this file is silent, the master prompt decides.

---

## 0. Where things stand (2026-11-18)

- v1.0.0 (M0–M10) is built and on `main` (`1f185f2`). 372 TerpyKit tests pass on Windows.
- **Terpy has now run on the owner's real Proxy and mostly works:** it connects, heats, stops and shows temperature. The full on-device script (`docs/ON_DEVICE_TESTS.md`, steps 1–109; 105–109 were appended later, so the file is not in numeric order) has not been run and no diagnostics export has been sent yet.
- **Known broken on the device (owner report):** the draw meter shows nothing, on both the Heat tab (`DrawMeter`) and the faceoff Rip Meter. Cause not confirmed (§2.1).
- A read-through audit on 2026-11-18 produced the fix list in §2. Those items are **findings from reading the code, not reproduced bugs.** Each one must be confirmed (a failing test, or a traced code path you state in the commit message) before it is "fixed". If a finding turns out wrong, say so in `docs/DECISIONS.md` and drop it.
- The audit found **no path where heat starts without a tap.** Keep it that way.
- Tag `v1.0.0` still points at the failed build `c292488`. Leave that tag alone; the next release is `v1.0.1` from N1 (the owner approves the tag push).

### Working rules that change for v1.1

1. **One milestone (N1–N5) per session**, same close-out as master §0.5, same `docs/STATUS.md` hand-forward.
2. **Subagents are allowed** (amends master §0.11), under the owner's global rules in `~/.claude/CLAUDE.md`: state provider, model and effort for each one; at most 3 heavy agents per task; parallel coding only for pieces that touch different files, each in its own worktree, followed by one integration pass and one cross-provider review.
3. **macOS minutes are scarce.** `swift test` on Windows first, then the CI `kit` job, then one IPA build per milestone. The screenshot workflow costs about 11–12 macOS minutes a run: budget **one screenshot run in N2 and one in N3**, none elsewhere unless the owner asks.
4. **New logic goes in TerpyKit** whenever it has no UI or CoreBluetooth in it: decoders, economy, odds, RNG, XP, achievements, streaks, quests. It must be deterministic (inject `TerpyClock`, seed every random choice) and unit-tested on Windows.
5. **Every new on-device behaviour gets numbered steps** appended to `docs/ON_DEVICE_TESTS.md` (current last step: 109).

---

## 1. Locked decisions (owner, 2026-11-18)

| # | Decision | Consequence |
|---|---|---|
| V1 | Two new themes: **Sage** and **Grandaddy Purp**. Both **dark only**. | Five themes total. Both are glass-family themes (§3). |
| V2 | **Play-money gambling is in:** faceoff wagers and prop bets, a capsule machine / prize wheel for cosmetics, slots, scratch-offs. | One coin, **Terps**. No real money, no purchases, no ads, no cash value, ever (§6). |
| V3 | **Coins and XP come from technique and cadence only:** Rip Scores, match results, care tasks, the once-a-day challenge, weekly quests. **Never from the number of dabs.** | Master §12.2 ("gamifies technique, not consumption") stays as written. §7 lists what must never be rewarded. |
| V4 | **Sound effects on by default, with one Settings switch.** Generated in code. | No licensed or bundled audio files. Respects the silent switch (§4.3). |
| V5 | Order: **N1 Stability → N2 Themes → N3 Moments and sound → N4 Progression → N5 The House.** | Fixes ship first as v1.0.1. |
| V6 | Still true: budget $0, Windows-only, sideloaded, no backend, no accounts. | Nothing here needs a server. |

**Builder's calls already made in this document** (not decided by the owner; change them if you have a reason and log it): every number in §5–§6 (prices, odds, caps, XP curve), the odds model and the "first three matches a day pay" rule, which care tasks pay, the free daily pull / weekly spin / stipend, keeping the Tagged "T" as the default icon, the exact palettes in §3, the achievement list in §5.3, the cosmetic catalog size, file names for new modules.

---

## 2. N1 — Stability (ships as v1.0.1)

**Done when:** every item below is fixed with a test or dropped with a recorded reason; `swift test` passes on Windows and the CI `kit` job is green; one IPA builds; the owner runs the new 10-minute smoke test (§2.5) and the draw meter moves on the real Proxy.

### 2.1 Draw meter (owner-reported, real device, both meters)

Both meters share one read path: `DeviceSession.poll` → `readDraw()` (`Packages/TerpyKit/Sources/TerpyKit/Device/DeviceSession.swift:432`) → `ValueCodec.dual(_, scale: 4096, plausible: -0.5...8)` (`Protocol/ValueCodecs.swift:60`). The failure is silent because `poll` uses `try?` and both meters render 0 when the value is nil.

Two candidates. **Get the owner's diagnostics export first** (Settings → Advanced → Diagnostics → Export log, taken right after a heat cycle with a few pulls) and read the real `/p/app/led/dif` frames before choosing.

- **A. Decoder.** `dual` returns nil when both the int32÷scale and the float32 readings look plausible. For a range that includes zero, *every* small non-zero integer is also a tiny positive float (a denormal), so integer-encoded draw values can never decode. `chamberTemp` in the same file already guards this with `abs(f) >= 0.001`; `dual` does not. The golden test `GoldenVectorTests.swift:124` currently asserts the nil. Fix direction: treat a non-zero float with magnitude below a small epsilon as not plausible, and remember the detected format per path (the codebase already has `FormatCache`) so later ambiguous frames decode the same way. Add golden vectors from the owner's real frames.
- **B. Delivery.** The Proxy may publish `led/dif` only through WATCH notifications and return a constant or empty value on direct reads (research table: "R (watch)"). If the export shows reads returning zero, 1–3 bytes, or an error while the device is being drawn on, switch the draw value to a WATCH subscription held while a cycle is running, feeding `latestDrawRaw` and the recorder; keep the read as a fallback.

Whichever it is:
- Add a **Sensor check** screen under Settings → Advanced → Diagnostics: live raw bytes of `led/dif` (hex), the decoded value, the detected format, the normalizer's baseline/span/level, updates per second, and a "no reading" state with the last error. This is how the owner confirms the fix and how the next sensor problem gets diagnosed without a build.
- Both meters show a visible **"No draw reading"** state (icon + text, not an empty bar) when the value has been nil for more than 2 s during a cycle.
- Answer Q6 in `docs/PROTOCOL_NOTES.md` (scale, resting level, pull range, rate) from the real frames and retune `DrawNormalizer.Config` defaults if they are off.

### 2.2 Connection and safety (confirm, then fix)

| # | Finding | Where | Required outcome |
|---|---|---|---|
| S1 | Each reconnect builds a new `DeviceSession` on the same cached transport; the old session's pump task keeps reading the shared event stream and is never cancelled. Replies get split between sessions ("Start refused" while the device heats), `.disconnected` can be swallowed, sessions leak. | `DeviceSession.swift:179-182, 286-292`; `DeviceStore.swift:315`; `BLECentral.swift:65-73`; `CoreBluetoothTransport.swift:46` | `disconnect()` cancels the pump and it exits; one live consumer per transport, enforced; test with `MockTransport`: connect → drop → reconnect ×5, every reply reaches the live session, old sessions deallocate. |
| S2 | A stale session can cancel the peripheral after a newer connect started (`handleFailure` disconnects before its generation check; `pollTick`'s catch has no generation check; `tearDownSession` fires an unawaited disconnect). Triggered by Retry and by `restoreOriginalProfiles()` calling `retry()` while connected. | `DeviceStore.swift:389-390, 442-445, 551`; `DeviceStore+Settings.swift:213` | Generation is checked before any disconnect; teardown is awaited before the next connect begins. |
| S3 | After a drop during unlock, transport calls throw `.notSupported("… missing")`, which `handleFailure` treats as permanent "legacy firmware" and stops reconnecting. | `CoreBluetoothTransport.swift:91-92, 118-131, 164`; `DeviceSession.swift:159-163`; `DeviceStore.swift:458-461` | "Characteristic missing because we are disconnected" maps to a link-lost error and reconnects; only a completed discovery with no Lorax service is "unsupported". |
| S4 | `stopHeatCycle` arms the 2.5 s stop guard before sending, so a Stop that fails is still recorded as stopped; the still-heating device is then detected as a new device-button cycle, `RampStore` re-arms on it, and over-temp/stale-temp checks are skipped during the guard. | `DeviceSession.swift:504-505`; `HeatStateMachine.swift:218, 236-239`; `CycleRecorder.swift:211`; `RampStore.swift:86, 104` | The guard arms only after a stop write is acknowledged. A failed Stop keeps showing the existing "press the device button" toast (`HeatStore.stopFailed`, already built) and the cycle stays one cycle. No ramp re-arms on a cycle the owner tried to stop. Safety checks never pause. |
| S5 | Start goes through the high-priority lane and can overtake a queued `selectProfile`, heating the previous slot while the card shows the new one. | `DeviceSession.swift:186-201, 499`; `DeviceInfo.swift:233`; `DeviceStore.swift:654-667`; `BackgroundViews.swift:104-117` | Start waits for any pending slot select to finish (or fail) and then re-reads the active slot; the confirmation shows what will actually heat. |
| S6 | `stopHeat()` returns silently when there is no session (reconnect backoff, up to 15 s, mid-cycle). | `DeviceStore.swift:591-593` | Stop always responds: it queues for the reconnect and tells the owner to use the device button meanwhile. |
| S7 | `restoreOriginalProfiles` checks `heaterF <= 480`, but `heaterF` is 0 when the temperature is unknown, and it skips `Interlocks.checkProfileWrite`. | `DeviceStore+Settings.swift:180-181`; `DeviceStore.swift:145` | Same interlock as slot sync; unknown temperature blocks the write. |
| S8 | A Bluetooth power-off/reset never reaches `DeviceStore`; the link shows Connected until five poll timeouts. | `ConnectionManager.swift:123-137` | Central state changes mark the link down at once. |

### 2.3 Wrong behaviour (confirm, then fix)

| # | Finding | Where | Required outcome |
|---|---|---|---|
| B1 | Bot's Rules: `confirmPresetLoad` takes the "previous" values from an older restore offer, possibly another slot; "Restore my profile" can then write slot 1's values into slot 2. | `FaceoffStore.swift:304-313, 321-333, 586` | The restore record stores slot + values at the moment of each load and restores only that slot; a second load on another slot keeps both records. |
| B2 | A due cleaning or part reminder is planned with an immediate trigger and re-planned on every foreground and care edit, so it re-fires each time the app opens. | `CareStore.swift:140-166`; `ReminderScheduler.swift:96-98, 128-136`; `SettingsStore.swift:264-266` | One notification per due item until it is logged or snoozed. |
| B3 | Removing a part leaves its pending notification scheduled. | `CareStore.swift:95-98, 153`; `ReminderScheduler.swift:151-153` | IDs to clear are computed before removal. |
| B4 | Background: after cancelling a live link the peripheral is `.disconnecting`, so `pendingConnect` (which requires `.disconnected`) arms nothing. | `DeviceStore.swift:444, 471-474`; `BLECentral.swift:90` | Pending connect is armed from `didDisconnect`. |
| B5 | The background state WATCH is armed only in `scenePhaseChanged`; a reconnect while backgrounded never re-arms it, so background recording and Ready/Done notifications stop. | `DeviceStore.swift:255-261, 324-347, 418-440` | Re-arm after every successful connect while backgrounded. |
| B6 | A mid-cycle reconnect saves a `linkLost` record and then opens a second record for the same physical cycle; both can count. | `HeatStore.swift:136-137`; `CycleRecorder.swift:207-217`; `HeatStateMachine.swift:226` | A reconnect that finds the device still heating within a short window resumes the same record. |
| B7 | `RampStore.begin()` checks `phase.isRunning` (true in cooldown) after an await, and can install a stale driver that then ramps the next cycle with the old curve. | `RampStore.swift:99-117` | Re-check "still heating, same cycle" after the await. |
| B8 | `RampStore.cancel()` races an in-flight `step()`; the boost offset `/p/app/tmpo` can stay on for the rest of the cycle. | `RampStore.swift:120-139, 170-184` | Cancel waits for the step, then always clears the offset and verifies it. |
| B9 | Restore/Reset write the faceoff archive on disk, but the live store keeps its in-memory rating/progress and overwrites the file after the next match. | `BackupStore.swift:57-64, 340-341`; `FaceoffStore.swift:556-558` | Restore and Reset reload the live faceoff store (as already done for profiles). |
| B10 | App backup round-trip drops `possiblyTruncated`, `missing`, `intn` and the serial from the first-connect backup; a later "Restore originals" can write truncated colour blobs. | `BackupStore.swift:107-132`; `DeviceStore+Settings.swift:199` | The device backup round-trips byte-exact; a backup-schema migration plus test. |
| B11 | Orphaned Live Activities after a kill mid-cycle or mid-match. | `LiveActivityController.swift:52-61, 109-113, 180` | On launch, end any adopted activity that has no running cycle/match. |
| B12 | Demo cycles count in the real widgets' Today and Last session. | `BackgroundCycleLog.swift:46-51`; `BackgroundServices.swift:246` | Widgets filter out demo cycles (unless Demo mode is on). |

### 2.4 UX fixes

| # | Finding | Where | Required outcome |
|---|---|---|---|
| U1 | Home's Today strip opens `StatsPlaceholderView`, a leftover with hard-coded numbers. | `HomeView.swift:69-74, 373-382` | It opens the real `StatsView`; delete the placeholder. |
| U2 | The strip is labelled "Today" but shows the all-time best Rip Score and lifetime W–L. | `HomeView.swift` (`TodayStrip`); `FaceoffStore.swift:224` | Label what is shown, or show today's values. |
| U3 | Haptics **Off** still buzzes: `Haptics.tick` / `Haptics.selection` are static helpers that never read the setting. `CareStore.swift:211` and `DeviceStore+Slots.swift:209, 213` call the generators directly. | `TCard.swift:120-132`; callers in `Controls.swift`, `TTabBar.swift`, `TDial.swift`, `HeatComponents.swift`, `LightsView.swift`, `OnboardingView.swift` | One haptics service that reads the setting; no direct generator calls anywhere else (add a grep check to the close-out). **Full** gets its real meaning in N3. |
| U4 | Stats and Care are reachable only through Settings. | `SettingsView.swift:18-20` | Both get an entry on Home (Stats from the Today strip; Care as a due-items row that appears when something is due). |
| U5 | The Lights tab, when disconnected, only disables controls. | `LightsView.swift:62-76` | Same Retry / Demo actions Home offers; errors get a retry. |
| U6 | The three faceoff unlock kinds that do nothing (`.accentColor`, `.lightingPreset`, `.appIcon`) keep being announced. | `FaceoffMatchViews.swift:559-573`; `FaceoffTrophyShelfView.swift:48-62`; `FaceoffComponents.swift:335-336` | N1: stop printing raw slugs/hex; say "arrives in an update" on those rows. They become usable in N4 (§5.4). |

### 2.5 Release and test

- Add **`docs/SMOKE_TEST.md`**: a 10-minute, about 15-step subset of the on-device script (launch → reconnect → start/stop → draw meter moves → one faceoff round → lights write → background Ready notification → export diagnostics). The owner runs this after every release; the 104-step script stays for major versions.
- Investigate the CI `App build` job that was cancelled at about 15 minutes with no log on 2026-11-13 (runs 43481022427, 43483589922); fix the timeout or remove the duplicate job if `ipa.yml` is the real compile gate. Record which.
- `MARKETING_VERSION` 1.0.1. Tag `v1.0.1` only after the owner says so.

---

## 3. N2 — Themes: Sage and Grandaddy Purp

**Done when:** both themes are selectable in onboarding and Settings, every screen renders correctly in them, the single N2 screenshot run has been downloaded and inspected by you (contrast, clipping, largest Dynamic Type, Reduce Transparency), and `docs/THEMES.md` matches the code.

### 3.1 Theme engine changes (do these first)

The system has three hard-wired special cases that a fourth and fifth theme would break. Remove them by adding tokens, so no feature view ever asks "which theme is this?".

| Today | Change to |
|---|---|
| `ThemeID.supportsLight { self != .tagged }`, `id == .tagged` in both pickers (`Theme.swift:29`, `OnboardingView.swift` ~180, `SettingsView.swift` ~192), and `AppModel.swift:137` (`if themeID == .tagged { return .dark }`, the check that actually forces dark mode) | `supportsLight` per theme, used in all four places; Sage, Grandaddy Purp and Tagged return false. Miss the `AppModel` one and the new themes render in light mode. |
| `TDial.swift:30` vapor wisps and `:178` glow only when `theme.id == .glassware` | New tokens: `ambient: AmbientEffect` (`.none, .vapor, .leaves, .neon`) and `glow: ThemeGlow?` (colour, radius, opacity). |
| `Backdrop.swift:10-14` `switch theme.id` | `backdrop: BackdropStyle` token (`.mesh(colors), .flat, .wall, .canopy, .void`). |
| Win burst gated on `theme.decorated` (`FaceoffMatchViews.swift:417, 525`), so only Tagged celebrates | `celebration: CelebrationStyle` token (`.embers, .clayPop, .spray, .leaves, .neonPulse`); the burst view itself is built in N3, N2 only adds the token and keeps Tagged's spray working. |
| Titles always sans (or Tagged's bundled face) | Sage sets `display`/`title`/`celebration` with `.serif` design (system New York). No new bundled fonts. |
| Settings theme picker = three colour dots (`SettingsView.swift:183-232`) | Reuse onboarding's live preview tile (real mini dial, backdrop, surface) in a 2-column grid; five tiles must fit and scroll in both places. |
| Widgets and Live Activities use fixed ember/ice colours (`TerpyWidgetsBundle.swift:17-50`) | Write the chosen theme's widget palette (background, text, accent, accent2 as hex) into the App Group snapshot; the extension reads it and falls back to today's colours. |

Also: unknown `themeID` strings already fall back to Glassware; keep that, and add `ThemeID` cases `sage` and `grandaddyPurp` (display names "Sage" and "Grandaddy Purp"). Update `UITests/TerpyScreenshots` to cover five themes while staying inside one run (dark-only themes halve their matrix).

Both new themes use `SurfaceStyle.glass` (Liquid Glass with a theme tint; solid `surface` under Reduce Transparency), so `Surfaces.swift`, `Controls.swift` and `TTabBar.swift` need only the glow/bevel additions below.

### 3.2 Sage — dark only

Concept: a greenhouse at dusk. Frosted glass over deep moss with soft leaf shadows; quiet, slow, editorial.

| Token | Value |
|---|---|
| background / backgroundAlt | `#18211B` / `#1F2B23` |
| backdrop | `.canopy`: mesh of `#121A15`, `#2E4034`, `#36503C` (lightest allowed), plus 3–4 **procedural** leaf silhouettes (SwiftUI `Path`, blur 30–40 pt, about 25 % opacity) swaying on a 40 s loop; static under Reduce Motion and in screenshots. No photos, no stock art (master §8.1). |
| surface / surfaceRaised (Reduce Transparency) | `#243028` / `#2D3B31` |
| glass | `Glass.regular` tinted Sage at about 10 %, 1 pt rim `white @ 22 %` |
| textPrimary / textSecondary | `#F1F4EC` / `#B4C2B0` |
| accent (Sage, fills) / accentText / onAccent | `#B9D3A0` / `#B9D3A0` / `#16210F` |
| accent2 (Dew) | `#E6DDB8` |
| heat gradient | `#A8D5BA` → `#E3E6A1` → `#F0B45E` → `#E2704A` |
| success / warning / danger | `#8FD694` / `#F0C05A` / `#F08A7B` |
| type | titles and celebration numerals in system serif (New York); body SF Pro; numerals SF Pro Rounded, monospaced digits |
| shape | cards 28 pt, controls 18 pt, capsule buttons, hairline strokes |
| motion / haptic | spring 0.45 / 0.85; soft |
| ambient / glow / celebration | `.leaves` (a few drifting specks above the dial while heating, ≤ 20 particles) / none / `.leaves` |
| primary button | pale Sage capsule with dark text and a trailing arrow glyph where it navigates (as in the owner's reference) |

Contrast (computed 2026-11-18): text 12.4, secondary 7.4, accent 8.4 on `#243028`; onAccent on Sage 10.2; text 10.6 and secondary 6.3 on raised; danger 5.6. Secondary text over the *lightest* canopy patch computes to about 4.1 at `#3F5A45`, which is why the mesh is capped at `#36503C`; verify on the screenshots.

### 3.3 Grandaddy Purp — dark only

Concept: smoked glass slabs floating in the dark, lit from inside by violet. Monochrome purple; depth comes from bevels and glow, not from extra colours.

| Token | Value |
|---|---|
| background / backgroundAlt | `#07050D` / `#0E0A18` |
| backdrop | `.void`: mesh of `#07050D`, `#1A0F33`, `#2A1458`, very slow drift (45 s); static under Reduce Motion |
| surface / surfaceRaised (Reduce Transparency) | `#151022` / `#1E1730` |
| glass | `Glass.regular` tinted violet at about 14 %, plus a **bevel**: 1.5 pt top-left edge gradient `white @ 35 % → 5 %` and a soft inner shadow on the bottom edge |
| textPrimary / textSecondary | `#F3EEFF` / `#B3A8CC` |
| accent (Purp, fills) / accentText / onAccent | `#8A46FF` / `#C4A1FF` / `#FFFFFF` |
| accent2 (Frost) | `#D6C4FF` |
| heat gradient | `#5B8CFF` → `#8A46FF` → `#E05CFF` → `#FF5C8A` |
| success / warning / danger | `#6EE7A8` / `#FFC857` / `#FF7A90` |
| glow | accent, radius 18, opacity 0.55 on: the selected tab, selected chips/segments, the primary button, toggles that are on, the slider thumb, and the dial's filled arc and head while a cycle runs. Halve it under Increase Contrast. **Glow is never the only sign of state** (keep the ring/check/weight changes the other themes use). |
| type | SF Pro; numerals SF Pro Rounded semibold, monospaced digits |
| shape | cards 26 pt, controls 18 pt, capsule buttons |
| motion / haptic | spring 0.30 / 0.75; soft |
| ambient / celebration | `.neon` (the dial's glow breathes with the heater while heating) / `.neonPulse` |
| pressed state | sinks 2 pt and the glow dims; no device-motion parallax (battery) |

Contrast (computed 2026-11-18): text 16.4, secondary 8.3, accentText 8.8 on `#151022`; white on `#8A46FF` 4.8 (do **not** lighten the fill: white on `#9B5CFF` is only 3.9); text 13.8 and secondary 7.0 over the brightest mesh colour.

### 3.4 App icons

- The Tagged "T" (`AppIcon.appiconset`, a single committed `AppIcon-1024.png`; there is no generator in the repo) **stays the primary icon.**
- Add two alternates: Sage = frosted leaf-drop on moss; Grandaddy Purp = violet glass drop with glow. Draw them as vectors (an SVG or a small drawing script committed under `scripts/`, exported to 1024 px); no AI-generated or stock art (master §8.1).
- Wire them through alternate app icons (asset catalog alternates + `setAlternateIconName`) and set `appIconName` for the two new themes. Glassware and Soft Clay keep `nil` (the primary) in N2; their own icons (master §8.2–8.3) are optional and can wait.
- Settings switch "Match icon to theme" (default off, because iOS shows an alert on every icon change). This is also the mechanism N4 uses for unlockable icons.

---

## 4. N3 — Moments, haptics and sound

**Done when:** every moment in §4.1 fires in all five themes in Demo mode, the one N3 screenshot run is inspected, Haptics Off/Subtle/Full and the Sound switch all behave as described, and the owner has run the new device steps.

### 4.1 Moments

Each moment is one small, skippable sequence built from the theme's `celebration` token. All of them: respect Reduce Motion (fade only), never block Stop, never cover the dial's temperature during a running cycle, and are dismissable with one tap.

| Moment | Today | Build |
|---|---|---|
| **Ready** (chamber reaches temperature) | toast + success haptic | Dial bloom: the ring flashes to full brightness and settles, the head pulses once; Ready chime; Full-level haptic pattern. |
| **Cycle complete** | nothing, unless it didn't count | Recap card on Home/Heat when the app is active: time at temperature, peak, pulls, average draw steadiness, and a "new best" line when it applies (information only: a solo cycle never pays XP or Terps). Auto-dismisses after 8 s. Neutral wording, no totals for the day. |
| **Score reveal** (round result) | static numbers | Count-up of your Rip Score with the five component bars filling in turn, then the bot's, then the winner stamp. About 3 s total, tap to skip. |
| **Round won / match won** | haptic; burst on Tagged only | The theme's celebration effect, sized by importance (round < match). |
| **Rank up** | a badge like any other | Full-screen takeover: old rank → new rank, celebration effect, a line of copy, one Continue button. |
| **Trophy earned** (first win over a bot) | appears on the shelf | Reveal card on the match result: the bot's emblem, "Trophy earned", and what it unlocked. |
| **Personal best** | not detected | Detect new bests (best round score overall, per bot, per mode; best steadiness; longest clean streak of rounds with no ease-off warning) in TerpyKit and call them out on the result screens. |
| **Ladder tier opened** | plain label | Callout with the new opponents' emblems and a "See roster" action. |
| **Unlock rows** | plain text | Each row is tappable and goes to where the reward is used (wired in N4). |

### 4.2 Haptics

- **Off:** nothing, anywhere (N1 already routed everything through one service).
- **Subtle:** today's behaviour.
- **Full:** Core Haptics patterns (built in code, no asset files) for Ready, score reveal ticks, win, rank up, capsule open, slot reels and jackpots; falls back to Subtle on devices without the engine.

### 4.3 Sound

- One service, sounds **synthesized at launch** into short buffers with `AVAudioEngine` (sine/FM tones with envelopes; filtered noise for the scratch-off). No audio files in the bundle, so nothing to license.
- `AVAudioSession` category `.ambient`: obeys the silent switch, mixes with the owner's music, never interrupts it. Never plays in the background.
- Settings → App → **Sound effects** (default on). Sounds: Ready chime, cycle done, countdown ticks, score count-up, round win/loss, match win, rank up, coin gain, capsule open by rarity, reel stop, slot win, scratch.
- Keep every sound under about 1.5 s and quiet by default; nothing loops.

### 4.4 Home

Replace the Today strip with a **Today card**: today's counted sessions (as now), the Daily Challenge state (N4 adds done/streak), and a one-line "next up" (a due care item, or the next quest once N4 exists). It opens Stats.

### 4.5 Victory lights (stretch; needs a device check)

On a match win, if the device is connected and **idle**, play one device-side mood in the bot's palette for a few seconds, then put the previous lighting back. Rules: one write to start and one to restore (no host-timed animation, master §7.7); never during or within the start of a heat cycle; only if the previous lighting can be read and the restore verified by read-back on the Proxy; Settings switch "Victory lights" (default on once proven). If the restore cannot be made reliable, do not ship it; record why.

---

## 5. N4 — Progression

**Done when:** XP, levels, the sticker book, the Daily streak, weekly quests and the cosmetic collection all work in Demo mode from TerpyKit logic with tests; every faceoff unlock is usable; backup/restore round-trips the new data.

All of this lives in TerpyKit `Progression/` (pure, seeded, clock-injected) with its own persisted archive, included in the app backup with a schema migration.

### 5.1 What earns XP (and, in N5, coins)

| Source | XP | Notes |
|---|---|---|
| Match technique | `round(average Rip Score of the match's counted rounds)` (0–100) | Paid **once per match on the average**, not per round, so a one-round mode pays the same as a best-of-three and more cycles never pay more. Counted = passes the existing quality gate; a match with no counted round pays 0 here. |
| Match result | win 60 · draw 25 · loss 10 | Any mode against a bot; Ghost pays half. |
| Daily Challenge completed | 80 | Once per local day. |
| Weekly quest completed | 120 each | Three per week. |
| Care task on time | 30 | See the care rule below. |
| Personal best | 40 | Faceoff rounds only; at most 3 per day. |

**Daily limit:** only the **first three matches of a local day** pay match XP (technique + result) and personal-best XP; later matches pay nothing until tomorrow and the result screen says so plainly. The Daily, quests and care are outside the limit. This mirrors the existing rating gain cap. **Solo heat cycles earn nothing.**

**Care rule:** a clean pays when it is logged inside its due window (from the reminder's due date to 3 days after), at most **one paid clean per 7 days** whatever the reminder interval (reminders can be set by dab count, and care pay must not rise with use). A part swap pays once per part per replacement interval. The **Q-tip routine pays nothing**, because it runs a heat cycle. The same rule decides the care stickers.

**Levels:** `xpToReach(n) = 100 · n^1.5`, rounded to the nearest 50; cap 50. Each level grants a reward from a fixed table (cosmetics, and in N5 coins and capsules), with a named title every 5 levels shown in the 1v1 lobby.

### 5.2 Daily Challenge, streak, weekly quests

- The Daily gets a **completed** state for the local day (check mark, result kept, replay allowed but pays nothing more).
- **Streak** = consecutive days with a completed Daily. Two **freezes** refill every Monday and are spent automatically on a missed day. When the optional tolerance-break tracker (master §7.9) is running, the streak is **paused, not lost**, and the UI says so. The app never sends a "you'll lose your streak" notification.
- **Weekly quests:** three per ISO week, seeded from the week number so they are the same on a reinstall. Technique and care only, for example "win a Steady Hand round with smoothness ≥ 20/25", "finish a match with no ease-off warnings", "log a clean on schedule", "beat a bot you've never beaten", "score ≥ 80 on a Flavor-band profile". Each must be completable in one or two matches.

### 5.3 Sticker book (achievements)

About 40 stickers, drawn as vector emblems in the active theme's style, in five groups. Hidden stickers show as silhouettes. Examples (finish the list in `Resources/Stickers.json`):

- **Technique:** Feather (a round with zero ease-off warnings and smoothness ≥ 22), Clockwork (consistency ≥ 18 in three rounds running), On the Dot (timing 25/25), Low and Slow (score ≥ 85 on a Flavor-band profile), Perfect Round (≥ 95).
- **Faceoff:** First Blood, Giant Killer (beat a bot 300+ rating above you), Clean Sweep, Comeback (win after losing round 1), each tier cleared, Lungs of Steel (Final Boss).
- **Care:** Fresh Glass (first clean logged), On Schedule (four cleans on time in a row), Spare Parts.
- **Cadence:** Daily ×7, ×30; Quest board cleared; four weeks of quests.
- **Collection:** first cosmetic, a full set, every theme tried.

### 5.4 Collection: cosmetics that actually apply

One catalog (`Resources/Cosmetics.json`), each item with id, kind, rarity (Common, Rare, Epic, Legendary), and how it is obtained (level, bot trophy, sticker, capsule).

| Kind | Applies where |
|---|---|
| **Accent colour** | Settings → Appearance → Accent: overrides the theme's `accent`. `accentText` is derived by lightening the colour until it reaches 4.5:1 on that theme's surface, and `onAccent` is picked as black or white by contrast; several bot colours (e.g. `#1F6F8B`) fail as text otherwise. |
| **Dial skin** | The dial's arc style (solid, segmented, dotted, comet tail, …) via a `DialSkin` token; geometry and readability unchanged. |
| **Lighting look** | Appears in the Lights tab under "Unlocked"; the existing `persona.*` ids must resolve to real looks built from each bot's palette. |
| **App icon** | Settings → Appearance → App icon, through the §3.4 mechanism; includes the Final Boss "lungs-of-steel" icon. |
| **Win effect** | Replaces the theme's celebration effect. |
| **Title** | A line under the owner's name in the 1v1 lobby. |

Bot trophies keep granting their specific items directly (no randomness). Target about 60 items. Nothing in the catalog changes scoring, device behaviour or limits.

---

## 6. N5 — The House (play money)

**Done when:** the wallet, wagers, prop bets, capsule machine, slots and scratch-offs work end to end in Demo mode; every game's payout rate is proven by a simulation test; the ledger survives an app kill mid-animation; backup/restore round-trips.

### 6.1 Rules that are not negotiable

1. **Play money only.** Terps cannot be bought, sold, transferred, cashed out or exchanged for anything outside the app. There are no purchases and no ads. The House screen says, once, plainly: "Play money. No cash value."
2. **Earned from technique and cadence only** (V3): the §5.1 sources. No coin, spin, ticket or bonus is ever granted per heat cycle, per dab, per minute of heat, or for a higher temperature. The three **freebies** (the stipend, the free daily capsule pull, the weekly wheel spin) are allowed because they need no heat cycle at all: they reward opening the app, not using the device.
3. **The luck games need no heat cycle.** Capsule, slots and scratch-offs are playable any time, including with no device connected.
4. **Published odds.** Every game has an "Odds" sheet showing its real table.
5. **Outcomes are decided before the animation.** Debit, roll, and write the result to the ledger first; then animate. Killing the app never rerolls or loses a result.
6. **No pressure mechanics:** no countdown timers on offers, no "last chance", no notifications inviting the owner to gamble, no near-miss tuning (reels show the true roll).
7. Coins and cosmetics never affect scoring, rating, device behaviour or safety limits.

### 6.2 Wallet

TerpyKit `Economy/`: an append-only ledger (id, time, kind, amount, balance after, reference), a balance derived from it, and a seeded RNG (reuse `FaceoffRandom`, with the seed advanced and persisted per draw). Tunables in `Resources/Economy.json`.

| Earn | Terps |
|---|---|
| Match technique | `floor(average Rip Score of counted rounds ÷ 4)` (0–25), once per match |
| Match result | win 15 · draw 5 |
| Daily Challenge | 25, plus 5 per streak day up to +25 |
| Weekly quest | 40 each |
| Care task on time (§5.1 care rule) | 10 |
| Level up | 50 · every 5th level also one free capsule |
| Rank up | 100 |

- **Daily limit:** the same "first three matches of a local day" rule as XP (§5.1) applies to match Terps. The Daily, quests, care, levels and ranks are outside it.
- **Stipend:** at the first open of a local day, a balance under 50 is topped up to 50, so the owner can never be locked out.
- Starting balance 200. Balance can never go negative.

### 6.3 Wagers and prop bets (faceoffs)

- **Where:** the pre-match card, for Quick, Ladder, Steady Hand, Precision and Daily against bots. Not Ghost.
- **Stake:** 10 / 25 / 50 / 100, at most 25 % of the balance.
- **Odds:** the code's Elo has no difficulty term (`FaceoffElo.expected` uses the bot's tier rating only), so Elo alone would price Chill and Legendary the same. Use a win probability `p` built for odds only, never for rating:
  - `pElo` = the Elo expectation with the bot's rating shifted by difficulty (Chill −200, Real 0, Legendary +200).
  - `pRecord` = the owner's wins ÷ matches against that bot at that difficulty.
  - `p = (pElo × 8 + wins) ÷ (8 + matches)`: Elo is the prior, and the owner's real record takes over as matches accumulate.
  - Decimal payout `clamp(0.95 ÷ p, 1.05, 6.00)`. Shown before confirming, as "Stake 50 → win pays 95".
  - The 5 % margin is nominal. This is a one-player toy with play money: keep the rules simple and don't spend effort making it exploit-proof.
- **Settlement:** win pays stake × odds; draw returns the stake; loss loses it. The wager settles on the match **as played**: a round that fails the quality gate counts as a lost round for the wager (so failing the gate can't void a losing bet), whatever it means for rating. The stake is returned only when the app itself abandons the match after a link loss. Quitting by choice forfeits it.
- **Double or nothing:** after a wagered win, the existing **Rematch** button gains a second option, "Rematch, double or nothing", staking exactly the winnings (exempt from the stake tiers and the 25 % rule). It is a quiet option on a button that already exists: no prompt, no animation, no timer. Each one counts toward the daily wager limit below, so a chain can never be longer than two.
- **Prop bets:** at most one per match, chosen with the stake, fixed-odds from `Economy.json`:
  - *Over/under* on the owner's best round score, the line being the median of their last 10 counted rounds (60 until there are 10). Pays 1.9×.
  - *Clean sheet:* no ease-off warning in the whole match. Pays 2.5×.
  - *Sweep:* win every round. Pays `clamp(0.95 ÷ p², 1.5, 10)`.
- **Limit:** 3 wagered matches per local day. This sits alongside the existing rating daily cap so betting never becomes a reason to run more cycles.
- Wagers never change bot behaviour, scoring or rating maths. "Keep it close" mode disables wagering for that match (it would let the owner steer the odds).

### 6.4 Capsule machine (cosmetics)

- 100 Terps a pull; **one free pull per local day.**
- Rarity: Common 60 % · Rare 28 % · Epic 10 % · Legendary 2 %.
- **Pity:** an Epic or better within every 10 pulls; a Legendary within every 40. Counters shown on the Odds sheet.
- Draws only from capsule-eligible items in the §5.4 catalog. A **duplicate** converts to Terps (10 / 25 / 60 / 150 by rarity). When the owner owns everything in a rarity, that rarity pays its duplicate value.
- Presentation: a capsule drops, cracks in the rarity's colour, reveals the item with "Use now" (applies it) and "Later". The owner's wording allowed a wheel or a capsule; build the capsule, and reuse the same engine for a **weekly wheel** (one free spin per ISO week, eight visible segments of coins and one capsule).

### 6.5 Terp Slots

- Three reels, five symbols drawn as vector glyphs in the active theme (drop, banger, swab, flame, diamond), one payline.
- Bet 5 / 10 / 25. Paytable in `Economy.json`, tuned to a **92 % return** (± 1 % in the simulation test) at every bet size; the top line (three diamonds) pays 100×. Slots pay Terps only, no capsules (a fixed-value capsule would make the return differ by bet size).
- Reels stop left to right with a sound and haptic each; the result shown is the real roll.
- Hold-to-spin is allowed; no auto-spin.

### 6.6 Scratch-offs

- 20 Terps a card; **one free card for each completed Daily.**
- 3 × 3 grid, scratch with a finger (a "Reveal all" button for accessibility and Reduce Motion); three matching symbols win that symbol's prize.
- Prize table tuned to a **90 % return** (± 1 %), top prize 500 Terps, about one card in four wins something.
- The whole card is generated and stored at purchase.

### 6.7 The House screen

A sixth destination reached from the 1v1 tab header and the Home Today card (do not add a sixth tab): balance with a count-up, today's earn progress against the cap, the free daily pull and weekly spin, the three games, the ledger (last 50 entries), and Odds. Play-money statistics (biggest win, total wagered, capsule pulls) live here, not in Stats.

Settings → 1v1 → **The House**: a master switch that hides every coin and gambling surface (wagers included) and leaves XP, stickers and cosmetics-by-level working. Default on.

### 6.8 Tests (TerpyKit, Windows)

- Ledger: balance = sum of entries; never negative; idempotent settlement (settling the same match twice pays once).
- Odds: the `p` formula (prior only, record only, blended), payout bounds, stake limits, gate-failed rounds counting as lost, the link-loss refund, double or nothing counting toward the daily wager limit, and that limit across a day boundary (injected clock).
- Pay rules: a one-round match and a best-of-three with the same average pay the same; the fourth match of a day pays nothing; the care rule (window, one paid clean per 7 days, Q-tip routine pays 0).
- Each game: 200 000 seeded plays land within the stated return ± 1 %; pity guarantees hold for every seed tried; duplicates convert; an exhausted rarity pays out.
- Determinism: same seed and inputs give the same outcomes on Windows and Linux CI.
- Backup: ledger, wallet, RNG state, pity counters, owned cosmetics round-trip, with a schema migration from v1.0.x backups.

---

## 7. Guardrails for all of v1.1

These add to master §12; none of that is relaxed.

**Never reward consumption.** No XP, coin, streak, sticker, quest, level, title or cosmetic may be keyed to: number of dabs or cycles, heat time, session length, a higher temperature, consecutive days of use, or time of day. Match pay is on the average score, once per match, for the first three matches of a day (§5.1), so running more cycles never pays more. The Daily Challenge streak is the only streak, and it has freezes and a pause (§5.2). The app-open freebies in §6 need no heat cycle. If a design you are about to build would pay the owner for using more, stop and redesign it around technique, care or collection.

**Never start heat.** No moment, wager, quest, game, Shortcut or celebration starts, extends or restarts a heat cycle. Victory lights (§4.5) only run with the device idle.

**Never get in the way of Stop.** Celebrations, reveals and game screens are never modal over a running cycle's Stop control.

**Bluetooth traffic.** Nothing in N2–N5 adds device reads or writes during a heat cycle, apart from the draw fix in §2.1.

**Wording.** The House and progression copy is playful but never urges more use, more spending or "one more". No lectures either (master §12.2).

**Persona rules** (master §7.8.6) cover any new banter, titles, stickers or quest names: original lines, cannabis-only humour, no real quotes or lyrics.

**Accessibility in every new surface:** 4.5:1 text contrast, 44 pt targets, VoiceOver labels and values (slot results and capsule rarity are spoken), Dynamic Type to accessibility sizes on data screens, Reduce Motion alternatives for every animation, state never by colour or glow alone.

---

## 8. Milestones

| # | Milestone | Done when | Release |
|---|---|---|---|
| **N1** | Stability (§2) | Fix list closed with tests or recorded drops; draw meter moves on the Proxy; smoke test passes. | v1.0.1 |
| **N2** | Themes (§3) | Sage and Grandaddy Purp ship; theme engine has no per-theme special cases; screenshots inspected. | v1.1.0 |
| **N3** | Moments, haptics, sound (§4) | Every moment fires in all five themes; Haptics and Sound settings behave; screenshots inspected. | v1.2.0 |
| **N4** | Progression (§5) | XP, levels, stickers, streak, quests, usable cosmetics; backup round-trips. | v1.3.0 |
| **N5** | The House (§6) | Wallet, wagers, capsule, slots, scratch-offs; payout simulations pass. | v1.4.0 |

Each milestone ends with: `swift test` on Windows, CI `kit` green, one IPA build, new numbered steps in `docs/ON_DEVICE_TESTS.md` and (if it touches the device) `docs/SMOKE_TEST.md`, `docs/STATUS.md` and `docs/DECISIONS.md` updated, and the master-prompt close-out (what should now work, the 2–3 likeliest mistakes, built so far). Tags are pushed only when the owner says so.

**Parallel work that is safe** (different files): in N2, the two theme factories and backdrops after §3.1 lands; in N4, sticker definitions/art vs. quest logic vs. cosmetics catalog; in N5, the three games' TerpyKit engines. **Not safe in parallel:** anything in N1 (shared stores and session), §3.1, the wallet/ledger.

---

## 9. Open questions (resolve on hardware or with the owner)

1. **Draw sensor (§2.1):** which candidate it is. Needs the diagnostics export; if the export doesn't show `led/dif` frames, add the Sensor check screen first and ask the owner for a screenshot of it during a pull.
2. **What else failed on the device.** The owner said "mostly works". Ask for anything beyond the draw meter at the start of N1, and for the diagnostics and background-log exports, then fold real frames into `PROTOCOL_NOTES.md` as golden vectors (Q1–Q30 there are still open).
3. **Alternate icons on a free-signed sideload (§3.4):** expected to work; confirm on the phone before building the icon collection on it.
4. **Victory lights restore (§4.5):** can the previous lighting state be read and restored exactly on the Proxy?
5. **Numbers in §5–§6** are first guesses. After a week of real use, ask the owner whether earning feels too slow or too fast and retune `Economy.json`.
6. **Vault:** there is no Terpy project note in the owner's Obsidian vault index. Offer to create one (`/vault-update new Terpy`) at the N1 close-out; the owner approves vault writes.
