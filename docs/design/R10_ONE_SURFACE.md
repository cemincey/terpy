# R10 — One surface, one first run, one feedback path

Release v2.4.0 (build 12). R9 gave the app a visual system; R10 finishes the shape the system
exposed: one screen for a dab, one short first run, and a feedback layer that cannot drift.

## 1. What was still wrong after R9

1. **Two live screens.** R9 put the graph and draw meter on Dab but left Live as a tab, so the
   timers, demo controls, recent cycles and diagnostics still lived one tab away.
2. **Five tabs' worth of routes for three jobs.** Dab, Live, Tune and Play were visible; Lights was
   hidden but still a route. A one-hand app had four places to look.
3. **The first run was four screens about plumbing.** Welcome → Bluetooth → scan → connect. It
   explained permissions before showing a single dab.
4. **Feedback could drift again.** R9 added `FeedbackPlanner` and `FeedbackCenter`, but 25 files
   still called `Haptics` directly; the gate only forbade raw generators.
5. **The new themes stopped at the app.** Signal and Foundry had plate widget palettes; Vellum did
   not, so its widget fell back to the pre-R4 gradient layout with a dark ground. All plate widgets
   used IBM Plex Mono and drew registration marks, including Foundry (which ships with neither).

## 2. What shipped

### One dab surface

- **Three tabs: Dab · Tune · Play.** `AppTab.visibleCases` is explicit; the `.heat` and `.lights`
  cases remain so deep links, old backups and the screenshot harness still resolve.
- **Dab carries the live instrument:** status rail, dial, action, ready briefing, graph + draw
  meter, session card, recap, theme invitation, quick presets, looks, profiles, ramp line, care,
  **Timers & reload** (one disclosure), **Recent cycles**, Today and House.
- **The old Live screen is a hidden route.** `terpy://heat` and the screenshot harness still open
  it. Nothing in the visible shell links to it. Deleting the file would have removed the only
  diagnostics surface in the same release that changed navigation; it is kept as a fallback for one
  more release and can be deleted once Dab has been used on hardware.
- The empty-state copy that used to point at Live ("Go to Live") now points at Dab.

### A real first run

- **Welcome → Claim → First dab.**
- **Claim** is one screen: the Bluetooth explainer sits next to the permission button, then the
  scan list, then the connection state, device facts and name field inline. Claiming is still the
  only way a device becomes connectable.
- **First dab** is a short, fully local scripted cycle: hold → preheat → Ready → draw → recap.
  It uses no `DeviceStore`, no `UserHeatRequest`, no BLE and no timer that can heat. In screenshot
  mode it freezes on the first beat.
- Finishing the walkthrough only applies the source chosen earlier (real device or Demo). The
  theme question remains a one-time Home card after the first **saved** cycle (R9).

### One feedback path (now enforced)

- `FeedbackEvent` gained `.dialStep`, `.firmTouch` and `.confirmed`:
  - dial/slider/stepper detents and primary presses → the theme's tick,
  - destructive presses → a firm tap,
  - local saves and successful edits → a soft tick with no banner and no chime.
- Every direct `Haptics.*` call outside the service, `FeedbackCenter` and the theme moment layer
  was replaced: controls, dial, pickers, house, ramp editors/share, care, profile-slot writes,
  icon changes and the whole faceoff store.
- `scripts/check-haptics.ps1` now fails on **any** `Haptics.selection/tick/impact/notify/play`
  outside those three files, not just on raw generators.
- `HoldToStartButton` now sends the planner's four detents through `FeedbackCenter`; the
  `LongPressGesture` is still the only start gate.

### Widget and Live Activity parity

- `WidgetPalette` gained three **capability** fields (never theme ids):
  - `face` — `mono` (default, IBM Plex Mono), `condensed`, `serif` or `system`;
  - `marks` — registration marks on/off (default on, preserving older plate themes);
  - `rules` — a ruled-paper bottom rule and margin (default off).
- All widget and Live Activity plate text now asks the palette for its face.
- The plate frame draws marks and rules from those capabilities.
- Signal: mono, marks. Foundry: condensed, no marks. Vellum: serif, rules, and it now uses the
  plate layout instead of the legacy gradient (its widget palette gained `plateStyle: true`).
- Old snapshots decode unchanged: the new fields are optional and omitted when nil.

## 3. Not done, and why

- **Deleting `HeatView`.** Hidden for one release; deletion after Dab has run on hardware.
- **A literal one-screen onboarding.** Welcome and the scripted dab are still separate steps (the
  walkthrough needs room), but the claim flow is one screen and the theme question is gone. That
  is the shortest safe version.
- **Widget layout redesign.** The capability layer makes the plate look like the theme (face,
  marks, rules); the widget information architecture is still the R4 one. A real redesign should
  follow the R11 data work.
- **Live Activity layout beyond the face/rules.** Same reason.

## 4. Verification

- TerpyKit: `swift test --filter R9FeedbackTests` — 10 tests, 0 failures (one new quiet-confirmation
  test covering the R10 events).
- Full suite: **693 XCTest, 1 skipped, 0 failures**.
- `swiftc -parse` clean on 162 app/extension files.
- `check-spacing.ps1` and `check-haptics.ps1` pass; the haptics gate now covers raw service calls.
- IPA run `47476007024` green: `build-output/r10/Terpy-2.4.0-unsigned.ipa` (2.4.0 build 12).
- Screenshot run `47476866134` green: 57 images, including the new claim and first-dab steps.
  Captures were checked for palette and presence, not eyeballed.
