# Terpy 3.0 — the instrument, the studio, the floor, the vault

Status: **planning settled; build prompt written** (`TERPY_V3_PROMPT.md`). The owner settled the open
questions in §9 on 2026-12-05. This note records what is actually cramped and boring in the current
app, the proposed structure, the visual contract, the new systems, and the sequence. The build
prompt turns this into seven slices with acceptance criteria.

Owner brief (2026-12-05): massive visual overhaul, new systems, new reasons to use the app. The UI
is cramped and clustered; small cards lead to big features; Tune is three dead rows; many lighting
features do not work or do not write correctly; the casino is the best part and most people would
never find it.

---

## 1. What is actually wrong (read from the code, not from memory)

### 1.1 Dab is not a screen, it is a scroll of everything

`App/Features/Home/HomeView.swift` puts all of this in one vertical stack:

1. status rail (device, connection, battery, gear)
2. 280 pt dial
3. profile header + edit
4. the primary action
5. live briefing
6. live telemetry (graph + draw meter)
7. session card
8. cycle recap
9. theme invite
10. quick preset chips
11. look chips
12. profile library entry card
13. ramp hint
14. device-button / link / timing notes
15. timers disclosure
16. recent cycles
17. care row + warm q-tip row
18. Today card
19. House row

Two of those are the actual job. The other seventeen are destinations wearing a card. That is the
"clustered" feeling: every feature is present at once at the same visual weight, so nothing is the
point.

### 1.2 Big features are entered through small, identical rows

- The House — a wallet, four games, odds, a ledger and a prize economy — is one `HouseEntryLink`
  row under Today (`HomeView.swift:135`) and one row at the top of the Faceoff lobby
  (`FaceoffView.swift:82`).
- Collection, quests, stickers and stats are split between Settings, the Play tab and Lights. The
  UX audit already flagged this: "Progression is split across Settings, 1v1 and Lights."
- Profiles, ramps and lights are three identical `TuneRow`s (`TuneView.swift:24-46`), each with a
  generic chevron, and the whole hub is a hero card plus three rows.

A row is the right affordance for a setting. It is the wrong affordance for a game, a collection
or a live light instrument.

### 1.3 The card stack flattens hierarchy

R9 added card roles, but almost every screen still speaks in the same rounded rectangle. `TCard`
with `role: .hero` is used for a paragraph of helper copy on Tune. The result is a document, not an
instrument. On the Dab screen the dial is the only thing with real weight, and it is buried at the
top of a long scroll.

### 1.4 Lighting is engineered but not proven

The lighting code is not shallow. `LanternService` re-reads state before each write, ladders the
colour format (CBOR → legacy → profile mirror), detects and ladders the timer encoding, records
every read and write, and distinguishes confirmed / sent-but-unconfirmed / failed. `LightingStore`
implements looks, moods, tempo, density, inhale-reactivity, per-phase lighting, presets, auto-off
and sunset fade.

But the UI presents all six lighting sections as equally working, and the code itself marks some of
it unconfirmed:

- inhale-reactive (document key 10) is a Terpy extension, `[UNCONFIRMED]` (`ProxyLighting.swift:101`).
- CBOR colour acceptance, timer encoding and whether `lbrt[2]` actually drives the LEDs were all
  listed as unknown on the Proxy (`STATUS.md` R7).
- Per-phase lighting and the host-timed sunset fade have no on-device proof in the repo.
- For non-Proxy devices the app falls back to a legacy mode; the owner's devices are Proxy.

So "lighting features do not work" is not a styling problem. It is a **truth problem**: the UI
cannot tell the owner which controls the device actually honours, and the owner is testing them by
eye. 3.0 has to fix that before it makes the screen prettier.

### 1.5 There is no reason to open the app after the dab

The app records sessions, draws, scores, streaks, quests, stickers and a collection. None of it has
a home. It is a prize cabinet with no cabinet. That is the "boring" complaint: the interesting
systems exist, but they are furniture inside other screens.

---

## 2. The 3.0 thesis

**Make Terpy feel like a piece of hardware with four rooms, not a settings app with a dial.**

- **Dab** is the instrument. Idle, it is calm and almost empty. While a cycle runs it becomes the
  instrument: full-bleed graph, draw meter, timer, Stop.
- **Studio** is the workbench. Profiles, ramps and lights are three modules you can see and hear
  working, each with a device-truth line under it.
- **Play** is the floor. Faceoff and The House are two halls, not two rows. The daily challenge is
  the first thing you see.
- **Vault** is the cabinet. Sessions, stats, collection, stickers, trophies and bests finally have
  one address.

Settings stays a gear. Care stays with the device. Nothing new starts heat.

The visual signature is the owner's own taste, used at full size: near-black ground tinted toward
one hue, one accent, oversized numerals, hairline rules, and **1-bit dithered hero art** — not as a
rare accent, as the primary image on Studio, Play and Vault. Dither is generated procedurally in
the app (Bayer matrix over gradients and silhouettes), so it ships with no external art, no AI
imagery and no new fonts.

---

## 3. Information architecture

### 3.1 Before → after

| Today | 3.0 |
|---|---|
| Dab: 19 stacked sections | **Dab**: two states — Prep and Live. Everything not needed at the dial moves out. |
| Tune: hero copy + 3 generic rows | **Studio**: three live modules — Profile cartridge, Ramp curve, Light ring — each opening a full workbench. |
| Play: lobby cards + roster + modes + progression cards + House row | **Play**: a floor with the Daily hero, then two halls (Faceoff, House), then quests/streak as a strip. |
| Collection/Stats/Stickers/Trophies in Settings, Play and Lights | **Vault**: Journal, Collection, Trophies. |
| House reached from two rows | **House** is a hall inside Play with its own entrance, balance and four game tiles. |

Four visible tabs: **Dab · Studio · Play · Vault**. Settings is the gear in each header. This keeps
the one-hand promise (four is still small) while giving every big system a real address.

`AppTab` raw values stay (`home`, `heat`, `ramp`, `lights`, `faceoff`) so deep links, the screenshot
harness and old backups keep working; new raw values (`studio`, `vault`) are added, not substituted.

### 3.2 Dab — two states, one job

**Prep (idle, disconnected, or between cycles).** One screenful, no scroll required:

```
┌──────────────────────────────────────┐
│ Proxy · connected      ▮▮▮ 82%  ⚙    │   slim status, one line
│                                      │
│              ╭────────╮              │
│              │  °F    │              │   300 pt dial, the only hero
│              │ 580    │              │
│              ╰────────╯              │
│         Max Vapor · 45 s             │   profile cartridge line + pencil
│                                      │
│   ┌──────────────────────────────┐   │
│   │        HOLD TO DAB           │   │   one full-width action
│   └──────────────────────────────┘   │
│                                      │
│   Ember   Aurora   Haze              │   three look dots, not chips in a card
│                                      │
│   Last: 3 pulls · 6.2 s · score 81    │   one line, opens the Journal
└──────────────────────────────────────┘
```

Removed from Prep: quick presets card (moves into the profile cartridge's tap), live briefing,
session card, recap, theme invite, profiles entry card, ramp hint, link/timing notes, timers
disclosure, recent cycles, care rows, Today card, House row. Each one lands somewhere real
(Journal, Studio, Play, or a contextual banner only when it matters).

**Live.** The screen changes state, not just content: the dial shrinks, the graph and draw meter
own the screen, Stop and Boost are pinned, and the timer is the biggest number. On cycle end the
recap replaces the live console, then Prep returns. The transition is the one signature motion of
the app.

**Contextual, not permanent.** A link lost, a device-button cycle, a pending write or a failed
stop still appears — as a single strip above the action, never as a card in the scroll.

### 3.3 Studio — three modules, each with a truth line

The hub is not three rows. It is a rack:

```
┌──────────────────────────────────────┐
│ PROFILE                              │
│  ▮ Max Vapor          580 °F · 45 s  │   cartridge, colour band, slot
│  Slot 2 of 4                         │
├──────────────────────────────────────┤
│ RAMP                                 │
│  ╱╲___╱╲      None armed             │   real sparkline of the armed ramp
├──────────────────────────────────────┤
│ LIGHT                                │
│  ●●●●●  Ember · still · 70%          │   live ring as the device reports it
│  Verified · read back                │   or Sent, not confirmed / Not supported
└──────────────────────────────────────┘
```

- **Profile workbench.** Library as visual cartridges (name, temp, time, colour), drag or tap to a
  four-slot rack, the active slot marked. Presets are a shelf, not a segmented control. Editing
  shows the clamp result before it writes.
- **Ramp workbench.** Full-width curve, time axis, named shapes, live "armed / running" state, and
  the write result. No hidden side effects: binding a ramp to a slot is an explicit choice.
- **Light Lab.** The big ring, colour controls, device moods as animated tiles, tempo/density,
  per-phase timeline, auto-off, presets, and a **capability panel** built from the ledger: what this
  device confirmed, what it took unconfirmed, what it refused. Test lantern stays, but it is one
  button in a lab, not a collapsed debug disclosure.
- **Rituals** (new): save a profile + ramp + light + timer as one named setup and apply it in one
  tap. Applying never starts heat; it selects and writes the same way the owner already can. This
  is the "one tap to get ready" feature, and it makes the Studio worth visiting.

### 3.4 Play — a floor, not a settings list

```
┌──────────────────────────────────────┐
│  TODAY                               │
│  ┌──────────────┐   Daily Challenge  │
│  │  dithered    │   vs Seth Rogen    │
│  │  bot portrait│   Balanced · 510°F │
│  └──────────────┘   [ PLAY ]         │
│  Streak 6 · Level 14 · 2 quests left │
├──────────────────────────────────────┤
│  FACE OFF                 →          │   big hall tile, dither art
│  Bots, ghosts, best of 3, trophies   │
├──────────────────────────────────────┤
│  THE HOUSE                →          │   big hall tile, dither art
│  4 210 Terps · play money            │
│  Slots · Wheel · Scratch · Capsule   │
└──────────────────────────────────────┘
```

- The Daily is the hero because it is the one reason to open the app on a day you were not going to
  dab anyway.
- Faceoff keeps its lobby, roster, calibration, trophy shelf and scoring, but they live inside the
  hall, not mixed with progression cards.
- The House keeps every rule it has (play money, no purchases, no timers, no notifications), gets
  its own floor with the four games as first-class tiles, and stops being a row.
- Quests, streak and level become one strip; the full quest list is one tap away.

### 3.5 Vault — the reason to come back

```
┌──────────────────────────────────────┐
│  JOURNAL                             │
│  Today · 3 sessions · 9 dabs         │
│  ┌────────────────────────────────┐  │
│  │  temp curve + draws + score    │  │   last session, full-bleed
│  └────────────────────────────────┘  │
├──────────────────────────────────────┤
│  COLLECTION          68 of 80        │   capsules, stickers, cosmetics
├──────────────────────────────────────┤
│  TROPHIES            12 bots beaten  │
├──────────────────────────────────────┤
│  STATS                Charts →       │
└──────────────────────────────────────┘
```

- **Journal.** Sessions, not raw cycles. Each session gets a page: timeline, temperature curve,
  draw breakdown, score, lighting, duration. The share card already exists (`SessionShareCard`);
  this gives it a home.
- **Collection.** The capsule catalog, stickers, cosmetics and completion, with "what is left"
  visible. This is where the casino's rewards become a reason to keep playing.
- **Trophies.** Per-bot progress, personal bests, rank history.
- **Stats.** The existing charts and export, one level down.

---

## 4. The visual contract

The point of 3.0 is not more decoration. It is **hierarchy, contrast and air**, plus one bold
signature. Build to these rules; a gate should enforce the numeric ones.

1. **One hero per screen.** A hero occupies 40–60 % of the first viewport and is the only thing at
   that weight. No second card competes with it.
2. **Layout grammar, not card stacks.** Three primitives replace the universal card:
   - `Hero` — full-bleed, image or instrument, no radius.
   - `Band` — a full-width section separated by a hairline, with a label and content.
   - `RuleRow` — label / value / chevron, 56 pt, no box.
   Rounded cards survive only where the theme's surface demands them (glass, clay); the plate,
   ruled, sticker and dither themes use bands and rules.
3. **Type carries the hierarchy.** One display scale for numbers (64–120 pt), one section label
   style (small, tracked, uppercase), one body. System fonts only. No new family.
4. **One accent per theme, used for state only.** Active, verified, live. Never for decoration.
5. **Dither is the signature.** A `DitherField` primitive renders 1-bit Bayer-dithered gradients and
   silhouettes into hero art, tinted by the theme. It is the primary image on Play, Vault and the
   Studio rack — prominent, not a rare accent.
6. **Motion is state, not decoration.** The Dab Prep↔Live transition, the ramp curve drawing, the
   light ring settling. No idle loops, no parallax, no confetti outside a win moment. Reduce Motion
   is honoured by construction.
7. **Haptics stay in `FeedbackCenter`.** No direct generators; `check-haptics.ps1` stays green.
8. **Spacing is tokenised.** Screen margin 16, section gap 32, band gap 24, row height 56, hero
   inset 0. `check-spacing.ps1` extends to the new primitives.
9. **No theme-id checks in feature views.** The new primitives read `theme.surface`, `theme.palette`,
   `theme.type`, `theme.motion`, `theme.decorated`. A new theme is data, not a branch.
10. **No new heat, BLE or protocol path.** 3.0 is UI, IA and read-only reporting. All heat writes
    stay in `DeviceStore.startHeat()` → `UserHeatRequest`; all lighting writes stay in
    `LightingStore` → `LanternService`.

### 4.1 Themes

The nine themes stay (a prior decision, and removing them breaks backups and the screenshot
harness). 3.0 changes what a theme controls:

- Palette, surface, type face and motion stay per theme.
- Layout grammar is shared, so the app stops looking like the same card stack in nine colours.
- Each theme gets a **signature hero treatment**: dither field, stamped plate, ruled page, glass
  bloom, clay well, spray field.
- One new flagship dark theme is allowed if the owner wants it: a dithercore "Relic" that shows the
  new system at its best. It is additive, not a replacement.

---

## 5. New systems (the "reasons to use it")

Ranked by value per session, not by novelty.

1. **Rituals** — a saved setup (profile + ramp + light + timer) applied in one tap, with no heat
   start. Makes Studio useful every day and removes three separate setup steps.
2. **Session Journal** — automatic session pages with curve, draws, score and share card. Gives the
   dab a memory.
3. **Light Lab** — a verified lighting surface with a capability panel and device-truth labels.
   Turns "does this work?" into a visible fact.
4. **Play floor** — daily hero, Faceoff and House as halls, quests/streak/level as one strip. Makes
   the best feature findable.
5. **Vault** — collection, stickers, trophies and stats in one place, with completion visible.
6. **Guided setup** — a short, skippable first-run path that ends with a real dab, not a Bluetooth
   lecture. (Optional in 3.0; the current onboarding is already four screens.)

Not doing: accounts, cloud, leaderboards, push, referrals, purchases, real-money anything,
firmware, factory reset, heater tuning, auto-start, background heat.

---

## 6. Lighting truth pass (do this before the Light Lab is designed)

The goal is a matrix the app can display and the owner can trust:

| Feature | Path / mechanism | Proof required |
|---|---|---|
| Lantern on/off | `ltrn/cmd` | read-back after write |
| Stealth | `ltrn/stlth` | read-back after write |
| Brightness | `lbrt[2]` | read-back + visible change on device |
| Still colour | `ltrn/colr` CBOR / legacy / mirror | read-back or owner confirmation |
| Gradient / moods | CBOR document | visible change on device, per mood |
| Tempo / density | document fields | visible change, one capture |
| Inhale-reactive | document key 10 | known extension; label as unconfirmed unless proven |
| Auto-off timer | `ltrn/time` | device turns off when expected |
| Per-phase lighting | writes during cycle | one recorded cycle per phase |
| Sunset fade | host timer + brightness | end-to-end observation |
| Presets | local only | no device claim |

Deliverables:

1. A `LightingCapability` record per device (in the ledger) with states **verified / sent
   unconfirmed / unsupported**. The UI reads it; it does not guess.
2. A guided **Test lantern** (exists) extended to test gradients, one mood, timer and brightness,
   with a plain answer per step.
3. Anything that cannot be verified is either fixed or **labelled and moved under "Experimental"**.
   No control may look confirmed when it is not.
4. One on-device session by the owner, with the Last writes ledger exported. That single capture is
   worth more than any amount of code reading.

This pass is also allowed to delete features. A shorter Light Lab that works beats six sections
that might.

---

## 7. Sequence and budget

Windows-only development, $0 budget, scarce macOS minutes. One IPA and at most two screenshot runs
per slice group. `swift test` locally before any CI.

| Slice | Work | Device needed | CI |
|---|---|---|---|
| **V0** | This plan; design contract; screenshot baseline of the current app; owner decisions in §9 | no | 1 screenshot run (baseline) |
| **V1** | Layout primitives (`Hero`, `Band`, `RuleRow`, `NumberDisplay`, `DitherField`), spacing/type tokens, motion tokens. No feature change. | no | IPA + screenshots |
| **V2** | Dab Prep/Live split; move every non-dab card to its new home (may be stubs). | yes (one dab) | IPA + screenshots |
| **V3** | Studio rack + Profile workbench + Ramp workbench. | yes (one profile write) | IPA |
| **V4** | Lighting truth pass, then Light Lab. | **yes, essential** | IPA |
| **V5** | Play floor: Daily hero, Faceoff hall, House hall, quests strip. | no (Demo) | IPA + screenshots |
| **V6** | Vault: Journal, Collection, Trophies, Stats. | no | IPA + screenshots |
| **V7** | Rituals, onboarding polish, accessibility pass, final IPA. | yes | IPA + screenshots |

Order notes:

- V4 is deliberately separate and before the pretty Light Lab. Shipping a prettier broken lab is
  the one outcome to avoid.
- V2 is the biggest perceived change and should land early enough to judge on the phone.
- V1 is deliberately invisible: if the primitives are wrong, every later screen is wrong.
- Any slice may be cut; the plan is not a promise of all seven.

### 7.1 Guardrails (repeat them in every slice)

- No new `UserHeatRequest` builder, no auto-start, no queued heat, no lock-screen start.
- Clamp every temp/time; hard-block factory reset / heater tuning / DFU.
- No secrets in git or chat.
- No theme removal; no `if theme.id == ...` in feature views.
- System fonts only; no AI-generated art; dither is procedural.
- R10/R11 behaviour must not regress: three-tab routes, onboarding, feedback, widgets, Dab draw
  meter, capsule no-duplicates, direct Faceoff scoring.

### 7.2 Verification per slice

- `swift test` in `Packages/TerpyKit` (hardware-free core).
- `swiftc -parse` over app, extensions and package sources.
- `check-spacing.ps1`, `check-haptics.ps1`.
- One IPA run, Info.plist version/build, widget embed, new symbols present.
- Screenshot run for visual slices; judge the images on a real display, not by pixel counts alone.
- On-device checklist for V2, V3, V4, V7.

---

## 8. What success looks like

- Opening Dab shows the dial and one action, and nothing else competes.
- A cycle turns the screen into an instrument without a tab change.
- The House is reachable in one tap from Play and looks like a place, not a setting.
- The Vault gives a reason to open the app on a day with no dab.
- Every lighting control says whether the device confirmed it.
- A new owner can find profiles, ramps, lights, games, collection and stats without being told.
- The app looks like one designed object in every theme, not nine recolours of one card stack.

---

## 9. Decisions (settled by the owner, 2026-12-05)

1. **Information architecture:** four visible tabs — **Dab · Studio · Play · Vault**. Settings
   stays the gear. `AppTab` keeps its old raw values; `studio` and `vault` are added, and `heat`,
   `ramp` and `lights` remain hidden routes for deep links and the screenshot harness.
2. **Visual direction:** industrial instrument (Teenage Engineering / Nothing / Soviet plate) with
   **1-bit dithered hero art**. Full-bleed bands, oversized numerals, hairline rules. Dither is
   procedural, not imported art.
3. **Lighting:** fix and verify every feature that can be verified; anything unproven is labelled
   and moved under Experimental. One owner on-device session with the Last writes ledger is part of
   the slice.
4. **Rituals:** ship in 3.0. Applying a ritual can select a profile, arm a ramp and write a light;
   it never starts heat and still requires the normal hold-to-start.
5. **The House:** a hall inside Play with its own floor and four game tiles. It keeps every
   play-money rule it has now.
6. **New theme:** additive only. A dithercore flagship ("Relic") may be built if the nine existing
   themes are not regressed; no theme is removed.

The build sequence is in `TERPY_V3_PROMPT.md`.
