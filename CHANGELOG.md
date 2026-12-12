## v3.0.0 (build 25) - Know your chamber
- Coach (Stats): names the one thing that cost you the most across your last counted cycles, and what to try next.
- History search and filters, a peak-temperature spread, heat time this week, and personal records, all on Stats.
- Race the ghost (Settings > Data): your best cycle replays as a dashed line while you run a live one; the screen says how far ahead or behind you are.
- One-cycle ramp (Ramp): arm a preset for exactly the next cycle. It clears itself when the cycle ends, and a Faceoff round never runs it.
- Chamber setup (Settings > Device): pearl, glass and cap. It only teaches the draw sensor what your chamber looks like; heat is untouched.
- Diagnostics now ends in one plain next step instead of making you read the whole check.
- Everything reads what you already recorded. Nothing here starts, changes or writes heat.

## v3.0.0 (build 24) - Chamber check and Compare
- Chamber check (Settings > Advanced > Diagnostics): grade the cycle you just ran. It shows heat-up to ready, peak vs target, pulls, and how far the draw reading moves; grade a few and it tells you when the chamber has drifted.
- Compare profiles (Settings > Data): two of your profiles side by side from your own counted sessions. Less overshoot and more pulls per cycle are bolded.
- Neither one starts, changes or writes heat. Both read recordings you already have.

## v3.0.0 (build 23) - The room answers the session
- The backdrop now follows the session: nearly still at idle, faster while heating, strongest during a pull.
- One accent burst across the whole screen the moment the chamber reaches temperature.
- A halo behind the big dial: a bloom that breathes, a sweep that turns faster as you pull, a ring that widens with the draw.
- Static under Reduce Motion, Reduce Transparency, stepped themes and screenshots.

## v2.6.1 (build 22) - Every screen handles its own setup
- No screen sends you to another screen to flip a switch. Heat caps are adjustable right on the Dab and Faceoff screens, with a warning when your profile is hotter than the cap.
- Faceoff can disarm an armed ramp with one tap in the Ready bar, and loading the bot's preset takes the first-connect backup itself. No "reconnect and try again" detour.
- Dab shows when a ramp is armed or running and lets you disarm or stop it right there.
- The pearl size is selectable right on the draw meter in Dab and Faceoff (Settings -> Device still has it too).
- A flat draw reading now has a Sensor check button right there, so you don't have to dig through Settings -> Advanced to see the raw sensor.
- If the House is off, the Faceoff pre-round card offers a Turn on button instead of quietly hiding wagers.
- Theme, temperature units, haptics and Reduce Motion stay app-wide on purpose; they change how everything looks, not whether anything works.

## v2.6.1 (build 21) - Draw sensor works independently of lighting, terp pearls, Faceoff ramp guard
- The draw meter no longer depends on the lighting "React to inhale" switch. The sensor reading is used as it arrives; you won't see a "Draw sensor paused" card in Dab, Faceoff or anywhere else.
- Settings -> Device has a new Draw sensor section: pick your terp pearl size (None, 3, 4, 5 or 6 mm). Pearls rattle the airflow, so Terpy widens its pull windows and slightly lowers the rise a pull needs. Heat, temperature and time are not affected.
- Faceoff now refuses to start a round while a ramp is armed on the active profile, because the ramp would keep climbing past the round's target. Disarm it in Studio -> Ramp first; Terpy won't touch it for you.

## v2.6.1 (build 20) - Draw fixes, 120 Hz and smoother motion
- The draw meter now samples the sensor about 20 times a second instead of five, and a pull has to hold before it counts. One noisy sample is no longer a hit.
- Hit time follows the release, not the sensor's long fade: a short sip reports roughly its real length, a pinned reading is thrown away instead of becoming a very long hit, and the hold after a pull cannot start a phantom second pull.
- Faceoff uses the same corrected pull timing, so Rip Score timing matches what you actually did.
- If the draw sensor is paused, the Dab screen says so and gives you one tap to Light -> Motion. Terpy still never turns it on for you.
- 120 Hz is enabled on ProMotion phones; the dial, Faceoff meter and live values can render at the full refresh rate, with particles and backdrops kept at sensible rates. Live values use a short ease-out instead of a spring, and numbers transition smoothly.
- Nothing about heat changed: no new heat or BLE path, no auto-start, no write to the inhale switch. Themes, tabs and the Studio workbenches behave as in v2.6.0.

## v2.6.0 (build 19) - Studio: profiles, ramps and light in one place
- The Tune tab is now **Studio**: one rack of three live modules. Profile shows the active slot, its temperature and the library count; Ramp shows the shape, a sparkline and whether it is armed, running or off; Light shows the colours the device reports (or "Not verified yet"). Each module opens its full workbench.
- Profiles is a workbench now. The four device slots sit at the top as cartridges — tap a slot to pick a profile and write it, or drag a library cartridge onto a slot. Built-in presets are a shelf, not a hidden control. Library rows are cartridges with a temperature colour band.
- Ramp is a workbench: the curve is full width with a live marker while a ramp runs, and the shape, interpolation and point count are named above it.
- The profile editor tells you what will be clamped **before** you save, using the same rules the save applies.
- Nothing about heat changed: no new heat or BLE path, no auto-start. A ramp still runs only inside a cycle you start. The Dab Prep/Live split, draw meter, Faceoff scoring and tab routes behave as in v2.5.1; Studio keeps the old `ramp` route as an alias.

## v2.5.1 (build 18) - Dab: Prep and Live
- Dab is two states now. Idle it is Prep: one slim status line, the 300 pt dial, the profile line, one hold-to-dab action, three look dots and one last-session line. A cycle hands the screen to Live: smaller dial, the largest timer, the full-width graph and draw meter, and pinned Stop + Boost.
- The removed cards moved to real destinations: quick presets behind the profile line, recent cycles and the last session into a new Journal stub, link/timing notes into Settings -> Device, timers into one contextual row only while armed, care into Care, and Today/House into Play.
- Nothing about heat changed: draw meter, live pulls, hit time, boost, Stop, cooldown, emergency handling and clamp confirmation behave as in v2.4.4. No new heat, BLE or protocol path.
- The themes, tab routes and screenshot screen names are unchanged.

## v2.5.0 (build 17) - V3 V1 layout foundation
- Added the V3 layout primitives used by later slices: `Hero`, `Band`, `RuleRow`, `NumberDisplay`, `SectionLabel` and procedural `DitherArt`.
- Added the V3 display-number and geometry tokens while keeping the nine existing themes intact.
- Added an internal Demo/screenshot primitives preview (`-screen primitives`) so the layout system can be reviewed before real screens are redesigned.
- Added a UI-contract gate alongside the spacing/haptics gates, with explicit allowlisting for existing true-color/device/canvas exceptions.
- No feature behavior, heat path, BLE path, protocol behavior or routing changed in V1.

## v3.0 V0 (docs) - baseline and contract
- Terpy 3.0 V0 planning baseline/contract only (no app/UI code, no CI).
- Recorded baseline: v2.4.4 (build 16), 712 XCTest/1 skipped/0 failures, 286 Swift files parse clean, spacing+haptics gates green, 9 themes unchanged.
- Added docs/design/V3_DESIGN.md (V3 token/geometry/motion/accessibility/routing contract). docs/design/V3_PLAN.md and docs/spec/04-v3.md were already committed.
- No screenshot run in V0; baseline screen capture is folded into V1 screenshot run (build-output/v3-v1/screenshots/).

# Terpy — update notes

## v2.4.4 (build 16) — soft pulls count, heat-up is never a rip

v2.4.3 fixed the live pull count and the bot heat settings, but the owner's Proxy still showed the
same two draw faults: only an extremely hard pull registered, and the first ~30 seconds of a cycle
counted as one long hit. Both were in the detector, not the game logic.

**What was wrong**

- **A fixed 0.90 start.** The detector expected the inhale reading to peg at 1.0. On this Proxy a
  normal pull sits well below that, so only a hard pull crossed the line. The 30 s false hit is the
  detector's own stuck guard: the heat-up reading stayed high until the guard ended it.
- **No per-cycle quiet floor.** The detector knew one absolute threshold, so a reading held high
  after Ready looked like a pull in progress.
- **Heat-up was treated as live in some phases.** A Proxy can report `active` while the chamber is
  still climbing; the phase name alone was not proof that a pull could happen.

**What v2.4.4 changes**

- The detector now learns the **quiet floor** for the cycle and starts a pull only when the reading
  rises above it. A soft 0.55 pull on a low-rest device and a 0.75 pull on a device that rests at
  0.6 both count; a held high value never does.
- The reading is **not live until the chamber is within 15 °C of target** (or the cycle was joined
  at temperature). Heat-up cannot become a hit, whatever phase the device reports.
- The minimum pull is slightly shorter (0.35 s), so a quick sip is not thrown away.
- Dips, merge, lag correction and the 30 s stuck guard are unchanged.

This is still read-only: no new heat path, no auto-start, no queued heat.

**Check on the phone**

1. Start a cycle and pull softly at Ready: `Pulls` should rise and `Hit` should show a real time.
2. Watch the first seconds of heating: no hit should appear before Ready.
3. One long pull should stay one hit; a short dip in the middle should not split it.
4. A bot round should count the same pulls the Dab meter shows.
5. If a soft pull still does not count, open Settings → Advanced → Diagnostics → Sensor check,
   take one pull, and send the **Cycle capture** (min / max and the CSV) with the export.

## v2.4.3 (build 15) — full rips count, preheat is not a hit, and Bot's Rules heats its own temp

v2.4.2 moved bot games onto the direct inhale detector. A real device test showed three remaining
problems: the live game could show fewer pulls than the recorder, the leftover preheat reading
could count as one long rip, and a bot match could heat the previous bot's profile (or the owner's
Max Vapor profile) instead of the temp shown on the card.

**Draws**
- The live `Pulls` count now counts pull starts directly. It no longer subtracts a recorder count
  that resets when a new heat cycle begins, which hid the first pulls of a round.
- A reading left over from preheat is ignored until the sensor has been quiet once. That stops the
  first seconds of heating from being scored as a rip.
- A short sensor dip inside one rip is merged back into the same pull (0.7 s). One long hit no
  longer becomes two short ones.
- In a bot round, pulls before the scored window opens are not counted or scored.

**Heat settings**
- `Ready` is blocked when the heat settings do not match the round:
  - Bot's Rules must load the current bot's preset on the active profile first.
  - Your Rules must restore a profile a previous Bot's Rules match changed, or the owner taps
    **Keep it**.
- Selecting **Your Rules** restores that profile automatically when the app has its previous
  values.
- The round card shows the temperature the device actually holds. If a never-exceed cap turns a
  575 °F bot preset into 570 °F, the card says so instead of promising 575 °F.

## v2.4.2 (build 14) — bot games read your pulls, and capsules stop repeating

v2.4.1 fixed the Dab meter. Bot games were still broken: their round scoring and Rip Meter used a
separate adaptive normalizer on the Proxy's inhale reading, so a pull scored as a maximum or got
absorbed into the baseline and disappeared. Capsules could award an item you already owned.

**Faceoff and every bot mode**
- On a Proxy, a round now uses the same direct detector as the Dab meter. Pulls register at the
  real time they happen, the live screen shows `Pulls n` and `Hit x.x s`, and scoring counts each
  pull once.
- The `too hard` warning is skipped on the Proxy: its sensor saturates at 1.0 for every pull and
  cannot tell a hard pull from a normal one. You are not punished for a limit the sensor cannot
  measure. Older Peaks keep the warning.
- Demo, Ghost rounds on another device, and older Peaks still use the adaptive path unchanged.
- The round's Rip Score is built from timing, consistency, temperature and efficiency on the
  Proxy; smoothness is neutral because the sensor does not report it.

**Capsules**
- A pull never awards a cosmetic you already own. The rarity roll is unchanged; if that rarity is
  complete, the capsule delivers the nearest rarity that still has something new.
- Once the whole collection is complete, a capsule pays Terps instead. The odds sheet says so.

## v2.4.1 (build 13) — the draw meter actually measures draws

The Proxy's inhale sensor is not a proportional airflow value. A labeled capture shows it jumps
to 1.0 within about half a second of a pull, stays pegged while you pull, holds briefly, then
fades over about five seconds. The old heat-path normalizer treated that as an arbitrary raw
signal sampled once or twice a second, so idle wobble could look like a pull, a real pull could
be absorbed into the baseline, and the bar did not track a hit.

**What changed**
- The heat path now samples `led/dif` about 5.5 times a second while a cycle runs, instead of
  riding the slower full poll. The poll skips its own draw read during that time, so the total
  Bluetooth request rate is about the same.
- On a Proxy the meter uses a direct 0–1 detector: a pull starts at 0.90 and ends at 0.86, with
  the sensor's ~0.55 s start lag and ~0.6 s release lag corrected. Idle wobble never rises the
  bar.
- The meter now shows the live hit time (`Hit 3.2 s`) while you pull, then the puff count. A
  short blip is not a puff.
- If the Proxy reports React to inhale off (`/p/app/led/dia` is 0), the reading is frozen. The
  meter says so and points at Tune → Lights → Motion instead of showing a dead bar.
- Older Peaks, Demo, Faceoff and Rip Score keep the adaptive normalizer.
- Sensor check now shows which detector is in use, the live hit time and the puff count, so a
  missed pull leaves evidence.

**Not verified on hardware yet.** The detector is pinned by unit tests and the build is checked
in CI; the first real cycle still needs the owner's eyes.

## v2.4.0 (build 12) — One surface

R9 changed how the app looks; this release changes how it flows, so there is one place to dab,
one short first run, and one feedback path that cannot drift.

**Three tabs instead of four**
- **Dab · Tune · Play**. The old Live screen is folded into **Dab**: scroll past the action for
  **Timers & reload** and **Recent cycles**. Nothing in the visible app links to Live any more.
- **Tune** still holds Profiles · Ramps · Lights.

**A shorter first run**
- Onboarding is **Welcome → Claim → First dab**.
- **Claim** combines the Bluetooth explanation, permission, scanning, connection, device facts and
  naming on one screen.
- **First dab** is a short local demo of hold → preheat → Ready → draw → recap. It heats
  nothing and touches no device. Finishing it only applies the source you chose.
- The theme question is still one-time, after the first saved cycle.

**Feel**
- Hold-to-dab now ticks four times through one feedback table before it commits.
- Dial steps, sliders, destructive presses and local saves all use the same vocabulary.
- The haptics check now fails on any direct haptic call outside the feedback layer, so it cannot
  quietly drift again.

**Widgets and Live Activity**
- Signal, Foundry and Vellum now style the widget and Live Activity as well as the app: mono with
  registration marks, condensed without marks, and serif with a ruled page. Vellum's widget now
  uses the instrument layout instead of the old gradient.

**Not in this build:** the old Live screen is kept as a hidden route for one release; widget and
Live Activity layouts are unchanged beyond face, marks and rules. See `docs/design/R10_ONE_SURFACE.md`.

**Not verified yet:** the IPA and 57 screenshots built in CI; nothing has run on hardware. The
first-dab demo has not been watched, and the three tabs have not been used for a real cycle.

## v2.3.0 (build 11) — Instrument

An aesthetic rehaul: the app now has a hierarchy, one feedback vocabulary, a shorter path to a
dab, and three themes that change the instrument rather than the tint.

**Three new themes (nine total)**
- **Signal** — one bit on a black field. Monospaced, zero radius, temperature as a Bayer dither,
  stepped motion. Dark only.
- **Foundry** — a stamped steel panel. Condensed heavy type, 2 pt rules, ledger backdrop, safety
  orange. Dark only.
- **Vellum** — paper and ink field notes. New York serif, ruled cards, a red margin, light and dark.

**Hierarchy and type**
- Cards now have a role: hero, panel or row. One hero per screen, more air around it.
- Six semantic type levels (`screenTitle`, `sectionTitle`, `bodyCopy`, `dataValue`, `captionText`,
  `actionLabel`) so views stop choosing sizes by hand.

**Shorter path**
- Four tabs: **Dab · Live · Tune · Play**. Lights is no longer a tab; **Tune** holds Profiles,
  Ramps and Lights in one place.
- Home shows the live graph and draw meter while a cycle runs, so you rarely need the Live tab.
- The theme question moved out of onboarding. After your first recorded cycle, Home offers
  "Choose a look" once; "Keep this one" is a real answer.
- Settings is grouped by task: Device · Theme · Dab · Demo · Play · App · Data · Advanced · About.

**Feel**
- One feedback table drives haptics, sound and banners: start sent (firm), start confirmed (double
  soft), ready (pattern + chime), stop (thud), boost (crisp double), refusal (warning), emergency
  (triple + a banner that stays).
- The emergency banner is written once and shown from the shell on every tab.

**Not in this build:** a literal Home/Heat merge, a three-screen onboarding, alternate icons for
the new themes, and redesigned widget layouts. See `docs/design/R9_AESTHETIC.md`.

**Not verified:** compiled and rendered in CI (53 screenshots), but not run on hardware. The images were not eyeballed; only their palettes and card surfaces were checked. Contrast is computed, not measured. Haptics, sound and the Ready transition are unverified.

## v2.2.0 (build 10) — Feel

This release is about the reason to open Terpy instead of the Puffco app: one action, a better 30 seconds, and something useful after the dab.

**Faster**
- **Home is one screen for starting.** The profile and its edit pencil sit in a compact header; the dab button is directly under the dial. The full-width "Edit" row is gone.
- **"Hold to dab"** uses the last profile you used, and the quick presets reorder themselves by recent use.
- **"Dab in Terpy" / "Same again in Terpy"** in Siri and Shortcuts. One tap opens the confirmation with the profile ready; heat still waits for your Start tap.

**The 30 seconds**
- **Preheat briefing:** "Ready in ~24 s" from your own heat-up history, the target and time, and one line from last time.
- **A sitting, not a cycle:** after two cycles a Session card shows how many you've done, the reload countdown and End.
- **The screen stays awake** while a cycle runs.

**After the dab**
- **The recap now tells you what to do.** "First pull 12 s before Ready" or "Peak ran 34 °F hot", with a Tune button that prefills the normal profile editor. It stays until you dismiss it.
- **Captured from the device button** is stated on the recap, so device-started cycles count as first-class.
- **From your history:** after three similar cycles, Stats suggests a shorter time or a lower temperature. It never changes anything by itself.
- **Battery in dabs:** "~9 dabs" from how much your own cycles actually use.
- **Care ritual:** when something is due, Home offers the 20 s warm q-tip cycle.

**Looks and small things**
- Three one-tap looks on Home, when the device is idle.
- A failed connection now mentions the Puffco app holding the link.
- Start logs how long the tap took to send, in Diagnostics.

**Not in this build:** ride-along 1v1, a scripted first-run demo, tab restructuring. See `docs/design/R8_FEEL.md`.

**Not verified:** compiled on CI only. Nothing has been rendered or run on the phone. The advice thresholds and heat-up estimate are tuned on synthetic cycles.

## v1.7.0 (build 7) — Alchemy

- **Alchemy theme:** choose from nine OPUS MAGNUM palettes. Citrinitas is gold on soot; Albedo is the light palette. Square plates, inscriptional headings and bundled mono controls replace glass and glow.
- **A new thermal instrument:** fixed engraved ticks, segmented cycle/heat scales and dither density that rises with temperature. Same target gesture and VoiceOver actions; no spinning dial or ornament.
- **Handling:** inverting buttons, square ledger sliders, framed ✓/✕ toggles and stepped hold progress. Sounds are brief and mechanical; all existing sound/haptic switches still apply.
- **Across the app:** themed moments, empty states, widgets and Live Activities; real lighting/profile colors remain framed data swatches. Alchemy protects its two-color palette from other equipped cosmetic effects without unequipping them.
- **Offline assets:** licensed Cormorant Garamond, Cinzel and IBM Plex Mono; a public-domain plate and static sigil. Licenses and art provenance are in About. Alchemy icon, Ruled Instrument and Dither Dissolve are free accessories, not rewards for use.
- **Accessibility:** optional faint CRT texture, forced off under Increase Contrast. Texture strength is lower than the style sheet to meet contrast floors; Rubedo metadata uses full ink.

**Not verified:** compiled on CI only. No screenshots, contrast measurement or device run have happened yet; the colour-contrast figures in THEMES are computed from the palettes. Check ON_DEVICE_TESTS steps 195–205 and the legacy-theme regression steps 190–194.


## v1.6.0 (build 6) — Heat and Ramp are two pages
_Includes everything from v1.5.0 below. Not yet on a phone. IPA compiles on CI._

**New**
- **Ramp tab.** Tabs are now Home · Heat · Ramp · Lights · 1v1. The Ramp tab holds everything about shaping the heat: what's armed on this slot, the curve drawn large against the slot's own temperature (with a live marker while it runs), the 15 presets with intensity, your saved ramps, and which slot each ramp follows.
- **Settings is a gear** at the top right of every tab (on Home, next to the battery). It opens inside the tab you're on, so the Stop strip stays visible.
- **Ramp editor** moved to its own screen, reachable from the Ramp page and from a profile.

**Better**
- **Heat is just "this cycle".** No ramp setup on it; when a ramp is armed or running, one line links to the Ramp tab. Home does the same.
- **Arming a ramp says what it did.** If it replaces a ramp a profile already had, or adds a library profile for the slot, you're told, and **Undo** puts it back. Editing a ramp by hand no longer leaves a stale "Armed: <preset>" badge.
- **Reset ramp learning** moved to the Ramp page, stays usable after one use, and says so when there's no device to reset.
- The profile editor no longer hosts a curve; it links to the ramp editor and keeps whatever ramp the library holds.

**Unchanged on purpose:** arming writes nothing to the device and starts no heat; a ramp runs only on the next cycle you start; never-exceed limits still clamp every ramp.

**Not verified:** the live marker's position is approximate (curve length minus time remaining) until you watch it on the Proxy, step 187. No screenshot run was spent on this page.

## v1.5.0 — flow, feel and UI fixes
- **Stop from every tab.** While a cycle runs, a strip with phase, temperature, time left and Stop sits above the tab bar. Errors and emergency-stop messages show on every tab.
- **Touch feedback.** Every button ticks at touch-down (Stop firmer); Haptics Off is silent everywhere.
- **One spacing scale** across the app.
- **Home:** errors no longer push Start/Stop down; presets grey out with a reason; "Edit <profile>" under the dial.
- **1v1 and House:** the live round scrolls with pinned controls, hold-to-start, every exit asks first (and warns about a heating device and a forfeited stake); Ready asks about an unplaced wager.
- **Results beside the control, Undo in Care, buttons on every offline/empty state, preheat confirmation shows why Start is blocked.**
- **Widgets and Live Activities:** big Stop, readable labels, unit follows your setting, stale widgets say "Last seen", Demo marked.
- Deferred: keeping tab scroll state, the Settings/Lights/House/Stats restructure, a widget link to Heat, Control Center Stop.

**To test:** `docs/ON_DEVICE_TESTS.md` Phase 14 (steps 160–176) and Phase 15 (steps 180–189).
