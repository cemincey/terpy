# Terpy — update notes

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
