# Terpy — Themes

Written spec for the three themes (TERPY_MASTER_PROMPT.md §8). **Keep in sync with code:**
tokens live in `App/Theme/Theme.swift` (types), `App/Theme/Themes.swift` (values),
`App/Theme/Surfaces.swift` (surface drawing) and `App/Theme/Backdrop.swift` (backdrops + Tagged decoration).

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

- Surfaces: iOS 26+ `glassEffect(.regular, in:)` (selected = regular glass tinted 22% accent + 2 pt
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

Glass surfaces are translucent, so their real contrast depends on the backdrop; the screenshot run is
the check (see `docs/handoff/M2.md`).
