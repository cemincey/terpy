# V3 Design Contract

Status: **V0 contract (2026-12-05)**. This is the token/geometry contract for Terpy 3.0 slices.
No slice may invent a spacing, type, motion, or geometry value outside this file or the existing
`Space` / `theme.space` / `theme.type` / `theme.motion` tokens except a documented `// ui-ok:` /
`// space-ok:` exception.

## Baseline (V0)

- App: Terpy `2.4.4` (build `16`), iOS 26.0 min, widget embedded, unsigned IPA via CI.
- Tests: `712` XCTest, `1` skipped, `0` failures (Windows `swift test` in `Packages/TerpyKit`; exit
  code 1 is the known OneDrive symlink warning, not a test failure).
- Parse/gates: `286` Swift files parse clean; `check-spacing.ps1` and `check-haptics.ps1` green.
- Themes (9, all kept): `glassware`, `softClay`, `tagged`, `sage`, `grandaddyPurp`, `alchemy`,
  `signal`, `foundry`, `vellum`.
- Visible tabs today (R10): `Dab · Tune · Play` (`AppTab.visibleCases = [.home, .ramp, .faceoff]`);
  hidden routes: `heat`, `lights`.
- R16 (2026-12-10) visible tabs: `Dab · Profiles · Stats · Play` (`[.home, .studio, .stats, .faceoff]`); supersedes the target below.
- V3 visible tabs target: `Dab · Studio · Play · Vault` (`[.home, .studio, .faceoff, .vault]`);
  hidden routes remain `heat`, `ramp`, `lights` for deep links/screenshot harness.
- Screenshot harness screens today: `welcome, themes, bluetooth, scan, claim, firstDab, home, heat,
  ramp, lights, faceoff, settings` (plus `contrast`/palette runs). V1 adds `primitives`; V2+ adds
  `studio`, `vault` and a Play capture while keeping existing names resolving.
- CI budget rule: one IPA run per slice; screenshot runs only for V1/V2/V5/V6/V7 (V0/V3/V4 none).
  Run local gates before any CI trigger.

## Layout primitives (V1+)

| Primitive | Role | Geometry |
|---|---|---|
| `Hero` | Single dominant instrument/content area. One per screen. | Full-bleed (inset 0 to content edge), no corner radius, no card chrome. Content padding uses `Space.l` horizontal only when text needs it; dial/art may bleed. |
| `Band` | Full-width section. | Top hairline rule `1 pt` (`theme.shape.hairline` or 1), content inset `Space.l` horizontal, `Space.l` vertical; gap between bands `Space.xl` (24) or `Space.xxl` (32) per screen density. |
| `RuleRow` | Label / value / chevron row. | Min height `56 pt`; horizontal inset `Space.l`; vertical inset `Space.m`; no box/background card. Whole row is one accessible element. |
| `NumberDisplay` | Dominant numeric readout (temp/timer/score). | Uses `theme.type.numeralsHero` or new display numeral token; monospaced digits; alignment `.firstTextBaseline` where paired with a unit label. |
| `SectionLabel` | Small tracked section label. | Uses section-label type token below; uppercase/tracked; never a heading-sized card title. |
| `DitherArt` (V1) | Procedural 1-bit hero art. | Built from `DitherField` + seeded gradients/silhouette mask; Bayer thresholding only; cached per size+seed+palette. No bitmap assets, no imported art. |

## Spacing tokens

Use existing tokens first:

| Token | Value | Use |
|---|---|---|
| `Space.xs` | 4 | tight internal gaps, icon/text gap |
| `Space.s` | 8 | small control gaps |
| `Space.m` | 12 | row/internal stack gap (`theme.space.rowGap`) |
| `Space.l` | 16 | screen margin / card padding (`theme.space.margin`, `cardPadding`) |
| `Space.xl` | 24 | section gap (`theme.space.sectionGap`) |
| `Space.xxl` | 32 | large section/hero separation (V3 use) |
| `theme.space.margin` | 16 | horizontal screen edge |
| `theme.space.blockGap` | 12 | block gap inside screens |
| `theme.space.sectionGap` | 24 | gap above section label |
| `theme.space.cardPadding` | 16 | card interior |
| `theme.space.cardPaddingCompact` | 12 | compact card interior |
| `theme.space.rowGap` | 12 | row/control gap |
| `theme.space.captionGap` | 4 | title-to-caption |

V3 additions allowed in V1 (add to `ThemeSpacing` + `Space` only if needed):
- `rowHeight = 56` (RuleRow min height; may be a constant in component until tokenized).
- `heroInset = 0` (semantic; Hero has no inset).
- `bandGap = 24` (maps to `Space.xl`; prefer existing token).
- `bandRule = 1` (maps to hairline; prefer `theme.shape.hairline`).

No other numeric spacing literals in feature views/components without `// space-ok:`.

## Type tokens

Existing semantic type (`theme.type`): `screenTitle/display`, `sectionTitle/title`, `bodyCopy/body`,
`captionText/caption`, `dataValue/numerals`, `actionLabel/label`, plus `numeralsHero`,
`numeralsSmall`, `headline/callout`.

V3 display scale (add in V1, system fonts only):
- `displayNumber`: `Font.system(size: 72, weight: .semibold, design: .rounded).monospacedDigit()`
  (default large number; 64–120 pt range allowed only through this token's size variants).
- `heroNumber`: alias/size variant for 96–120 pt hero numerals where needed (Dab Live timer/score).
- `sectionLabel`: small tracked uppercase label. Implement as `theme.type.caption`/`label` sized
  font with tracking (e.g. 1.2–1.8) and uppercased text; no new font family.

Rules:
- System fonts only (`Font.system`, `.custom` forbidden by V1 UI gate except `// ui-ok:` for existing
  licensed Alchemy/Tagged faces already in theme typography).
- Numerals use monospaced digits.
- No feature view picks a raw font size except through theme typography or the V1 display token.

## Color / surface rules

- One accent per theme for state only (`theme.palette.accent` / `accentText` / semantic state
  colours). No decorative accent use.
- Feature views read `theme.palette`, `theme.surface`, `theme.shape`, `theme.glow`, `theme.plate`;
  no `theme.id ==` / `!=` in `App/Features` (V1 gate).
- Direct `Color(...)` / `.gradient` in feature views is disallowed where a palette token exists
  (V1 gate, with `// ui-ok:` exceptions for true-colour device/light swatches per D4 history).
- Dither art tints come from the active theme palette (ink/base/accent), not hard-coded colours.

## Motion tokens

Existing: `theme.motion.response`, `damping`, `spring`, `crossfade`, `stepped`, and `theme.reduceMotion`.

V3 motion roles:
- `Prep <-> Live` transition (Dab): uses `theme.spring` / `theme.crossfade`; duration follows theme
  motion. Under Reduce Motion, state changes are instant (no slide/scale).
- Ramp curve draw / light ring settle: 180–320 ms equivalent, or stepped per theme; never idle-loop.
- No idle loops, no parallax, no confetti outside an existing win moment. Reduce Motion honoured by
  construction.

## Haptics / feedback

- All haptics go through `FeedbackCenter` / `Haptics` service per existing gate.
- No direct `UIImpactFeedbackGenerator` / raw `Haptics.*` outside allowed files.

## Accessibility

- Every control keeps a stable `accessibilityIdentifier`.
- Every screen keeps `screen.<id>` marker for screenshot harness.
- 44 pt minimum tap targets.
- Support Reduce Motion, Reduce Transparency, Increase Contrast, Dynamic Type through
  `AccessibilityXXXL` (or existing cap where intentionally constrained; pinned chrome may cap at
  `xxLarge` as today). One hero per screen, but no clipping at large type.
- RuleRow is one accessible element (label + value + affordance).

## V3 routing contract

- Add `AppTab.studio`, `AppTab.vault`.
- Visible cases become `[.home, .studio, .faceoff, .vault]`.
- Keep raw values `home, heat, ramp, lights, faceoff` decoding; add `studio, vault`.
- `heat`, `ramp`, `lights` remain hidden routes.
- Existing screenshot `-screen` values keep resolving (`home|heat|ramp|lights|faceoff|settings`).

## Out of scope for V0

No feature/UI code changes, no new primitives, no CI run. V1 implements the primitives and gates.
