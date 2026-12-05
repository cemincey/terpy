# R9 — Aesthetic rehaul: audit, contract, slices

Release v2.3.0 (build 11). The brief is `docs/R9_AESTHETIC_PROMPT.md`; this file records what the
audit found, the contract the code now follows, and exactly what shipped, what did not, and what
has not been seen on a phone.

## 1. Audit (what was actually wrong)

Read against the R8 build:

1. **Card monotony.** Every screen was a stack of `TCard`s with one radius and one padding, so
   nothing was a hero. `TCard` had no role.
2. **Two homes.** Home and Heat both held a dial and an action; Home did not show the live graph
   or the draw meter, so the owner had to change tabs mid-cycle.
3. **Five tabs for a one-hand app.** Home · Heat · Ramp · Lights · 1v1, plus a gear and nested
   destinations. Ramp and Lights were tuning, not dabbing.
4. **Themes were palette swaps.** Glassware, Soft Clay, Tagged, Sage and Purp shared one layout.
   Only Alchemy changed the instrument.
5. **The haptic vocabulary existed but was barely applied.** `HapticPattern`, Full level and a
   themed tick were in place, but only Ready and the moments used a real pattern; start, stop,
   boost and refusal used generic impacts or nothing.
6. **Feedback had no single owner.** `HeatStore` owned toasts and haptics for heat; every other
   screen called `Haptics` and hosted its own `TNote`.
7. **Type had no semantic levels.** Thirteen font tokens, no small set a view could reach for.
8. **First dab asked for a theme.** Welcome → theme → Bluetooth → scan → claim → connect, before
   the owner had seen a cycle.
9. **The look question was asked at the worst time** and never again.
10. **Widgets and Live Activities had a separate visual language** (still true for the three new
    themes beyond the palette: their widget palettes match, their surfaces do not).
11. **Accessibility is still computed, not measured.** Contrast is arithmetic; no AX XXXL render
    has been inspected in this round.
12. **No render was inspected.** Same as R8: the app cannot be built on Windows, and this round
    spent the CI budget on the IPA, not screenshots.

## 2. The contract (now enforced by types, not taste)

- **Three card roles.** `CardRole.hero / .panel / .row`. Hero = more air; row = compact density.
  Hierarchy is spacing; no new ornament was added to earn it.
- **Six type levels.** `screenTitle`, `sectionTitle`, `bodyCopy`, `dataValue`, `captionText`,
  `actionLabel` on `ThemeTypography`, mapped onto the existing faces. The old names remain for
  views not yet migrated; new and edited views use the six.
- **One feedback table.** `FeedbackPlanner` (TerpyKit) maps 15 events to haptic + sound + banner.
  `FeedbackCenter` (App/Components) is the only code that turns them into `Haptics` /
  `SoundService`. `HeatStore` routes every heat command through it.
- **One banner host.** `HeatStore.toast`, drawn by the shell's `heatToasts` above the tab bar on
  every tab. Emergency stays until dismissed; warning and info expire.
- **Spacing and haptics gates.** `check-spacing.ps1` and `check-haptics.ps1` still pass; no bare
  padding numbers and no direct feedback generators.
- **No theme checks in feature views.** The three new themes use `surface`, `plate`, `segmented`,
  `heatFill`, `loader`, `reveal`, `backdrop` and `motion` only. `SurfaceStyle.ruled` is a new
  capability, not a theme id.

## 3. Slices

| Slice | State | What actually changed |
|---|---|---|
| 0 Audit + contract | Done | This file. Decisions recorded below. |
| 1 Tokens + components | Done | `CardRole`; six type levels; `SurfaceStyle.ruled`; `.field` / `.foundry` / `.paper` backdrops; `FeedbackPlan` + `FeedbackCenter`; `R9FeedbackTests` (9). |
| 2 Dab surface | Partial | Home now carries the live graph and draw meter while a cycle runs (same `HeatGraph` / `DrawMeter` as Live), under the briefing and above the session card. The Ready bloom already existed and is kept. A literal Home/Heat merge was not done — see §4. |
| 3 Flow + shell | Partial | Four visible tabs: **Dab · Live · Tune · Play**. Lights no longer takes a tab; **Tune** is a hub for Profiles · Ramps · Lights. Settings regrouped as **Device · Theme · Dab · Demo · Play · App · Data · Advanced · About**. The theme step is out of the onboarding path; a one-time "Choose a look" card appears on Home after the first recorded cycle. A literal three-screen claim flow was not written — see §4. |
| 4 Haptics + feedback | Done | Start sent, start confirmed, ready, stop, boost, refusal, queued stop, emergency stop and cycle saved now come from `FeedbackPlanner`. `FeedbackCenter` plays distinct patterns (double-soft confirm, crisp boost, triple alarm, loss motif) and owns the emergency copy. `check-haptics.ps1` passes. |
| 5 Three themes | Done (icons deferred) | Signal, Foundry and Vellum, token-driven, with widget palettes, contrast computed, no new fonts, no new art. Alternate app icons were not generated; all three use the primary Terpy T, which the brief allows when an icon cannot ship. |

## 4. Not done, and why

- **Home/Heat merged into one screen.** Heat still exists as **Live** and owns timers, presets,
  recent cycles and the demo controls. Home now shows the graph and meter while a cycle runs, so
  the most common reason to switch tabs is gone. Removing Live would delete the diagnostics surface
  in the same release that changed the whole visual system; that is a two-step change, not a rename.
- **Onboarding in literally three screens.** The theme step is gone (the real complaint), but the
  Bluetooth explainer and the scan remain separate because the permission prompt needs its own
  explanation. Merging them changes the only flow that claims a device; it was not worth doing
  blind in this round.
- **Alternate icons for the three themes.** No icon art was generated (the brief forbids AI art and
  there is no designer in the loop). Primary icon only, recorded as deferred.
- **Widget surfaces.** The three widget palettes match their themes; the widget *layout* is still
  the shared one. The Live Activity has not been redesigned.
- **Measured accessibility.** Contrast is computed (numbers in `R9Themes.swift` and `THEMES.md`);
  AX XXXL, Reduce Motion and Reduce Transparency have not been looked at on a render.

## 5. Decisions (recorded; also appended to DECISIONS.md)

1. **Shell:** the four-tab fallback from the brief, not the full restructure. Visible tabs are
   Dab · Live · Tune · Play; Lights is a route and a Tune row. The `AppTab` raw values are unchanged
   so deep links, the screenshot harness and old backups keep working.
2. **New themes:** all three; Signal and Foundry dark-only, Vellum light + dark. Nine themes total.
3. **No theme removed.** Existing five themes are untouched except that `SurfaceStyle` gained a case
   they never use.
4. **Theme choice moved after the first cycle**, once, dismissible. Existing owners who already
   have a stored theme never see the invite.
5. **Haptics default stays Subtle.** The brief recommended Full; changing the default for an
   existing owner is a surprise, so the default is unchanged and Full remains one tap away.
6. **One signature per theme:** a dither field, a stamped panel, a ruled page. No theme decorates
   data.
7. **System fonts only.** No new family; Signal uses the system monospaced face, Foundry uses the
   condensed width, Vellum uses New York.

## 6. Verification

- TerpyKit: **692 XCTest, 1 skipped, 0 failures** (new `R9FeedbackTests`, 9 cases).
- `swiftc -parse` clean on **162** app/extension files.
- `check-spacing.ps1` and `check-haptics.ps1` exit 0.
- IPA build: run `47470021615` green; `build-output/r9/Terpy-2.3.0-unsigned.ipa` (2.3.0 build 11,
  widget extension embedded).
- Screenshot run `47471671330` green: 53 images, all markers present, including the three new
  themes on Home/Settings/Tune/Lights and Vellum in both appearances. Pixel analysis confirms the
  intended ground/card/rule/ink proportions; **the images were not eyeballed** (this session cannot
  display images). Judge type, spacing and density from `build-output/r9/shots/`.
- **Not on hardware.** Haptics, sound, the Ready transition, Stop placement and the real device
  link are still unverified.
