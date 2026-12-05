# Terpy 3.0 — build prompt

Read `TERPY_MASTER_PROMPT.md` first for the product, protocol and safety rules. This file is the
3.0 build brief: the structure, the visual contract, the slices, and the acceptance criteria. The
reasoning behind it is in `docs/V3_PLAN.md`; the owner settled the open questions in its §9 on
2026-12-05.

**Work one slice per session.** Do not start V3 in the same session as V1. Update `docs/STATUS.md`
at the end of every session, record structural decisions in `docs/DECISIONS.md`, and commit before
triggering CI.

Baseline when this was written: **v2.4.4 (build 16)**, 712 XCTest with 1 skipped, 0 failures,
286 Swift files parse clean, spacing and haptics gates green, one IPA workflow run per release.

---

## 0. What 3.0 is and is not

**Is:** a reorganisation of the existing app into four rooms, built on a real layout system, with
one procedural visual signature (1-bit dither), a verified lighting surface, a session journal, and
Rituals. It promotes features that already exist but are buried.

**Is not:** a protocol rewrite, a new heat path, a new BLE feature, a cloud service, accounts,
purchases, leaderboards, push, firmware, factory reset, heater tuning, auto-start or background
heat. Those remain blocked exactly as in `TERPY_MASTER_PROMPT.md` §12.

The app must keep working in every existing theme. A theme is data; feature views never branch on
`theme.id`.

---

## 1. Locked decisions (owner, 2026-12-05)

1. **Four visible tabs: Dab · Studio · Play · Vault.** Settings stays the gear in each header.
2. **`AppTab` keeps its old raw values.** `home`, `heat`, `ramp`, `lights`, `faceoff` continue to
   decode. Add `studio` and `vault`. Visible tabs are `[.home, .studio, .faceoff, .vault]`; `.heat`,
   `.ramp` and `.lights` stay as hidden routes for deep links and the screenshot harness.
   Play keeps the `.faceoff` raw value so every existing route still lands on Play.
3. **Industrial-instrument visual direction:** near-black tinted ground, one accent, hairline rules,
   oversized numerals, full-bleed bands, and **1-bit Bayer-dithered hero art** generated in the app.
   No imported art, no AI imagery, no new fonts.
4. **Lighting: fix and verify what can be verified.** Anything unproven is labelled and moved under
   Experimental. A capability record is shown in the UI. One owner on-device session is required.
5. **Rituals ship in 3.0.** Applying one selects a profile, arms a ramp, writes a light and sets a
   timer. It never starts heat; hold-to-start remains the only start.
6. **The House is a hall inside Play**, with its own floor and four game tiles, and keeps every
   play-money rule.
7. **A new theme is additive only.** The nine existing themes stay. A dithercore flagship ("Relic")
   may be added only after the primitives work in the existing themes.

---

## 2. Non-negotiable guardrails (repeat in every slice)

- `DeviceStore.startHeat()` stays the only builder of `UserHeatRequest`. No new heat or BLE write
  path. No queued heat, no auto-start, no lock-screen start.
- Clamp every temperature and time. Hard-block factory reset, heater tuning and DFU paths.
- No secrets in git, chat, screenshots or diagnostics.
- No theme removal. No `if theme.id == ...` in `App/Features`. New visual variation is a theme
  capability, a surface token or a primitive.
- System fonts only. Dither is procedural (Bayer thresholding), cached per tile.
- R10/R11 behaviour must not regress: three-tab routes that moved, onboarding, feedback centre,
  widgets and Live Activity, the Dab draw meter (`InhaleMeter`, `CycleRecorder`) and its v2.4.4
  live gate, capsule no-duplicates, direct Faceoff scoring, Bot's Rules / Your Rules heat gating.
- Every control keeps a stable `accessibilityIdentifier`. Every screen keeps a `screen.<id>`
  marker for the screenshot harness.
- Respect Reduce Motion, Reduce Transparency, Increase Contrast and Dynamic Type to
  `AccessibilityXXXL`. One hero per screen, but it must scroll at large sizes rather than clip.
- Windows-only development. Never ask the owner to run a Mac command. Never hand-edit the generated
  `.xcodeproj`; change `project.yml` and regenerate.

---

## 3. Shared architecture notes (apply to every slice)

### 3.1 Routing

- `App/Components/TTabBar.swift`: add `studio`, `vault`; update titles and glyphs; set
  `visibleCases = [.home, .studio, .faceoff, .vault]`.
- `App/Features/Shell/ShellView.swift`: add the two new roots. Studio replaces the old Tune hub;
  Play is the new Play floor; Dab is still `HomeView`; Vault is new.
- Keep `-screen` launch arguments working through `AppTab(rawValue:)`. Add `studio` and `vault` as
  screenshot screens, and keep `home|heat|ramp|lights|faceoff|settings` resolving.
- Deep links (`terpy://ramp`, lighting links) and backup restore must keep working. If a route is
  retired, map it to its new home instead of deleting the handler.

### 3.2 Layout primitives (V1)

Add to `App/Components` and make every later screen use them:

- `Hero` — full-bleed content area, no radius, inset 0, optional dither/image background.
- `Band` — full-width section with a hairline top rule, a small tracked uppercase label, content.
- `RuleRow` — label / value / chevron, 56 pt, no box; accessible as one element.
- `NumberDisplay` — the one numeral style (64–120 pt, monospaced digits) for temp, timer, score.
- `SectionLabel` — the one small tracked label style.
- `DitherField` already exists in `App/Components/Dither.swift` (Bayer tiles cached; maths in
  `TerpyKit`). Extend it with a seeded procedural `DitherArt` (gradients + one silhouette mask) for
  hero art. No bitmap assets.
- `InstrumentDial` already exists and is already selected by `theme.instrumentDial`; reuse it, do
  not fork it.

Type comes from `theme.type` plus one new display scale. Spacing comes from `Space` / `theme.space`.
If a new numeric token is needed, add it to `ThemeSpacing` and the spacing gate, not inline.

### 3.3 Theme capability, not branches

The `Theme` struct already carries `surface`, `palette`, `type`, `motion`, `decorated`, `plate`,
`instrumentDial`, `shape`, `space`, `crt`, `segmented`. Add capability tokens only when a primitive
genuinely needs to vary (for example `heroArt: .dither | .plate | .glass | .none`). A theme that
does not set one gets the shared default. No feature view may read `theme.id`.

### 3.4 Screenshot harness

`UITests/TerpyScreenshots/TerpyScreenshots.swift` drives `-demo -screenshotMode -theme -screen`.
Add the new screens (`studio`, `vault`, and a Play capture) and keep the existing names. Do not
delete legacy captures in the same slice that changes them; replace them once the new screen is
stable.

---

## 4. Slices

Each slice lists **deliverables**, **acceptance**, and **verification**. A slice is done only when
the acceptance list is true on a built app or a captured screenshot — not when the code is written.

### V0 — Baseline and contract

**Deliverables**

- `docs/V3_PLAN.md` and this prompt are committed.
- Record the current app's real screens as the comparison baseline. Fold the capture into V1's
  screenshot run instead of spending a separate run; name the artifact set clearly.
- Write `docs/V3_DESIGN.md` with the token table: spacing roles, type scale, hero/band/row
  geometry, accent usage, dither densities, motion durations. Keep it short enough to enforce.

**Acceptance**

- The four tabs, the theme list (9), the current test count and the CI budget are recorded as the
  baseline.
- `docs/V3_DESIGN.md` names every token a slice may use, and no slice invents a token outside it.

**Verification:** docs only. No IPA run.

---

### V1 — Layout system and visual foundation

**Deliverables**

- `Hero`, `Band`, `RuleRow`, `NumberDisplay`, `SectionLabel`, `DitherArt` primitives.
- Shared hero/band geometry tokens; the display scale; the row height; motion tokens.
- Extend `scripts/check-spacing.ps1` to the new primitives.
- Add `scripts/check-ui-contract.ps1`: fails on `theme.id ==` / `theme.id !=` in `App/Features`,
  on `Font.custom(` in app code, and on direct `Color(`/`.gradient` in feature views where a palette
  token exists. Allow explicit `// ui-ok: <reason>` exceptions, same style as the spacing gate.
- A small internal "primitives" preview screen, Demo-only, reachable by a screenshot argument, so
  the primitives can be reviewed without redesigning a real screen.

**Acceptance**

- Every primitive renders in all nine themes without a theme-id branch.
- The preview at default and `AccessibilityXXXL` sizes shows no clipping and no competing second
  hero.
- No feature screen has changed behaviour yet; existing screenshot screens still resolve.
- 712 XCTest still pass; parse clean; spacing, haptics and the new UI gate pass.
- Screenshot run includes the baseline (V0) plus the primitives preview.

**Verification:** IPA + screenshots. Judge the images on a real display, not only by file count.

---

### V2 — Dab: Prep and Live

**Deliverables**

- Split `App/Features/Home/HomeView.swift` into `DabPrepView` and `DabLiveView`, chosen by cycle
  phase. Same tab, no tab switch. The Prep↔Live change is the signature motion.
- **Prep** is one screenful at default type: slim status line, 300 pt dial (hero), profile line,
  full-width hold-to-dab, three look dots, one last-session line. Nothing else competes.
- **Live** hands the screen to the instrument: smaller dial, full-bleed graph, draw meter, largest
  timer, pinned Stop + Boost. On end, the recap replaces the console, then Prep returns.
- Move every removed card to a real destination. Required mapping:
  quick presets → profile cartridge tap; live briefing → contextual strip only while relevant;
  session card / recap / recent cycles → Vault Journal (stub acceptable in V2); theme invite →
  Settings → Appearance; profiles entry → Studio; ramp hint → Studio; link/timing notes → Settings
  → Device; timers disclosure → a single contextual row only while a timer is armed; care rows →
  Care destination; Today / House row → Play; look chips → the three look dots.
- Keep contextual strips for link lost, device-button cycle, pending write and failed stop. One
  strip above the action, never a card in the scroll.
- Keep the draw meter, live pulls, hit time, boost, Stop, emergency stop and confirmation of a
  clamped request exactly as they behave in v2.4.4.

**Acceptance**

- Opening Dab shows the dial and one primary action; no second card at hero weight.
- On a 6.1-inch phone at default type, Prep fits without scrolling. At `AccessibilityXXXL` it
  scrolls without clipping.
- Starting a cycle changes the screen state in place; no tab change. The graph and meter are
  readable at arm's length.
- Stopping, boosting, a lost link, a device-button cycle and an emergency stop are all reachable
  and behave as before.
- Every moved feature is reachable in two taps or fewer from its stated destination.
- One real Proxy cycle: soft pull counts, heat-up does not, one rip stays one pull.

**Verification:** IPA + screenshots + on-device checklist. This is the slice the owner judges on
the phone.

---

### V3 — Studio: rack, Profile workbench, Ramp workbench

**Deliverables**

- `StudioView` replaces `TuneView` at the `.ramp`/`.studio` root. A rack of three modules: Profile
  cartridge, Ramp sparkline, Light ring with a truth line. The Light module links to V4's Lab;
  until then it shows the current ring and a plain "not verified yet" line.
- **Profile workbench:** existing `ProfilesView` reworked as visual cartridges (name, temp, time,
  colour), four-slot rack, active slot marked, presets as a shelf. Editing shows the clamp result
  before it writes.
- **Ramp workbench:** existing `RampView` / `RampCurveChart` reworked full-width, named shapes,
  armed/running state and write result. Binding a ramp to a slot stays an explicit choice.
- Profile and ramp writes keep going through the existing stores; no new write path.

**Acceptance**

- The Studio hub shows the real active profile, real armed ramp and real light state; no placeholder
  values on a connected device.
- Selecting a profile, editing one and arming a ramp all work exactly as before, including the
  clamp result and the blocked-Ready reasons.
- The rack fits one screenful at default type; the workbenches are pushed, not nested cards.
- Screenshot: Studio in Signal / Foundry / Vellum / Alchemy plus one legacy theme.
- One on-device profile write and one ramp arm.

**Verification:** IPA + on-device checklist.

---

### V4 — Lighting truth, then the Light Lab

Do this pass before designing a prettier Lights screen.

**Deliverables**

- Add a feature-level capability record in `TerpyKit/Lighting` (next to `LightingCapability`):
  one state per feature — **verified**, **sent unconfirmed**, **unsupported** — plus the evidence
  (read-back, visible change, owner confirmation, date, build). Persist it per device in the app.
- Feed it from `LightingLedger` / `LanternService` results. Do not guess and do not infer from a
  successful write alone.
- Matrix to prove or label: lantern on/off, stealth, brightness, still colour, gradient/moods,
  tempo/density, inhale-reactive, auto-off, per-phase lighting, sunset fade, presets (local only).
- `Light Lab`: big ring, colour controls, mood tiles, tempo/density, per-phase timeline, auto-off,
  presets, and a capability panel built from the record. Every control shows its truth state.
- Extend the existing Test lantern to test gradients, one mood, timer and brightness with one plain
  answer per step.
- Anything unproven is **labelled and moved under Experimental**. Delete a control that cannot be
  made honest rather than letting it look confirmed.

**Acceptance**

- No control looks confirmed unless the record says verified.
- The ledger export and the capability panel agree.
- One owner on-device session records the Last writes ledger for: still colour, one mood, brightness,
  timer, and per-phase (one cycle).
- `swift test` covers the capability state machine (verified / unconfirmed / unsupported, evidence
  required, no downgrade without a new observation).

**Verification:** IPA + on-device session. This slice is allowed to shrink the feature set.

---

### V5 — Play floor

**Deliverables**

- `PlayView` at the current `.faceoff` root: Daily hero (bot portrait in dither, mode, temp, PLAY,
  streak/level/quests strip), then two hall tiles — **Face Off** and **The House**.
- Face Off hall pushes the existing `FaceoffView` flow (lobby, roster, calibration, match, trophy
  shelf). Do not rewrite match logic.
- House hall pushes `HouseView` with its four games as first-class tiles; keep every play-money rule
  (no purchases, no real money, no timers, no notifications).
- Quests, streak and level become one strip; the full quest list is one tap away.
- Remove the House entry rows from Home and the Faceoff lobby once the hall exists.

**Acceptance**

- The Daily challenge is the first thing on Play and starts in one tap on Demo.
- Faceoff and House are each one tap from Play and look like destinations, not settings rows.
- House balance and the four games are visible without entering a game.
- No match, wager, capsule or scoring logic changed.
- Screenshots: Play, Faceoff hall, House hall in Signal / Foundry / Vellum.

**Verification:** IPA + screenshots on Demo. No hardware required.

---

### V6 — Vault

**Deliverables**

- `VaultView` at the new `.vault` root: Journal, Collection, Trophies, Stats.
- **Journal:** group recorded cycles into sessions (same profile, gap ≤ 20 min), one page per
  session: timeline, temperature curve, draw breakdown, score, lighting, duration, share card.
  Put the grouper in `TerpyKit` with tests; do not invent a second session model.
- **Collection:** reuse `CollectionView`, `StickerBookView` and the capsule catalog; show owned /
  total and "what is left".
- **Trophies:** reuse Faceoff trophies and personal bests; show per-bot progress and rank history.
- **Stats:** reuse `StatsView` / `StatsCharts`, one level down.
- Nothing in the Vault starts heat or writes to the device.

**Acceptance**

- A real recorded cycle appears in the Journal after the app relaunches, with a shareable card.
- Demo data produces a believable Vault with no empty placeholder boxes.
- Collection completion counts match the existing collection screen exactly.
- Trophies match Faceoff history exactly.
- Session grouping has unit tests for gap, profile change and midnight boundaries.

**Verification:** IPA + screenshots. No hardware required.

---

### V7 — Rituals, polish, final build

**Deliverables**

- `Ritual` model in `TerpyKit`: name, profile id, optional ramp preset id, optional light preset id,
  optional timer minutes, created/updated. Codable, versioned, included in backup/restore.
- Studio Rituals shelf and a one-tap apply from Studio (and optionally the Dab look row).
  Applying selects the profile, arms the ramp, writes the light and sets the timer through the
  existing stores. **It never calls startHeat.**
- Onboarding polish: keep the four screens, end on a real dab, mention the four rooms in one line
  each. No Bluetooth lecture.
- Accessibility pass: VoiceOver labels and order, 44 pt targets, Reduce Motion, Increase Contrast,
  largest Dynamic Type on Dab Live, Studio rack, Play and Vault.
- Final `docs/V3_DESIGN.md`, update notes, version 3.0.0.

**Acceptance**

- Applying a ritual produces the same state as doing the four steps by hand, and the hold-to-start
  gate is still the only way heat begins.
- A ritual survives backup → restore and an app relaunch.
- VoiceOver can reach every primary action in each room; no control is an unlabelled glyph.
- Largest type does not clip a number, a Stop button or a tab label.
- One real Proxy cycle after applying a ritual.

**Verification:** IPA + screenshots + on-device checklist.

---

## 5. Versioning and CI budget

Default versions (change only with a reason recorded in `docs/DECISIONS.md`):

| Slice | Version / build | CI |
|---|---|---|
| V1 | 2.5.0 / 17 | 1 IPA + 1 screenshot run |
| V2 | 2.5.1 / 18 | 1 IPA + 1 screenshot run |
| V3 | 2.6.0 / 19 | 1 IPA |
| V4 | 2.6.1 / 20 | 1 IPA |
| V5 | 2.7.0 / 21 | 1 IPA + 1 screenshot run |
| V6 | 2.7.1 / 22 | 1 IPA + 1 screenshot run |
| V7 | 3.0.0 / 23 | 1 IPA + 1 screenshot run |

Rules:

- Run `swift test`, `swiftc -parse` and both gates locally **before** any CI trigger. A failed CI
  run spends the same minutes as a successful one.
- One IPA run per slice. If it fails on an app type error, fix it and reuse the same run count only
  when the workflow supports re-run; otherwise treat the second run as the slice's run and record
  why.
- Do not run the screenshot workflow for V3 or V4; judge those on device or by the IPA.
- Keep `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` equal for the app and the widget in
  `project.yml`.
- Download the artifact to `build-output/v3-<slice>/` and verify `Info.plist` version, the widget
  embed and at least one new symbol before calling the slice built.

Verification commands from the repo root (PowerShell):

```powershell
cd Packages\TerpyKit; swift test; cd ..\..
$files = Get-ChildItem -Recurse App,Extensions,Packages\TerpyKit\Sources -Filter *.swift |
  Select-Object -ExpandProperty FullName
foreach ($f in $files) { & swiftc -parse $f 2>&1 | Where-Object { $_ } }
powershell -ExecutionPolicy Bypass -File scripts\check-spacing.ps1
powershell -ExecutionPolicy Bypass -File scripts\check-haptics.ps1
powershell -ExecutionPolicy Bypass -File scripts\check-ui-contract.ps1
```

`swift test` exits 1 because of an existing OneDrive symlink warning. **0 failures** is the result;
do not "fix" the exit code by disabling tests.

---

## 6. Definition of done for any slice

1. Acceptance list above is demonstrated, not just coded.
2. No guardrail broken; the R10/R11 regression list still works.
3. `docs/STATUS.md`, `docs/DECISIONS.md` and `docs/UPDATE_NOTES.md` updated in the same session.
4. Version bumped in `project.yml`; no `.xcodeproj` edited.
5. Local gates green; CI result recorded with the run id and artifact path.
6. Commit message names the slice, e.g. `V2: split Dab into Prep and Live`.
7. Hardware items are listed explicitly as verified or still unverified. Never claim a device
   behaviour that was not observed on the device.

---

## 7. Stop and ask the owner when

- A slice would need a new heat, BLE or lighting write beyond what `DeviceStore` / `LightingStore`
  already do.
- A lighting control cannot be verified and deleting it would remove a feature the owner uses.
- A visual direction would require imported art, a paid font or a new dependency.
- The four-tab bar cannot fit at `AccessibilityXXXL` without changing the one-hand promise.
- Two slices would need the same CI run to stay within budget; ask which one to defer.
