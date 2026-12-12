# R8 — "Feel": the reason to open Terpy (2026-12-04)

Release v2.2.0 (build 10). The goal was not more features; it was to make the loop
(open → start → wait → dab → close) faster, better-looking and useful enough that the
Puffco app stops being the default.

## What shipped

| # | Recommendation | Status |
|---|---|---|
| 1 | Home above the fold | **Done.** The full-width "Edit profile" row is gone; the profile sits in a compact header with a pencil, and the action is directly under the dial. |
| 2 | "Dab now" — one action, zero decisions | **Done.** The primary button is "Hold to dab" and uses the last-used profile. Quick presets are ordered by last used, not slot number. |
| 3 | Queue the start through connection | **Not as written.** Heat never starts after the fact (§12.1). Instead the disconnected state is explicit ("Connecting…", Retry, close-the-other-app hint); the owner's Start tap is the only start. |
| 4 | Pre-warm the link | **Already present.** Auto-reconnect, pending connect and foreground reconnect were kept; no new path added. |
| 5 | Measure it | **Partial.** Start logs `tap → sent in N ms` to connection events (Diagnostics). No UI latency sweep. |
| 6 | Feel audit | **Partial.** Screen stays awake while a cycle runs. Haptics and spacing gates still pass. No frame-time work. |
| 7 | Lock screen as the primary surface | **Unchanged.** The existing Heat Live Activity already carries Stop/Boost and time; no new start path was added. |
| 8 | One-tap start from outside the app | **Done.** New `DabIntent` for Siri / Shortcuts / Action Button ("Dab in Terpy", "Same again in Terpy"). It opens Terpy on the confirmation; the owner still taps Start. |
| 9 | Preheat briefing | **Done.** While a cycle runs: "Ready in ~N s" from the owner's own heat-up history, target/time, and one line from the last recap. |
| 10 | Hands-free | **Partial.** Idle timer stays on while heating. No auto-dim. |
| 11 | Contention handling | **Done.** A failed link says the Puffco app may be holding the connection. |
| 12 | Prescriptive recap | **Done.** `CycleAdvice` (TerpyKit) names the problem and gives one next step; the card stays until dismissed. A "Tune" button prefills the normal quick-edit sheet. |
| 13 | Auto-tune from history | **Done.** `ProfileAdvisor` suggests one change after 3 similar cycles; Stats shows it and the recap can prefill it. Never applied automatically. |
| 14 | Device-button headline | **Done.** The recap says "Captured from the device button". |
| 15 | Battery → dabs left | **Done.** `BatteryEstimate` uses the median battery drop of real cycles; the pill shows "~N dabs" (hidden while charging / without history). |
| 16 | Care as a ritual | **Done.** When care is due, Home adds a "Warm q-tip" row that opens the existing 20 s low-temp cycle. |
| 17 | Session as a first-class thing | **Partial.** Home shows a session card (cycles so far, reload countdown, End) once there are 2+ cycles or a reload is running. The reload timer is still opt-in. |
| 18 | Ride-along 1v1 | **Deferred.** The faceoff round engine needs a live `FaceoffSample` stream (`drawRaw` + state); the recorder stores a normalised draw level. Wiring it would mean a new telemetry bridge plus a one-round match path, and it should not be guessed. This is the first item for R9. |
| 19 | One-tap looks on Home | **Done.** Three built-in looks, applied only when idle and connected. |
| 20 | 60-second first run | **Not done.** The welcome step already offers Demo mode; scripting a guided cycle is a separate onboarding change. |

## TerpyKit changes

- `Heat/CycleAdvice.swift`: `CycleAdvice` (kind + measured values + optional suggestion),
  `ProfileSuggestion` / `ProfileAdvisor`, `BatteryEstimate`, `HeatUpEstimate`.
- `Heat/CycleRecap.swift`: adds `advice: CycleAdvice?` (optional, so old records still decode).
- Tests: `R8AdviceTests` (14 cases).

## Safety

- No new heat entry point. `DeviceStore.startHeat()` remains the only place a
  `UserHeatRequest` is built, and it is still called only from the hold-to-start button.
- The `DabIntent` opens the app and asks; it never sends heat.
- Advice and suggestions are read-only. The Tune button opens the existing reviewed
  slot-edit flow; nothing is written without the owner's save.
- Lighting is disabled during a cycle and without a live session.

## Verification

- TerpyKit: 683 XCTest, 1 skipped, 0 failures.
- `swiftc -parse` clean on all 159 app/extension files.
- `check-spacing.ps1` and `check-haptics.ps1` exit 0.
- IPA run `47465485302` green; `build-output/r8/Terpy-2.2.0-unsigned.ipa` (8.1 MB,
  2.2.0 build 10, widget extension embedded, URL scheme, Live Activities, key present).
- Not rendered, not on hardware: the new Home stack, session card, look chips and the
  recap's Tune sheet have not been seen on a phone. The heat-up estimate and advice
  thresholds are tuned on synthetic data.
