---
title: Terpy — v2 Build Prompt (Flow and feel, Heat/Ramp split, Alchemy theme, Competitor parity)
version: 1.0
date: 2026-11-26
owner: the owner
extends: TERPY_MASTER_PROMPT.md (v1.0) and TERPY_V1_1_PROMPT.md (v1.0)
status: ready for R0 (intake). Nothing in this file has been built.
---

# Terpy — v2 Build Prompt

> **How to start:** open Claude Code in `<local path>` and say: *"Read TERPY_V2_PROMPT.md and docs/STATUS.md, then run milestone R0."* (Later sessions: R1 … R6.)
>
> This file **extends** `TERPY_MASTER_PROMPT.md` and `TERPY_V1_1_PROMPT.md`. Everything there still applies (working rules, architecture, protocol, guardrails master §12 and v1.1 §7) unless a section here says it amends it. Where they disagree, this file wins; where this file is silent, the earlier prompts decide.

---

## 0. Where things stand (2026-11-26)

- v1.4.0 (M0–M10, N1–N5) is built. `docs/STATUS.md` (updated 2026-11-19) records 557 TerpyKit tests passing on Windows and one IPA build. **Re-read STATUS first; it may be newer than this file.**
- v1.4 has not been through the owner's device test as far as STATUS shows. App code is compile-checked only; no screenshot run has happened since the themes landed.
- Five themes exist (Glassware, Soft Clay, Tagged, Sage, Grandaddy Purp) on a token engine with no per-theme special cases (`docs/THEMES.md`).
- The shell is five tabs: Home · Heat · Lights · 1v1 · Settings (`App/Components/TTabBar.swift`, `App/Features/Shell/ShellView.swift`).
- Ramps currently live inside the Heat tab (`RampStatusCard` in `HeatComponents.swift`, `RampPresetsSection.swift`), with the curve editor under Profiles (`App/Features/Profiles/RampCurveEditor.swift`) and ramp hints on Home (`ProfilePicker`, `ProfilesEntryCard`).
- Competitor research on file is dated about 2026-11-09: `docs/research/01-emberline.md`, `02-puffco-official-protocol.md`, `03-minceware-and-puffsn0w.md`. Treat it as a starting point, not as current.

### What the owner asked for (2026-11-26)

1. A better overall UI flow and feel. Handling should be satisfying enough that someone would pick Terpy over the Puffco app and its competitors.
2. Fix the existing UI issues (spacing and similar).
3. Separate heat and ramping: ramping becomes its own page, out of the heat screen.
4. Then add a theme, **Alchemy**, built from the OPUS MAGNUM style sheet, with the whole UI and handling designed around it while staying easy to use, clean and satisfying.
5. Then analyse puffsn0w, the official Puffco app and Emberline, find what they have that Terpy lacks, and add it, fully functional.
6. Recommend further additions, changes and fixes.

Order matters: 1–3 first, then 4, then 5–6.

---

## 1. Decisions to confirm at R0 (ask the owner once, in one message, each with the default shown)

Do not start R1 until these are answered. Record the answers in `docs/DECISIONS.md`.

| # | Question | Default if the owner says "your call" |
|---|---|---|
| D1 | **Where does the Ramp page live?** A sixth tab is cramped on a phone. | Tabs become Home · Heat · Ramp · Lights · 1v1; Settings moves to a gear button in every screen header. |
| D2 | **Which spacing and UI issues has the owner actually seen?** Ask for screenshots or a list (screen + what looks wrong). | If none are sent, spend the one R1 screenshot run on finding them (§2.4). |
| D3 | **Alchemy palette.** OPUS MAGNUM is strictly two colours per project. | Alchemy ships with a palette picker over the nine palettes in `palettes.json`; default Citrinitas (gold on soot, the heat palette); Albedo is its light mode. |
| D4 | **Device LED swatches and profile colours** are real data but break the duotone law. | They stay true colour inside a framed swatch only; everything around them is duotone. |
| D5 | **Features that need a server** (Emberline's leaderboards, follows, realtime duels, group sesh; puffsn0w's bug-report upload). The standing rule is budget $0, no backend, no accounts. | Not built as online features. Each gets an offline equivalent where one makes sense (§5.2), and the rest go in the recommendations report with their cost. |
| D6 | **Audience.** The request talks about "users"; the standing rule is a personal, sideloaded app. | Build to a public-quality bar, but distribution, accounts and anything public stay unchanged until the owner says otherwise. |
| D7 | **Device models.** Competitors support Peak-family devices; Terpy is proven only on the owner's Proxy. | Peak-only features (for example 4-zone brightness) are built behind model detection, tested against `MockPuffco`, and badged "Untested on this model". |
| D8 | **Consumption-keyed competitor features** (Emberline "blinkers" count and monthly Ranked Points). | Shown as plain stats at most; never rewarded (v1.1 §7 stands). |

---

## 2. R1 — Flow, feel and UI fixes

**Done when:** every screen passes the checklist in §2.3 in all five existing themes; the issues from D2 are fixed and listed in DECISIONS; `swift test` passes; one IPA builds; one screenshot run has been inspected.

### 2.1 Start with an audit, not with edits

Before changing code, write `docs/UX_AUDIT.md`:
- Walk every screen in Demo mode from the code (and the D2 screenshots): Onboarding, Home, Heat, Lights, 1v1 and its match flow, The House, Profiles, Device Slots, Stats, Care, Settings and its sub-screens, widgets and Live Activities.
- For each screen record: what the owner is trying to do there, taps to do it, what is on screen that does not serve it, spacing and alignment faults, inconsistent components, dead ends, and missing feedback.
- Read the owner's taste references first: vault `25 Inspiration/Taste Profile.md` and matching entries in `25 Inspiration/Library/` (direction only, never copy). Name the ones used.
- End with a ranked change list. The owner approves the list before the build starts.

### 2.2 What "satisfying" means here (build to these, measurably)

- **The primary action is always one reach away.** Start, Stop and Boost never scroll out of view during a cycle and never sit under a sheet or celebration (v1.1 §7 "Never get in the way of Stop").
- **Every touch answers within 100 ms**: a visual state change plus the theme's haptic, and a sound where v1.1 §4.3 defines one. No control changes state silently.
- **One job per screen.** Home is "glance and go"; Heat is "this cycle"; long lists and configuration move one level down.
- **Consistent rhythm.** One spacing scale (4 · 8 · 12 · 16 · 24 · 32) held as theme tokens; one screen margin; one card padding per card size; section labels sit the same distance from their content everywhere. No literal padding numbers in feature views after this milestone, the same way there are no literal colours.
- **Continuity.** Moving between tabs and into detail screens keeps the live cycle state visible (a compact status strip with Stop when a cycle runs and the dial is off screen).
- **Honest states.** Loading, empty, disconnected, error and Demo each have a designed state on every screen, with the next action in it.
- **Motion with meaning.** Transitions show where something came from and went; nothing animates only for decoration; every animation has a Reduce Motion alternative.

### 2.3 Per-screen checklist

Spacing on the token scale · 44 pt targets · nothing clipped at the largest Dynamic Type size · nothing under the tab bar (`.clearsTabBar()`) · VoiceOver order and labels · state never by colour alone · works disconnected and in Demo · no orphan screens (every screen has a way in and a way back).

### 2.4 Limits

- No new device reads or writes, and no change to heat, safety or protocol code in R1.
- One screenshot run in R1 (macOS minutes are scarce). If the owner sent no issue list (D2), run it first to find the faults and verify the fixes from code review plus the owner's phone; otherwise run it after the fixes, on the worst screens found in the audit.

---

## 3. R2 — Heat and Ramp become two pages

**Done when:** Heat contains no ramp configuration; Ramp is its own top-level page per D1; nothing that worked before is lost; tests and one IPA pass.

### 3.1 Heat page (this cycle)
Keeps: live status, graph, draw meter, Start/Stop/Boost, cycle recap, reload and session timers, preset/slot switch, Edit slot, recent cycles. Adds one line when a ramp is armed for the next cycle ("Ramp armed: <name>") that links to Ramp. Removes `RampStatusCard` and `RampPresetsSection`.

### 3.2 Ramp page (shape the heat)
Top to bottom:
1. **Status**: what is armed for the active slot, or "No ramp. This slot holds one temperature." While a ramp runs: the curve with a live position marker, current setpoint, next keyframe, and Stop.
2. **Curve**: the active ramp drawn large against the slot's base temperature and time; tap to open the editor (`RampCurveEditor`, moved here from Profiles).
3. **Presets**: the 15 built-in presets (`BuiltInRampPresets`) with intent line, mini curve and the 50–150 % intensity control; tap to arm.
4. **My ramps**: saved custom ramps; duplicate, rename, delete (with undo).
5. **Slot bindings**: which slot each ramp follows; "Reset ramp learning" link.

Rules that stay exactly as they are: arming writes nothing to the device and starts no heat; a ramp runs only on the next owner-started cycle; arming is disabled while a cycle runs; never-exceed clamps apply; ramps skip ticks and never arm while a stop is requested (N1 S4).

### 3.3 Everywhere else
Home keeps only a one-line ramp hint that deep-links to Ramp. Profiles links to Ramp instead of hosting the editor. Update `AppTab`, intents that open tabs, UI-test identifiers (`tab.*`), `docs/ON_DEVICE_TESTS.md` and `docs/SMOKE_TEST.md` step wording, and the screenshot test.

---

## 4. R3 — Theme engine for Alchemy, then R4 — the Alchemy theme

**Source of truth:** `D:\Research\Alchemical\DESIGN.md` (OPUS MAGNUM I.1), with `opus.css`, `palettes.json`, `specimen.html`, `fonts/`, `reference/`, `tools/transmute.py`. If `D:` is not mounted, stop and ask; do not work from memory of it. CI cannot see `D:`, so every asset the app needs is copied into the repo (§4.4).

**Done when (R3):** the engine can express Alchemy with no `if theme == .alchemy` anywhere in feature views, and the five existing themes render exactly as before.
**Done when (R4):** Alchemy ships across every screen, widget, Live Activity and moment; contrast is recorded; `docs/THEMES.md` is updated; one screenshot run is inspected in a dark palette and in Albedo.

### 4.1 Engine work (R3) — new tokens, no special cases

| Need (DESIGN.md) | Engine change |
|---|---|
| Plates: 0 radius, 1 px hairline, corner registration marks, double rule in Ritual (§7.2) | New `SurfaceStyle.plate`; `ThemedSurface` draws frame and marks; inversion as the pressed/selected state |
| No shadows, blur, glass or gradients (§7.1, §13) | Plate surfaces ignore glass/clay/glow tokens; `glow` nil |
| Stepped motion, no springs (§9) | `ThemeMotion` gains a stepped mode (frame count + duration); `theme.spring` call sites go through one helper that returns a stepped animation for stepped themes |
| Dither-dissolve reveals, inversion flash (§9) | New transition and `CelebrationStyle.dissolve`; Bayer mask drawn in `Canvas`, ordered dither only for anything that animates (§5.2) |
| Dither ramps instead of gradients (§3.1) | `heatStops` can be a dither ramp of one ink; the dial, heat graph and gauges read a fill style, not a gradient |
| CRT overlay: static scanlines + grain (§6) | New `BackdropStyle.crt` and a top overlay that never takes touches; off under Increase Contrast and when the owner switches it off |
| Ritual vs Laboratory per screen (§2) | A per-screen density token (`TScreen(mode:)`) that themes may read; other themes ignore it |
| Segmented progress, never a smooth bar (§7.4) | Progress and gauge components read a "segmented" token |
| Loader = dither breath, nothing rotates (§9) | A themed loader component replaces every bare `ProgressView()` |
| Glyphs as state (§8.2) | State badges accept a theme glyph set, shipped as vector assets, always next to plain text |
| Palette variants inside one theme (D3) | A theme may expose sub-palettes; picker, widgets snapshot and backup carry the choice |

### 4.2 The Alchemy theme (R4)

- **Colour:** base + ink + tint steps (100/72/48/24/12/6) only. `success` and `warning` are ink plus a glyph and text, not new hues. The single alarm colour is for errors and destructive actions, always with △ and a label. True-colour data per D4.
- **Type:** Cormorant Garamond for display (300 at ≥ 40 pt, 400 at 20–40, 500 below), Cinzel caps for the wordmark and plate titles (short strings, +0.14em), IBM Plex Mono for body, controls, tables and numerals. No serif in a control. No blackletter. All three scale with Dynamic Type.
- **Form:** 0 radius everywhere, hairlines, plates with registration marks. Spacing stays on the R1 token scale.
- **Motion:** steps only. Dither-dissolve for reveals, one-frame inversion for confirmations. **Nothing rotates**, including loaders and any ornament. Reduce Motion makes everything instant.
- **Modes:** Home, onboarding, moments, empty states and the theme picker tile are Ritual. Heat, Ramp, Lights, Stats, Care and Settings are Laboratory. 1v1 match screens are Laboratory with Ritual result reveals.
- **The dial** is the centrepiece and must be designed, not reskinned: a ruled instrument (segmented arc in ink, tick marks, mono numerals, phase named in Cinzel), heat shown by dither density rising with temperature. It stays one adjustable accessibility element with the same gestures.
- **Handling:** presses invert; holds fill by stepped cells (hold-to-start reads as a vessel filling); sliders snap on a visible ledger grid; toggles are a framed two-cell switch with ✓/✕. Haptics are short and rigid; sounds follow v1.1 §4.3 (synthesised, one switch) with a dry, mechanical character.
- **Copy:** plain word first. Alchemical language only in screen headings, empty states, loaders and moments (for example the Ready moment may read "Ready · the vessel is at heat"). Buttons, errors and safety text stay plain. Tabs keep their plain names.
- **Imagery:** one to three public-domain plates and sacred-geometry figures from `reference/`, run through `transmute.py`, shown at integer scale only, never as the only carrier of information. No AI-generated imagery.
- **Outside the app:** alternate app icon (a sigil per DESIGN §8.3 that survives 16 × 16), widget palette, Live Activity tint, win effect and dial skin entries where the cosmetic system expects them.

### 4.3 Where iOS and Terpy rules override the style sheet

- Hit targets stay ≥ 44 pt (the sheet's 28/36 px minimums do not apply).
- Text contrast is measured with the CRT overlay on and recorded in `docs/THEMES.md`: ink ≥ 7:1, ink-72 ≥ 4.5:1, alarm ≥ 4.5:1.
- Stop is always the most obvious control on screen during a cycle, even if that needs the alarm colour at full strength.
- Dynamic Type to accessibility sizes, VoiceOver, Reduce Motion, Reduce Transparency and Increase Contrast all keep working.

### 4.4 Assets and licences

Copy into `App/Resources/` only what ships: the font weights used (with `OFL-*.txt`, shown under Settings → About → Font licenses), the chosen plates as 1-bit assets, and the glyph set. Three reference items need credit if used (Rosarium, Apollo Belvedere, the Abydos photo; see `reference/ATTRIBUTION.md`); prefer plates that need none, and credit any that do in About. Record sizes; keep the IPA growth under 2 MB.

---

## 5. R5 — Competitor analysis, then R6 — parity build

### 5.1 R5 is research and a document. No app code.

**Done when:** `docs/research/04-competitor-gap-2026-11.md` exists and the owner has approved the build list in it.

- Re-examine the three products as they are now: **puffsn0w** (`puffsn0w.terpscoops.com`), the **official Puffco app** (Puffco Connect), and **Emberline**. Same method and limits as the existing reports: static analysis of what they publicly serve, public store listings, docs and changelogs. Do not probe their backends, create accounts, or use anyone's credentials. Cite evidence for every claim and mark anything not confirmed [UNCONFIRMED].
- Build Terpy's side of the table from the **code**, not from STATUS or memory. A feature counts as "has" only if it is wired and reachable.
- Output one matrix: feature · which competitors have it · Terpy has / partial / missing · needs device I/O? · needs a server? · safety or guardrail conflict · effort · recommendation (build, build offline equivalent, defer, refuse).

### 5.2 Candidates already visible in the 2026-11-09 research (verify each against the code before listing it as a gap)

| From | Candidate | Note |
|---|---|---|
| puffsn0w | Ramp/curve share: link, QR code, share-card image, camera QR import | Offline, no server. Import must validate and clamp like any ramp. |
| puffsn0w | Telemetry analyzer: pull detection from temperature dips, chamber-health grade from heat-up speed | TerpyKit, pure logic, testable on Windows. |
| puffsn0w | 4-zone brightness (Peak), lantern timeout, host-timed lantern effects | D7 applies. |
| puffsn0w | Guided walkthrough tour; theme customizer; staged BLE diagnostics with remediation advice | Tour and diagnostics fit R1's "honest states". |
| puffsn0w | Bug-report upload | Server. Offline equivalent: export a report file through the share sheet. |
| Puffco app | Mid-cycle temperature and time override (`tmpo`, `timo`) | Device writes during a cycle: needs a safety review and clamps before it is listed as buildable. |
| Puffco app | Battery detail (voltage, time to full, charge source), audit log viewer | Read-only. |
| Puffco app | Firmware update, factory reset, heater tuning | **Refuse.** Hard-blocked by master §12.1. |
| Puffco app | Accounts and cloud | D5. |
| Emberline | Camera-colour and microphone/music light sync | Needs camera/microphone permission strings and must not run during a cycle if it adds BLE traffic (v1.1 §7). |
| Emberline | Session share card (story-size image) | Offline. No consumption bragging in the default copy. |
| Emberline | Per-profile preheat light; vapor level per profile | Check what Lights and the profile editor already cover. |
| Emberline | Leaderboards, follows, realtime 1v1, group sesh, push inbox, referrals, premium | D5. Offline equivalents to consider: pass-and-play 1v1 on one phone, ghost exchange by QR or file. |
| Emberline | Blinkers count, monthly Ranked Points, reward-gated theme | D8. |

This table is a lead list from older research, not a finding. R5 replaces it.

### 5.3 R6 — build the approved list

- "Fully functional" means: reachable in the app, works in Demo against `MockPuffco`, logic in TerpyKit with tests, numbered steps added to `docs/ON_DEVICE_TESTS.md`, and honest labelling of anything not yet proven on the real device.
- One feature group per session if the list is long. Parallel agents only for pieces that touch different files (v1.1 working rule 2).
- Every feature that touches the device gets a line in `docs/PROTOCOL_NOTES.md` for what is assumed and which test step settles it.
- Every new surface is built in all six themes through tokens.

### 5.4 Recommendations report (closes R6)

Write `docs/RECOMMENDATIONS.md`: additions, changes and fixes the builder would make next, each with why, effort, risk and whether it needs the owner, the device or money. Include what was refused or deferred from R5 and what it would take. Include anything found broken along the way that was out of scope to fix.

---

## 6. Guardrails for all of v2 (in addition to master §12 and v1.1 §7)

- **Never start heat.** No new feature, share import, tour, theme effect or shortcut starts, extends or restarts a cycle. An imported ramp is armed only by an explicit tap and runs only on an owner-started cycle.
- **Clamp everything that comes from outside** (QR, link, file): temperatures, times, keyframe counts, string lengths. Reject what does not parse; never partially apply.
- **Hard blocks stay hard**: factory reset, heater tuning, DFU/OTA paths.
- **No new Bluetooth traffic during a cycle** unless the feature is a reviewed, clamped cycle control (the override candidate in §5.2) and the owner approved it in R5.
- **Budget $0, no backend, no accounts, nothing public** unless D5/D6 change that in writing.
- **Do not copy competitors' code, assets, names or wording.** Features are reimplemented from behaviour.
- **Secrets never enter git or chat.**
- **Windows-only dev; macOS minutes are scarce.** `swift test` locally, then CI `kit`, then one IPA per milestone. Screenshot runs: one in R1, one in R4, none elsewhere unless the owner asks.
- **Verify the real deliverable.** Compile-checked is not "works"; say which of the two each claim is.

---

## 7. Milestones

| # | Milestone | Done when | Release |
|---|---|---|---|
| **R0** | Intake | D1–D8 answered and recorded; repo state confirmed (branch, last commit, tests green); STATUS read | — |
| **R1** | Flow, feel, UI fixes (§2) | Audit approved; checklist passes in five themes; screenshots inspected | v1.5.0 |
| **R2** | Heat / Ramp split (§3) | Ramp is its own page; Heat has no ramp configuration; nothing lost | v1.6.0 |
| **R3** | Theme engine for Alchemy (§4.1) | New tokens in; five themes unchanged | — |
| **R4** | Alchemy theme (§4.2–4.4) | Every surface themed; contrast recorded; screenshots inspected | v1.7.0 |
| **R5** | Competitor gap analysis (§5.1) | Report written; owner approves the build list | — |
| **R6** | Parity build + recommendations (§5.3–5.4) | Approved features built, tested, documented; report written | v2.0.0 |

Each milestone ends with the v1.1 close-out: `swift test` on Windows, CI `kit` green, one IPA build where app code changed, new numbered steps in `docs/ON_DEVICE_TESTS.md`, `docs/STATUS.md` and `docs/DECISIONS.md` updated, and the list of what should now work plus the two or three likeliest mistakes. Version numbers are the builder's call; tags are pushed only when the owner says so.

**Safe in parallel:** in R4, fonts/assets, the dial, the dither primitives and the widget palette after R3 lands; in R6, feature groups that touch different files. **Not safe in parallel:** R1 token work, the `AppTab` change in R2, anything in R3.

---

## 8. Open questions

1. D1–D8 above.
2. Has v1.4 been run on the real Proxy yet? If not, R1 changes ride on unproven code; say so in each close-out.
3. Can the Alchemy fonts' Dynamic Type scaling and the CRT overlay hold the contrast floors on the real screen? Settled by the R4 screenshot run and the owner's phone.
4. Does a free-signed sideload accept camera and microphone use for light sync? Confirm on the phone before building on it.
5. Which Puffco models should "parity" cover beyond the Proxy (D7)?
