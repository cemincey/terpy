# Terpy — Themes

Written spec for the nine themes (docs/spec/01-core.md §8; Sage and Grandaddy Purp: docs/spec/02-v1.1.md §3; Signal, Foundry and Vellum: R9). **Keep in sync with code:**
tokens live in `App/Theme/Theme.swift` (types), `App/Theme/Themes.swift` (values),
`App/Theme/Surfaces.swift` (surface drawing), `App/Theme/Backdrop.swift` (backdrops, Sage's leaf shadows, Tagged decoration) and `App/Theme/AlternateIcons.swift` (app icons).

## System

- A `Theme` value is resolved in `RootView` from the chosen `ThemeID` plus a `ThemeContext`
  (dark/light, Dynamic Type size, Reduce Transparency, Increase Contrast, Reduce Motion — system
  setting OR the in-app override) and injected as `@Environment(\.theme)`.
- Tokens: `palette` (background, backgroundAlt, surface, surfaceRaised, textPrimary, textSecondary,
  accent, accentText, onAccent, accent2, heatStops, success/warning/danger, stroke, clay shadow pair,
  track), `type` (display, celebration, title, headline, body, callout, caption, label, numeralsHero,
  numerals, numeralsSmall), `shape` (card/control radius, hairline, outline, hard offset, clay
  offset/blur), `motion` (spring response/damping + reduced variant), `surface` (glass/clay/sticker),
  `haptic`, `symbolWeight`, `appIconName`, `decorated`.
- **Engine tokens (v1.1 N2).** Feature views never ask "which theme is this?"; they read:
  - `supportsLight` — false = dark-only (Tagged, Sage, Purp). `AppModel` forces dark and both
    pickers preview dark from it (via `ThemeCatalog.supportsLight`).
  - `ambient: AmbientEffect` — `.none, .vapor` (Glassware wisps), `.leaves` (Sage specks, 16
    particles, cap 20), `.neon` (Purp halo breathing with the heater). Read only by `TDial`, only
    while a cycle runs, off under Reduce Motion and when the dial is not animated.
  - `glow: ThemeGlow?` — colour (nil = the profile colour), radius, opacity, `onControls`. Glassware:
    dial heat fill only. Purp: also the selected tab, selected chips/segments, primary button, toggles
    that are on and the slider thumb (`View.themeGlow`). Halved under Increase Contrast
    (`Theme.glowColor`) and halved again while pressed. Glow is never the only sign of state: the
    ✓/✕ knob, selection ring, bold labels and phase name stay.
  - `backdrop: BackdropStyle` — `.mesh(colors, driftSeconds:)`, `.flat`, `.wall`, `.canopy(colors)`,
    `.void(colors)`. Reduce Transparency → the solid `background`.
  - `celebration: CelebrationStyle` — `.embers, .clayPop, .spray, .leaves, .neonPulse` (read by
    `CelebrationBurst`).
  - `glassTint: GlassTint?` (tint colour, tint strength, 1 pt white rim) and `bevel` — drawn by
    `ThemedSurface` for `SurfaceStyle.glass`. `pressedSink` (pt a pressed control sinks) and
    `primaryArrow` (primary buttons that navigate end in an arrow, `TButton(navigates: true)`).
  - `widget: WidgetPalette` (background, text, accent, accent2 as hex) — written into the App Group
    snapshot; the extension's `WidgetStyle` reads it (widget background, Live Activity tint) and falls
    back to the original plum/Ember colours when absent.
  - `appIconName` — alternate icon set for "Match icon to theme" (Settings → Theme, default off,
    because iOS shows an alert on every icon change). Sage `AppIcon-Sage`, Purp
    `AppIcon-GrandaddyPurp`; the others nil = the primary Tagged "T".
- **Accent vs accentText:** `accent` is for fills (primary button, progress, selected segment).
  `accentText` is the same hue adjusted where needed so it passes 4.5:1 as text on that theme's
  background. Feature views use `accentText` for text, icons and thin strokes.
- Components (`App/Components`): `TDial`, `TGauge`, `TCard`, `TButton`, `TToggle`, `TSlider`,
  `TSegmented`, `TSheet` (`.tSheet`), `TTabBar`, `TBadge`, plus `TScreen`/`TScreenHeader`/`TSectionLabel`.
  `TChart` is deferred to M8 (Stats). Feature views contain no hard-coded colors or fonts; the only
  literal colors outside `App/Theme` are device LED swatches (data) and demo profile colors (data).
- Switching themes crossfades (`.id(themeID)` + opacity transition, 0.3 s; 0.15 s under Reduce Motion).
- State is never color-only: toggles show ✓/✕ in the knob, selections add a ring/inset/weight change,
  badges always carry an icon + text, the dial phase ring bolds the current segment and prints the phase name.
- Hit targets ≥ 44 × 44 pt (buttons 54 pt tall, chips/segments/rows 44 pt minimum, tab items 52 pt).

## Glassware (default) — light + dark

| Token | Dark | Light |
|---|---|---|
| background | `#0B0E12` + mesh teal `#0F3B3F`, amber `#6B3A12`, violet `#2A1F4D` | `#EEF2F5` + pale teal `#CDE9EA`, peach `#F8DCC8`, lilac `#E2DAF2` |
| surface (Reduce Transparency) | `#161B22` | `#FFFFFF` |
| textPrimary / textSecondary | `#F2F5F7` / `#A7B3BF` | `#0E1419` / `#4A5763` |
| accent (Ember) / accentText | `#FF8A3D` / `#FF8A3D` | `#FF8A3D` / `#B04A0C` |
| onAccent | `#1A0E05` | `#1A0E05` |
| accent2 (Ice) | `#7FE3FF` | `#0B6F8A` |
| heat gradient | Ice `#7FE3FF` → `#FFC46B` → Ember → `#FF4D2E` | same |

  accentText ring). iOS 26 is the deployment target (2026-11-11), so there is no material fallback;
  accentText ring); iOS 18–25 `.ultraThinMaterial` + 1 px white-18% stroke + top specular gradient;
  Reduce Transparency → solid surface + hairline.
- Backdrop: 3×3 `MeshGradient` drifting on a 30 s loop (static under Reduce Motion and in screenshots).
- Type: SF Pro (text styles, Dynamic Type); numerals SF Pro Rounded semibold, monospaced digits. No bundled fonts.
- Shape: continuous corners, 24 pt cards, 16 pt controls, capsule buttons, hairline strokes.
- Motion: spring response 0.35, damping 0.8. Vapor wisps above the dial while heating
  (Canvas + TimelineView, 24 particles, off under Reduce Motion).

## Soft Clay — light + dark

| Token | Light | Dark |
|---|---|---|
| background / surface | `#E6E1DA` | `#26282C` |
| highlight shadow | `#FFFFFF` @ 70% (−6, −6, blur 12) | `#34373C` |
| depth shadow | `#A39B90` @ 55% (6, 6, blur 12) | `#151618` |
| textPrimary / textSecondary | `#2B2724` / `#5E5750` | `#ECE7E1` / `#B4ADA5` |
| accent (Kiln Orange, fills) | `#E86A33` | `#FF7D45` |
| accentText | `#9E3F16` (deeper firing of Kiln; spec value is only 2.5:1 as text) | `#FF7D45` |
| onAccent | `#2B2724` | `#1E1A17` |

- One accent only (Kiln). Raised = two-shadow extrusion; pressed = inset (blurred inner strokes);
  selected = inset + accent text + 2 pt accent ring. Increase Contrast adds 1 pt borders.
- Type: SF Pro Rounded throughout; rounded semibold tabular numerals.
- Shape: 28 pt cards, 20 pt controls; the dial is an extruded knob in an inset track with a pointer
  that rotates with the target temperature.
- Motion: response 0.45, damping 0.85; haptic style rigid.

## Tagged — dark only

| Token | Value |
|---|---|
| background | `#101010` + procedural grain at 3% (seeded Canvas, no photo textures) |
| surface (Asphalt) / raised | `#1C1C1C` / `#262626` |
| text (Paper) / secondary | `#F4F1EA` / `#B9B4AA` |
| accent (Acid) / accent2 (Hot Pink) | `#B6FF3B` / `#FF3DA5` |
| also in heat gradient | Electric Cyan `#2EE6FF`, Safety Orange `#FF7A1A` (warning) |
| onAccent | `#101010` |

- **At most two accents per screen:** UI uses Acid (fills, accent text) + Hot Pink (sticker shadows,
  spray, marker underline, drip). Cyan/Orange appear only inside the heat gradient and warning badges.
- Fonts (both SIL OFL 1.1, unmodified, from `github.com/google/fonts`, license files bundled in
  `App/Resources/Fonts/` and shown in Settings → About → Font licenses):
  - **Sedgwick Ave Display** (`SedgwickAveDisplay-Regular.ttf`) — screen titles (`type.display`) and
    celebration scores (`type.celebration`) only. Never body, settings or data.
  - **Space Grotesk** (`SpaceGrotesk[wght].ttf`, variable 300–700, default instance Light) — all UI
    text and numerals; weights set through the `wght` variation axis, scaled with Dynamic Type.
  - License files are renamed `SedgwickAveDisplay-OFL.txt` / `SpaceGrotesk-OFL.txt` (both upstream
    files are called `OFL.txt` and would collide in the app bundle); their text is unmodified.
- Shapes: sticker cards with 3 pt Paper outline + 6 pt hard offset shadow (no blur). Only
  decorative stickers rotate (the 1v1 score sticker, −1.5°); data cards never do.
- Decoration lives only in headers, empty states, celebrations and the faceoff screen: marker
  underline on screen titles, spray stroke under the active tab, one drip divider (1v1 only).
- Icons: SF Symbols heavy weight. Custom marker-style tab glyphs are a later polish item.
- Motion: response 0.25, damping 0.7; Reduce Motion falls back to fades.

## Sage — dark only

Concept: a greenhouse at dusk. Frosted glass over deep moss with soft leaf shadows; quiet, slow, editorial.

| Token | Value |
|---|---|
| background / backgroundAlt | `#18211B` / `#1F2B23` |
| backdrop `.canopy` | mesh `#121A15`, `#2E4034`, `#36503C` (lightest allowed), plus four procedural leaf silhouettes (`LeafShape`, SwiftUI `Path`), all darker than the mesh, blur 34 pt, 25 % opacity, swaying on a 40 s loop (15 fps); static under Reduce Motion and in screenshots; omitted under Reduce Transparency. No photos or stock art. |
| surface / surfaceRaised (Reduce Transparency) | `#243028` / `#2D3B31` |
| glass | `Glass.regular` tinted Sage `#B9D3A0` at 10 %, 1 pt rim white 22 % (45 % under Increase Contrast) |
| textPrimary / textSecondary | `#F1F4EC` / `#B4C2B0` |
| accent / accentText / onAccent | `#B9D3A0` / `#B9D3A0` / `#16210F` |
| accent2 (Dew) | `#E6DDB8` |
| heat gradient | `#A8D5BA` → `#E3E6A1` → `#F0B45E` → `#E2704A` |
| success / warning / danger | `#8FD694` / `#F0C05A` / `#F08A7B` |
| type | titles and celebration numerals system serif (New York); body SF Pro; numerals SF Pro Rounded semibold, monospaced digits |
| shape | cards 28 pt, controls 18 pt, capsule buttons, hairline strokes |
| motion / haptic | spring 0.45 / 0.85; soft |
| ambient / glow / celebration | `.leaves` / none / `.leaves` |
| primary button | pale Sage capsule, dark text, trailing arrow where it navigates |
| icon / widget | `AppIcon-Sage` / bg `#18211B`, text `#F1F4EC`, accent `#B9D3A0`, accent2 `#E6DDB8` |

## Grandaddy Purp — dark only

Concept: smoked glass slabs floating in the dark, lit from inside by violet. Monochrome purple;
depth comes from bevels and glow.

| Token | Value |
|---|---|
| background / backgroundAlt | `#07050D` / `#0E0A18` |
| backdrop `.void` | mesh `#07050D`, `#1A0F33`, `#2A1458`; centre point drifts on a 45 s loop; static under Reduce Motion and in screenshots |
| surface / surfaceRaised (Reduce Transparency) | `#151022` / `#1E1730` |
| glass | `Glass.regular` tinted violet `#8A46FF` at 14 %, plus a bevel: 1.5 pt top-left edge gradient white 35 % → 5 % and a soft inner shadow on the bottom edge (also drawn on the solid Reduce Transparency surface) |
| textPrimary / textSecondary | `#F3EEFF` / `#B3A8CC` |
| accent / accentText / onAccent | `#8A46FF` / `#C4A1FF` / `#FFFFFF` (do not lighten the fill: white on `#9B5CFF` is only 3.9) |
| accent2 (Frost) | `#D6C4FF` |
| heat gradient | `#5B8CFF` → `#8A46FF` → `#E05CFF` → `#FF5C8A` |
| success / warning / danger | `#6EE7A8` / `#FFC857` / `#FF7A90` |
| glow | accent `#8A46FF`, radius 18, opacity 0.55 on the selected tab, selected chips/segments, primary button, toggles that are on, slider thumb, and the dial's fill and head while a cycle runs; halved under Increase Contrast |
| type | SF Pro; numerals SF Pro Rounded semibold, monospaced digits |
| shape | cards 26 pt, controls 18 pt, capsule buttons |
| motion / haptic | spring 0.30 / 0.75; soft |
| ambient / celebration | `.neon` (halo along the heat fill breathes on a 3 s cycle, reach and strength scale with heater temperature) / `.neonPulse` |
| pressed | sinks 2 pt (static offset, kept under Reduce Motion) and the glow dims; no device-motion parallax |
| icon / widget | `AppIcon-GrandaddyPurp` / bg `#0E0A18`, text `#F3EEFF`, accent `#C4A1FF`, accent2 `#D6C4FF` |

## Contrast record (WCAG ratio, checked 2026-11-10)

| Pair | Ratio |
|---|---|
| Glassware dark text / sec on `#161B22` | 15.8 / 8.1 |
| Glassware dark Ember on `#161B22` | 7.4 |
| Ember fill with onAccent `#1A0E05` | 8.1 |
| Glassware light text / sec / accentText on `#EEF2F5` | 16.5 / 6.6 / 4.9 |
| Soft Clay light text / sec / accentText on `#E6E1DA` | 11.4 / 5.5 / 5.1 |
| Soft Clay light onAccent on Kiln fill | 4.6 |
| Soft Clay dark text / sec / Kiln on `#26282C` | 12.0 / 6.7 / 5.8 |
| Tagged Paper / sec / Acid / Pink on `#1C1C1C` | 15.1 / 8.3 / 14.1 / 5.2 |
| Tagged onAccent on Acid / Pink | 15.7 / 5.9 |
| Sage text / sec / accent on `#243028` | 12.4 / 7.4 / 8.4 |
| Sage onAccent on Sage fill | 10.2 |
| Sage text / sec / danger on raised `#2D3B31` | 10.6 / 6.3 / 4.8 |
| Sage text / sec on the lightest mesh `#36503C` | 8.0 / 4.8 (`#3F5A45` would be about 4.1, hence the cap) |
| Sage success / warning on `#243028` | 8.0 / 8.1 |
| Purp text / sec / accentText on `#151022` | 16.4 / 8.3 / 8.8 |
| Purp white on `#8A46FF` fill | 4.8 |
| Purp text / sec on the brightest mesh `#2A1458` | 13.8 / 7.0 |
| Purp danger / success / warning on `#151022` | 7.5 / 12.1 / 12.1 |

Sage and Purp figures recomputed 2026-11-18 from the final values in `Themes.swift`. The Sage leaf
shadows only darken the mesh, so they cannot lower these ratios.

Glass surfaces are translucent, so their real contrast depends on the backdrop; the screenshot run is
the check (see `docs/milestones/M2.md`).

## Alchemy (v2 R4) · OPUS MAGNUM I.1 · 1.7.0

Registered as the sixth theme (`ThemeID.alchemy`). Nine palettes (Citrinitas default, Nigredo, Albedo, Rubedo, Azoth, Mercurius, Viriditas, Vitriol, Saturnus) chosen under Settings → Palette; Albedo is the light appearance and any other palette the dark one, kept in step by `AppModel.setThemeVariant` / `setAppearance`. Built on the R3 engine tokens (no `if theme == .alchemy` in feature views): plate surfaces, stepped motion, dither heat fill, segmented meters, dither-breath loader, dissolve reveal and celebration, CRT overlay, glyph set, instrument dial (`instrumentDial`), `locksDuotone` (other equipped cosmetics cannot add hues, blur or movement). Ritual: Home, onboarding, theme picker, moments, empty states. Laboratory: everything else.

Type: Cormorant Garamond (display, Ritual titles only), Cinzel (plate titles, dial phase), IBM Plex Mono (body, controls, numerals; also in the widget extension). All scale with Dynamic Type. Licences: Settings → About → Font licenses; art provenance: About → Art provenance. One public-domain plate (Maier, Atalanta fugiens, Emblem XXI; no credit required) and a sigil; no AI imagery. New resources about 1.27 MB; IPA grew 6.93 → 7.73 MB.

### Contrast (computed, NOT yet measured on a render)

Method: WCAG 2 ratios from the palette hex values, worst case over independent scanline and grain pixels at the shipped CRT strength (scan 3 %, grain 0.5 %, capped in `CRTStyle.levels` from `OpusContrastPolicy`; the sheet's nominal 5–10 % scanlines and 3.5–6 % grain pushed some pairs under the floors in my estimates, e.g. Nigredo alarm and Rubedo secondary, so Terpy ships weaker texture). Enforced by `AlchemyContrastTests`. Floors: ink ≥ 7, secondary ≥ 4.5, alarm ≥ 4.5. Rubedo's ink-72 tint misses 4.5 under texture, so its secondary text is promoted to full ink. Stop label is base on the alarm fill.

| Palette | Ink | Secondary | Alarm on base | Base on alarm (Stop label) |
|---|---|---|---|---|
| Citrinitas | 9.4 | 5.3 | 5.0 | 5.0 |
| Nigredo | 10.2 | 5.7 | 4.5 | 4.5 |
| Albedo | 12.3 | 5.4 | 4.9 | 4.9 |
| Rubedo | 7.3 | 7.3 (full ink) | 16.0 | 16.0 |
| Azoth | 8.4 | 4.7 | 5.6 | 5.6 |
| Mercurius | 9.9 | 5.6 | 5.1 | 5.1 |
| Viriditas | 10.8 | 6.0 | 5.8 | 5.8 |
| Vitriol | 8.7 | 5.0 | 6.2 | 6.2 |
| Saturnus | 8.1 | 4.7 | 4.9 | 4.9 |

Rubedo's alarm is the light opposite and is drawn as an inverted band, so its alarm-on-base figure is high by design. Antialiased glyph edges, the real display, brightness and Increase Contrast were not measured: the owner skipped the R4 screenshot run, so these remain unverified until the owner's phone test. `scripts/alchemy-contrast.py` measures real captures (`-screen contrast -variant <palette>`) if a run is ever made.

Closest to a floor: Nigredo and Saturnus alarm (4.5 / 4.9), Azoth and Saturnus secondary (4.7). Other limits: dither art and the plate are drawn at integer scale only; the Dynamic Island inverts a light palette onto its black ground.

## R3 engine capabilities (not a sixth shipping theme)

`Theme.opus` is an internal OPUS MAGNUM fixture for the token engine. The existing factories opt into none of the new capability defaults. Use `-demo -screenshotMode -plate-engine-preview` to resolve it in the simulator; the screenshot harness forces reduced motion. `-appearance light` resolves Albedo; dark uses `-variant <name>` or Citrinitas by default.

- `surface` and `plate`: square plates, registration marks, double rule in Ritual, inverted state support.
- `motion.stepped` and `reveal`: quantized interpolation and Bayer-mask transitions; no new motion for existing themes.
- `heatFill`, `segmented`, `loader`: Bayer heat fills, segmented progress and dither breath.
- `screenMode`, `crt`, `glyphs`: density, optional static scanlines/grain, and template asset mapping for state badges.
- `variants` and `variantID`: palette swatches and a stable preference ID. Backup fields are optional; widget snapshots carry the resolved colors when a registered theme provides variants.

The fixture does not ship Alchemy’s fonts, glyph assets, dial design or per-screen polish. R4 verifies render parity and records measured contrast with CRT enabled.

## Signal (R9) — 1-bit dither instrument, dark only

Concept: one ink on a black field. Temperature is density, not hue. A signal analyser, not glass.
Factory: `Theme.signal` (`App/Theme/R9Themes.swift`); uses the plate engine with a monochrome palette.

| Token | Value |
|---|---|
| background / backgroundAlt | `#050505` / `#0B0B0B` |
| surface / surfaceRaised | `#0E0E0E` / `#161616` |
| textPrimary / textSecondary | `#F5F5F5` / `#A8A8A8` |
| accent / accentText / onAccent | `#F5F5F5` / `#F5F5F5` / `#050505` |
| accent2 | `#7A7A7A` |
| success / warning / danger | `#7BE0A3` / `#FFD166` / `#FF5A4E` |
| stroke / track | `#2A2A2A` / `#1C1C1C` |
| heat | monochrome ramp `#F5F5F5` → `#BDBDBD` → `#7A7A7A`, drawn as a Bayer dither (`heatFill: .dither(cell: 2)`), never a gradient |
| backdrop | `.field`: the black ground plus a 28 pt measurement grid at 55 % of the hairline colour |
| surface | `.plate`, 0 radius, 1 pt frame, 8 pt registration marks, no double rule |
| type | system monospaced at every level; tabular numerals. No serif, no rounded |
| shape | 0 radius; no shadow, blur, glow or gradient |
| motion | `SteppedMotion.fast` (8 frames); cuts, dither dissolve (`reveal: .dissolve`) |
| haptic / weight | snappy / regular |
| signature | the dial is a dithered field; preheat fills in Bayer order, Ready holds a solid ring, the draw meter is a 1-bit bar |
| widget | bg `#050505`, text `#F5F5F5`, accent `#F5F5F5`, accent2 `#7A7A7A`, plate style, IBM Plex Mono face, registration marks, alarm `#FF5A4E` |
| icon | primary Terpy T (deferred: no alternate icon art) |

Contrast (ink on surface): **17.7 / 8.1 / 17.7 / 6.3** (ink · secondary · accentText · danger).
`locksDuotone: true` — a cosmetic accent or dial skin cannot inject a hue.

## Foundry (R9) — Soviet-industrial instrument, dark only

Concept: a stamped steel control panel. Concrete, chalk, rust and safety orange; heavy rules,
condensed labels, printed form numbers. No decoration.

| Token | Value |
|---|---|
| background / backgroundAlt | `#1A1A18` / `#20201D` |
| surface / surfaceRaised | `#262622` / `#30302B` |
| textPrimary / textSecondary | `#EDE8DC` / `#B0A99A` |
| accent / accentText / onAccent | `#E4552B` / `#FF8A63` / `#1A1A18` |
| accent2 | `#C9B458` |
| success / warning / danger | `#7FA36B` / `#E0A63C` / `#EC7668` |
| stroke / track | `#4A463C` / `#33332D` |
| heat | `#8C8C7A` → `#C9B458` → `#E4552B` → `#D9483B` |
| backdrop | `.foundry`: concrete ground, 32 pt ledger rules at 22 %, a double rule at the top edge |
| surface | `.plate`, 2 pt frame, 2 pt corners, no registration marks, no double rule, no capsules |
| type | system condensed heavy for display/title/numerals (`Font.width(.condensed)`), SF Pro body |
| shape | 2 pt rules; no shadow, blur or glow |
| motion | 0.2 s, damping 1 (mechanical, no bounce); wipes and slides |
| haptic / weight | physical / bold |
| signature | every screen reads like a printed form: header rule, section rules, stamped labels. The dial is an instrument face with ticks; the session card is a batch record |
| widget | bg `#1A1A18`, text `#EDE8DC`, accent `#FF8A63`, accent2 `#C9B458`, plate style, condensed face, no registration marks, alarm `#EC7668` |
| icon | primary Terpy T (deferred) |

Contrast: **12.4 / 6.5 / 6.6 / 5.3**. Danger was lightened from `#D9483B` (3.6) to `#EC7668` to
clear 4.5 as text on both the surface and raised panels.

## Vellum (R9) — paper and ink field notes, light + dark

Concept: a warm paper page, black ink and one red stamp. Flat, quiet, editorial. The opposite of
glass. Light is the default; dark is the same page at night.

| Token | Light | Dark |
|---|---|---|
| background / backgroundAlt | `#F3EEE3` / `#EAE4D6` | `#17150F` / `#1E1B14` |
| surface / surfaceRaised | `#FBF7EC` / `#F6F0E2` | `#211E16` / `#2A261C` |
| textPrimary / textSecondary | `#1C1A16` / `#5A5448` | `#EDE6D6` / `#B3A992` |
| accent / accentText / onAccent | `#9E2B25` / `#8A241F` / `#FBF7EC` | `#D9564A` / `#E8796E` / `#17150F` |
| accent2 | `#6B7F6E` | `#8FA58F` |
| success / warning / danger | `#3F6B4A` / `#8A6A1F` / `#9E2B25` | `#7FA36B` / `#E0A63C` / `#E06A5C` |
| stroke / track | `#D6CDBB` / `#E3DACA` | `#3A3428` / `#2A261C` |
| heat | `#6B7F6E` → `#B08D57` → `#9E2B25` | same |
| backdrop | `.paper`: ruling every 28 pt at 35 %, one red margin rule at x = 24 pt |
| surface | `.ruled`: 3 pt card radius, 1 pt edge, a bottom rule and a margin rule on cards; selected = 2 pt accent edge |
| type | system serif (New York) display and titles, SF Pro body, tabular numerals |
| shape | 2–4 pt radius; no shadow, glass or glow |
| motion | 0.4 s page-like fade; no bounce |
| haptic / weight | soft / light |
| signature | the page: ruling, a red margin, a stamped recap mark, an ink-gauge dial with a margin ring |
| widget | bg `#17150F`, text `#EDE6D6`, accent `#E8796E`, accent2 `#8FA58F`, plate style, serif face, ruled page (bottom rule + margin), alarm `#E06A5C` |
| icon | primary Terpy T (deferred) |

Contrast — light: **16.2 / 7.0 / 8.3 / 6.9**; dark: **13.4 / 7.1 / 5.9 / 5.1**.
`locksDuotone: true`: extra hues would break the paper-and-one-stamp rule.

### What the three share

- No new font family, no new artwork, no new image asset.
- Every behaviour comes from the existing tokens; there is no `if theme.id ==` in a feature view.
- Widget palettes are written through the existing snapshot path.
- Alternate icons are the one deferred piece (allowed by the brief); the primary T is used.
- Contrast above is computed from the hex values, not measured from a render.
