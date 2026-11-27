# Terpy UX audit — Group B (Heat · Profiles · Stats · Care + ramp trace)

Read-only. Repo: `<local path>`. Paths are under `App/`. **Line numbers are per file** (not concatenated). `[VISUAL-UNVERIFIED]` = needs eyes on a running build.
Scale under test: 4·8·12·16·24·32. Shared scaffolds every screen inherits (and that are themselves off-scale): `TScreen` margin **20** (`TerpyApp.swift:96`), stack gap **18** (`:89`), bottom pad **28** (`:98`); `TCard` padding 16 / inner gap 12 (`Components/TCard.swift:7,13`); `TSheet` padding **20**, gap 16 (`TCard.swift:78,100`); `TButtonStyle` min height 54 (chip 44), h-padding 22 / chip 14 (`Components/Controls.swift:73-74`).

---

## Heat tab (`Features/Heat/HeatView.swift`)

**Job:** see the live cycle, Start / Stop / Boost, glance at timers; occasionally pick a slot. (Ramps, recent cycles, profile links ride along.)
**Taps:** Start = Heat tab + 700 ms hold. Stop/Boost = Heat tab + 1 tap, but the control is the 3rd block in a long scroll. From any other tab: 2 taps (switch to Home/Heat → Stop). From pushed screens (Profiles, Stats, Care, SessionDetail): back out + tab switch.

**On screen that doesn't serve the job** (scroll order, `HeatView.swift`): status card + graph + draw meter (29-59) → action (61) → recap (64) → Demo card (70-81) → Timers card: reload toggle, stepper, multi-dab session (83) → Preset segment (85-95) → Edit slot / Profiles buttons (96-105) → **RampStatusCard (107)** → **RampPresetsSection, 15 rows ≈ 900+ pt (109)** → Recent cycles (111-123). 10+ cards on one tab; the ramp block alone is longer than the rest. Timers, preset picking, slot edit, library link, ramps and history are config / "one level down" material under the live readout.

**Spacing & alignment faults**
- Page gap 18 / margin 20 inherited (`TerpyApp.swift:89,96`); local layouts use 18 (`HeatView.swift:20`), 6 (`:21,22`), 10 (`:25,26`) beside 12 (`:19,23,24`) and 8 (`:34`) — four gaps for "row of related controls" in one file. Button-pair gap is 12 here (`:24`) but 10 in `PresetsView.swift:69`, `DeviceSlotsView.swift:75`, `RampCurveEditor.swift:69`.
- Titling pattern mixes on one screen: `TSectionLabel` above a card ("Preset" `:85`, "Recent cycles" `:111`, "Temperature ramps" `RampPresetsSection.swift:25`) vs headline inside the card ("Timers" `HeatComponents.swift:380`, "Temperature ramping" `:443`, "Demo device" `HeatView.swift:72`).
- Toast side inset is 16 (`HeatComponents.swift:201`) vs the 20 screen margin → toast edges don't align with cards.
- Gauge 76 here (`HeatView.swift:33`) vs 64 in Timers (`HeatComponents.swift:387`); chart heights: 170 here (`:265`), 160/150/140/170/220 in Stats, 120 in Care.

**Inconsistent components**
- Three temperature formatters: local `temp()` → `"505°F"` (`HeatView.swift:145-147`), `ProfileFormat.temp` → `"505 °F"` (`ProfileComponents.swift:6-8`), `M8Format.temp` (Stats/Care). Same value prints with/without a space by screen.
- "Preset" segment (`:85-89`) duplicates Home's Quick presets chips (`HomeView.swift:52-72`) and Home's ProfilePicker sheet (`:348-402`): three slot pickers.
- Counted/not-counted rule hard-coded three times (`HeatView.swift:115`, `StatsView.swift:73`, `SessionDetailView.swift:41`).

**Dead ends & missing states**
- **Disconnected is not designed.** Readout prints `dev.heaterF` unguarded (`HeatView.swift:43`); Home guards with `model.deviceAvailable ? dev.heaterF : 0` (`HomeView.swift:19`). A disconnected device can render "0 °F now" / "−18 °C now". No "Not connected" badge or Connect action anywhere on the page; phase badge only shows the idle label (`:36`). Graph + draw meter silently vanish (`:53-58`). Start's reason comes only from `blockedReason` under the button (`HeatComponents.swift:72-75`).
- Preset segment is not `.disabled` when running or disconnected (`HeatView.swift:86-89`); `selectProfile` silently returns in both cases (`Stores/DeviceStore.swift:765,767`). Running caption exists (`:90-94`); disconnected has none. Failure text (`actionError`) renders only on Home (`HomeView.swift:125-130`) and Faceoff (`FaceoffMatchViews.swift:348`), never on Heat → a refused slot select on Heat shows nothing.
- `Edit slot` disabled when disconnected/running with no reason (`HeatView.swift:97-98`).
- Recent cycles rows (`:118`; `CycleRow` `HeatComponents.swift:321-362`) are not tappable and there's no "See all / Stats" link; `SessionDetailView` is reachable only from Stats.
- Demo: signalled only by the "Demo device" card (`:70`, hidden in screenshot mode); no Demo badge in the header (Home has one: `HomeView.swift:206`).
- Ramp copy contradicts itself: empty state says "write it to a slot" (`HeatComponents.swift:459`) but the preset flow never writes the slot (`RampStore.swift:312-315`).

**Missing feedback & accessibility**
- Start/Stop haptics fire in `HeatStore` before the async send (`HeatStore.swift:354-358,368-372`) ✓. **Boost's haptic fires only after `session.boost` returns** (`DeviceStore.swift:716-728` → `HeatStore.swift:389-391`) — a BLE round trip, likely > 100 ms, with only the pressed style until then [VISUAL-UNVERIFIED on latency].
- `TButton` has no haptic of its own (`Controls.swift:33-51`; `Haptics.` appears only in toggle `:103`, slider `:280`, segmented `:336`).
- **Stop/Boost never pinned.** `HeatActionArea` is inside the `ScrollView` (`HeatView.swift:61`, `TerpyApp.swift:88`); at accessibility sizes the status card stacks (`HeatView.swift:19-26`) and pushes it down. No cross-tab strip: `ShellView.swift:12-30` and `Components/TTabBar.swift` have no cycle awareness.
- Toasts (`.heatToasts`) are attached only on Home and Heat (`HeatView.swift:127`, `HomeView.swift:104`). An emergency stop / "Stop didn't reach the device" while on Lights, 1v1, Settings or any pushed screen is invisible (haptic/sound only). Warm Q-tip embeds Start/Stop but has no toast host either.
- Pending-intent `ProgressView` has no label (`HeatView.swift:38`). Ramp lifecycle changes aren't announced to VoiceOver (only toasts are, `HeatStore.swift:412`).
- System `Stepper` (reload, `HeatComponents.swift:391`) is ~32 pt tall [VISUAL-UNVERIFIED].

**Top 3 fixes**
1. Pull ramps, timers, preset/slot config and history off the Heat tab; keep readout, graph, Start/Stop/Boost, recap, and a link to Recent cycles (→ session detail).
2. Pinned cycle strip (phase · time left · Stop · Boost) above the tab bar on every tab and pushed screen while `dev.phase.isRunning`; mount `.heatToasts` once in `ShellView`.
3. Design disconnected/Demo: guard readout like Home, one status row (Connected / Not connected + action / Demo), disable + explain the preset segment.

---

## Heat components (`Features/Heat/HeatComponents.swift`)

**HoldToStartButton** (`:10-85`) — 700 ms hold; quick tap shows a hint (`:24-29`, `:77-80`). Good: "Keep holding…" label is the non-motion progress cue (`:32`); VoiceOver default action starts directly (`:69`). Faults: fill animation is a hard-coded `.linear` not tied to Reduce Motion (`:58-64`; acceptable since text alternative exists); no haptic at hold-complete in the view (comes from `HeatStore.willStart`, `HeatStore.swift:358`, only after the session guard at `DeviceStore.swift:647`) → with `frozen != nil` / no session `startHeat()` returns silently (disabled button normally prevents this); the quick-tap hint never times out (`:27-28`).

**StopBoostRow / HeatActionArea** (`:88-140`) — Stop destructive-filled (`:100`), Boost secondary with a reason line (`:103-111`); cooldown keeps a secondary Stop (`:126-135`). Good. Faults: the same Stop control changes kind (`.destructive` `:100` → `.secondary` `:129`); layout height flips between Start (1 button + hint) and Stop/Boost (row + reason), so content below jumps when the phase changes [VISUAL-UNVERIFIED]. Stop/Boost 54 pt ✓.

**HeatToastBanner** (`:143-182`) — padding leading 14, vertical 6 (`:173-174`), inner gap 2 (`:160`): off-scale; dismiss 44×44 ✓ (`:168`). Emergency uses icon + title, not colour alone ✓.

**HeatGraph** (`:220-270`) — axes have no unit/title (`:253-262`); target line and draw rules unlabeled; a11y value is the latest point only (`:268`). Fixed 170 pt (`:265`).

**DrawMeter** (`:279-318`) — `.fixedSize()` label in a non-adaptive HStack (`:304-309`) [VISUAL-UNVERIFIED at AX sizes]; `.animation(.easeOut(0.2))` bypasses theme motion / Reduce Motion (`:303`).

**HeatTimersCard** (`:365-425`) — reload gauge + toggle + stepper + session timer + End session in one card with a 1 Hz `TimelineView` (`:381`). Gaps 14/12/6/8/2 (`:375-377,383,388`). Footer sentence is the only explanation of the 15-minute auto-end (`:421`). Configuration, not live status.

**RampStatusCard** (`:432-470`) — see "Ramp surfaces today". Faults: status line leaks engine telemetry "`Following the curve · 7 writes · path live`" (`:451`, raw `a.mode`); "Stop ramp" (secondary, `:452`) lives ~600 pt away from the red "Stop" with a different meaning; no progress along the curve while running; toggle `Run ramps on cycles` (`:447`) also governs device-button cycles but doesn't say so.

**Top 3:** (1) reusable pinned `CycleStrip` built from `StopBoostRow`; (2) move timers + ramp card out; (3) one toast host aligned to the 20 pt margin.

---

## Ramp presets section (`Features/Heat/RampPresetsSection.swift`)

**Job:** choose how the next cycle's temperature moves on the active slot.
**Taps:** Heat tab → scroll ~1.5 screens → tap a row (arms immediately; no confirm).

**On screen that doesn't serve the job:** 15 equal rows (`:58-64`; `BuiltInRampPresets.all` = `Packages/TerpyKit/Sources/TerpyKit/Heat/RampPresets.swift:101-116`) in one flat list, three families mixed (ids `shape-*` ×4, `match-*` ×5, `curve-*` ×6) with no grouping or filter; a header paragraph restating the mechanism (`:25`); "Intensity" slider shown before anything is selected (`:29-31`).

**Spacing & alignment faults:** row padding 14 × 10 (`:112-113`) vs `ProfileRowView` 16 × 12 (`ProfileComponents.swift:96-97`) vs Home picker 16 + min 52 (`HomeView.swift:385-386`); list gap 10 (`:58`); sparkline inset 6, radius 8 (`:93-94`); row text gap 2 (`:96`) — all off-scale. Row min 60 (`:114`) vs 52 / 72 elsewhere.

**Inconsistent components:** "Remove" is a 54 pt secondary `TButton` (`:43`), where the equivalent "Add" on the curve editor is a 44 pt chip (`RampCurveEditor.swift:82`).

**Dead ends & missing states**
- Disconnected: rows `.disabled` (`:63`) at 55 % opacity (`:116`); the reason caption sits **below the intensity slider and above the 15 rows** (`:48-55`) with no Connect / Demo action.
- **Silent side effects:** `RampStore.arm` creates or **overwrites** the library profile bound to the slot (`RampStore.swift:317-335`): if none is bound it silently adds a new library profile named like the slot chip (`:321-322`) and binds it (`:327`); if a hand-drawn ramp existed it's replaced (`:324`) — no confirm, no `ProfileStore.show()` notice. "Remove" then sets `ramp = nil` (`:338-347`).
- **Stale "Armed" state:** `armedPreset` returns the record whenever the bound profile has *any* ramp (`RampStore.swift:304-309`); after the owner edits the ramp in the Profile editor the badge still reads "Armed: <preset>".
- Curve is generated from slot temp/time at arm time (`RampStore.swift:324`); a later quick-edit changes the library profile but not the keyframes — needs an on-device check.
- Re-tapping the armed row re-arms instead of toggling off (`:61`); dragging intensity re-arms and re-saves the profile on every 0.1 step (`:33-38`).
- No haptic and no toast on arm; `arm` returns nil silently when locked (`RampStore.swift:318`).

**Missing feedback & accessibility:** rows are `.combine` with hint + `.isSelected` ✓ (`:119-121`); sparkline hidden from VO ✓; the "why disabled" caption is not in the rows' hint.

**Top 3 fixes:** (1) own page, grouped by family (Shapes / Match / Curves); selecting shows a large preview + intensity + "Use on slot N"; (2) notice/confirm when arming would replace an existing ramp or create a library profile; (3) disabled state with reason + action on the row/page.

---

## Profiles library (`Features/Profiles/ProfilesView.swift`)

**Job:** find a saved profile, edit it, or put it on a device slot.
**Taps:** Home Profiles card (1) or Heat "Profiles" (1) → tap row = edit (2). Write to slot: long-press row → "Write to slot…" → slot dialog → review sheet → confirm = 5.

**On screen that doesn't serve the job:** three hub tiles (Presets / Device slots / Slot sets, `:27-32`) above search; toolbar menu with 4 actions behind a "+" glyph (`:111-128`).

**Spacing & alignment faults:** tiles gap 10 (`:27`), icon/text gap 6 (`:154`), min 72 + v-pad 8 (`:159-160`); search h-pad 14 (`:49`) vs profile-name field 12 (`ProfileEditorView.swift:43`) vs notes 12 (`:97`) vs Care forms 10 (`CareView.swift:202,241`) — four insets for "text field in a card". Chip row gap 8 (`:54`) vs Home chips 10 (`HomeView.swift:55`). Chip row v-pad 4 (`:64`).

**Inconsistent components:** `ProfileRowView` (`ProfileComponents.swift:62-102`) has no chevron, so rows read as selection, not navigation; its `selected` parameter is unused here. Row doesn't show which slot a profile is bound to (DeviceSlots shows it from the other side, `DeviceSlotsView.swift:67-68`). `EnhancedBadge` says "Terpy-enhanced" for ramp *or* lighting (`ProfileComponents.swift:54-58`), so ramp profiles aren't identifiable in the list.

**Dead ends & missing states**
- Empty library: designed, primary CTA ✓ (`:68-78`). "No profiles match." has no action (`:80`).
- Primary actions hidden in a long-press context menu (`:89-105`): Favorite, Rename, Duplicate, Write to slot, Save as preset, Export, Delete. No swipe actions (not a `List`). VoiceOver named actions only for Delete and Duplicate (`:106-107`).
- `ProfileNoticeBanner` (Undo for delete, 8 s — `ProfileStore.swift:271`) is the **first item inside the scroll** (`:25`): if the list is scrolled when the owner deletes via the menu, Undo is off-screen and expires.
- `.draggable(profile.id)` on rows (`:88`) only has a target on DeviceSlots; undiscoverable here.
- "Write to slot…" disabled when disconnected with no reason (`:96`).

**Missing feedback & accessibility:** toolbar glyph `plus.circle.fill` (`:124`) labelled "Library actions" ✓ but looks like "Add" and hides Import/Export/Reorder. Favorite/Duplicate/Rename feedback is the top banner only, no haptic (`ProfileStore.swift:133-146`). Hub tiles are a fixed `HStack` with `lineLimit(2)` and no AX layout switch (`:27`, `:157`) — unlike Heat (`HeatView.swift:19-26`) — likely clips [VISUAL-UNVERIFIED]. Search min 44 ✓ (`:50`), clear 44 ✓ (`:43`).

**Top 3 fixes:** (1) notices as bottom overlay toast with Undo, not scroll content; (2) Edit / Write-to-slot on the row (trailing menu button + swipe) and show slot binding; (3) collapse hub tiles into one row of three adaptive links that stack at AX sizes.

---

## Profile editor (`Features/Profiles/ProfileEditorView.swift`)

**Job:** change a profile's temp/time/boost (and optionally its ramp), then save or write.
**Taps:** Profiles → row (1) → edit → Save (1). Write: Save-and-write (1) → slot dialog (1) → review (1).

**On screen that doesn't serve the job:** five cards (name+favorite `:37-58`, 4 sliders `:60-72`, ramp `:74-86`, tags+notes+lighting `:88-102`, errors/clamps `:104-109`) + 2 buttons. The ramp card embeds the whole curve editor (`:84`): segmented control, 200 pt graph, two buttons, boosts list, preview sentence.

**Spacing:** field insets 12 / 12 / 12 with min 44 (`:43-44,92-93,97`); inner headlines (`:76,89`) where other screens in the group use section labels.

**Inconsistent components:** Save is a 54 pt primary at the bottom of a long scroll (`:111`); no Cancel/Discard; back swipe discards the draft silently (no dirty tracking).

**Dead ends & missing states**
- **Clamp feedback is thrown away:** `save()` sets `clampNotes` (`:142`), then the caller `dismiss()`es (`:112`) — "Clamped temp: 600 → 590" is never seen on the plain Save path.
- "Save and write to a slot…" disabled when disconnected with no reason (`:118`).
- Toggling the ramp off then Save deletes the ramp (`:135`) with no confirm; ramp keyframes don't follow later edits to Time (`durationS` only informs the editor, `:84`).
- Validation error is bottom-of-page plain text (`:104-106`), away from the offending slider.

**Missing feedback & accessibility:** TSlider is adjustable with value/detail ✓ (`Controls.swift:300-309`); Save has no haptic (`TButton`); name counter changes text as well as colour ✓ (`:48-55`).

**Top 3 fixes:** (1) show clamp results before dismissing; (2) replace the inline ramp card by a one-line "Ramp: Terp 60 % · Edit ›" row — the natural seam for the ramp page; (3) dirty-state guard.

---

## Ramp curve editor (`Features/Profiles/RampCurveEditor.swift`)

**Job:** draw a custom temperature-over-time curve for one profile.
**Taps:** Profiles → row → toggle "Ramp through the cycle" → scroll to editor: 4+ taps before the first edit.

**On screen that doesn't serve the job:** interpolation segmented + 200 pt graph + range caption + Add/Delete + "Device boosts" list + preview sentence (`:24-107`) inside another card (`ProfileEditorView.swift:74-86`).

**Spacing:** stack gap 12 (`:24`), button gap 10 (`:69`), boosts gap 8 (`:78`), graph inset 8 (`:53`).

**Inconsistent components:** "Delete point" red 54 pt beside "Add point" (`:70-75`); boost "Add" is a 44 chip (`:82`), the main add is 54 — two sizes for one role. Boost remove is a bare red minus (`:94-100`).

**Dead ends & missing states**
- Graph has horizontal grid only, **no time/temperature tick labels** (`:31-37`); range sits as a caption (`:59`).
- Tap on empty graph adds a keyframe (`:50`, `add` `:203-209`) — a stray tap while scrolling past adds a point (with haptic, no undo).
- "Add point" appends 10 s after the *last* keyframe, not after the selection (`:211-219`); at cycle end it makes a same-time duplicate.
- Handles within 44 pt of each other overlap hit areas (1 s snap, ≤ ~300 pt plot) [VISUAL-UNVERIFIED].
- Boosts drawn only as unlabeled dashed `warning` rules (`:40-44`).

**Missing feedback & accessibility:** drag/add play `Haptics.selection` ✓ (`:200,208`); "Add point" button, Delete and boost edits play none. VoiceOver can nudge a point's **temperature only** (`:163-169`, `:246-252`) — time can't be edited, so VO users can't author a curve. System `Stepper` ~32 pt for boosts (`:89`) [VISUAL-UNVERIFIED].

**Top 3 fixes:** (1) full-height editor on the Ramp page with axis labels and a selected-point readout above the graph; (2) VO custom actions for time ±1 s; (3) undo for add/delete.

---

## Presets (`Features/Profiles/PresetsView.swift`)

**Job:** pick a starting point; add to library or send to a slot.
**Taps:** Profiles → Presets tile (2) → Add to library (1) or Write to slot (3+).

**On screen that doesn't serve the job:** each card carries name, nickname, Clamped badge, Care badge, value line, ramp badge + summary, intent, per-field clamp lines, two buttons (+ Delete for user presets) (`:42-81`) — ≈250 pt × 8+ presets.

**Spacing:** name gap 2 (`:44`), badge gap 6 (`:57`), button gap 10 (`:69`).

**Inconsistent components:** a preset with a ramp shows `EnhancedBadge` + one-line summary (`:56-61`) but no curve preview, whereas Heat ramp rows draw a sparkline (`RampPresetsSection.swift:89-94`). Two meanings of "preset": profile template here, ramp shape on Heat.

**Dead ends & missing states:** "Add to library" feedback is the banner at the top of the scroll (`:14`; `ProfileStore.swift:120`), off-screen from the tapped card; no haptic. "Write to slot…" disabled when disconnected, no reason (`:74`). Two side-by-side full-width buttons without AX stacking (`:69-75`).

**Missing feedback & accessibility:** buttons 54 ✓; clamp lines are text in warning colour ✓ (`:65-68`).

**Top 3 fixes:** (1) toast overlay for add; (2) collapse the card to name + value + intent, expand for detail; (3) reuse `RampPresetSparkline` when a preset has a ramp.

---

## Device slots + Slot sets (`Features/Profiles/DeviceSlotsView.swift`)

**Job:** see what's on the device's 4 slots and replace one safely.
**Taps:** Profiles → Device slots tile (2) → Write to slot (1) → pick profile (1) → review confirm (1) = 5.

**On screen that doesn't serve the job:** profile drag strip (`:32-52`), 4 slot cards of ~7 lines + 2 buttons each (`:54-96`), Restore originals (`:99-109`), Slot-sets link (`:110-113`), footer paragraph (`:116`). Slot sets is reachable from here and from the Profiles tile — two entries.

**Spacing:** chip gap 8 / h-pad 14 (`:35,40`), drag preview pad 10 (`:44`), button gap 10 (`:75`, `:167`), editor gap 14 (`:196`), drop-highlight radius 20 hard-coded (`:88`) vs theme card radius.

**Dead ends & missing states**
- Disconnected: honest text "Connect your device to see its slots." (`Stores/DeviceStore+Slots.swift:99`) in a card with **"Read again"**, which can't succeed while disconnected (`:22-27`); no Connect / Demo action.
- Loading ✓ (`:28-30`), error ✓.
- "Write to slot" / "New slot set" disabled with no reason when the library is empty (`:79`, `:179`).
- "Unlink" has no confirm and silently ends "ramp follows the slot" for that slot (`:80-82`; `RampStore.swift:79-82`); its icon `link.badge.plus` means "add link" (`:81`).
- Ramp copy "Ramps are off (Heat tab)" names the page being removed (`:70-71`).
- Dragging a chip from a horizontal strip onto cards further down a vertical scroll is awkward; the section label promotes it over the buttons (`:33`).
- `.refreshable` ✓ (`:120`).

**Missing feedback & accessibility:** drop target = 3 pt accent stroke ✓ (`:86-90`); no haptic on drop. `SlotSetEditor` rows 44 ✓ (`:217`). "New slot set" always defaults to "Daily" (`:177`).

**Top 3 fixes:** (1) slot card = name · values · one "Replace…" button; (2) designed disconnected card with action; (3) confirm Unlink and state what stops.

---

## Slot-write review sheet + quick edit (`Features/Profiles/ProfileComponents.swift:135-326`)

**Job:** confirm a slot write; quick-edit the active slot (Home dial long-press `HomeView.swift:31,109`; Heat "Edit slot").
**Faults:** CTA "Write N changes" is the last element of a scrolling sheet (`:241-246`) that opens at `.medium` (`TCard.swift:103`) → below the fold with 2+ slot plans [VISUAL-UNVERIFIED]. `.interactiveDismissDisabled` during write (`:191`) blocks the swipe, but the sheet's **X button is always live** (`TCard.swift:85-95`) — closing mid-write hides progress and, on failure, the "Restore previous values" offer (`:165-177`). Gaps 14 / card padding 14 (`:144,207`), 18 in quick edit (`:284`). Quick edit sequences two sheets with a 450 ms sleep (`:305`). Disabled-with-reason is handled well in quick edit (`:310-315`) ✓. Fixed `width: 92` field label (`:217`) can clip at AX sizes [VISUAL-UNVERIFIED].
**Top fix:** gate the X and detents by `flow.stage`; sticky bottom CTA; open `.large` when plans exist.

---

## Stats & history (`Features/Stats/StatsView.swift`)

**Job:** answer "how much / how hot / when" over a period; review a past session.
**Taps:** Home Today card (1) or Settings → Stats (2). Session: +1 row tap (+ "Show all").
**On screen that doesn't serve the job:** 12 sections in one scroll — span, 6-tile summary, Dabs, Avg temp, Heat time, Profile usage, Calendar, Best Rip Scores, 1v1 record, Odometer, **Pacing + Break tracker (toggles + Start a break = config)** (`:76`, `:204-231`), Sessions, Export (`:22-99`). "Not counted" as a headline stat tile is noise (`:131`).
**Spacing & alignment faults:** summary stack gap 10 (`:120`), tile gap 2 (`:138`), row gaps 10 / 2 (`:158,165`). Chart heights: 160 (`StatsCharts.swift:28`), 150 (`:64`), 140 (`:81`), 170 (`:97`), 220 (`SessionDetailView.swift:105`), 120 (`CareView.swift:280`), 170 (`HeatComponents.swift:265`) — one role, seven heights. Heat-map gaps 3, cell 13 (`StatsCharts.swift:134,136,161`).
**Inconsistent components:** `SettingsValueRow` is 40 pt min (`SettingsRows.swift:59`) among 44 pt controls; sections use `TSectionLabel` consistently here but Heat doesn't.
**Dead ends & missing states**
- Empty state is a note with no action (`:27-30`); summary tiles above still render zeros.
- Demo: only the subtitle "Demo history" (`:22`).
- Span selector scrolls away (`:23`).
- Sessions list is a non-lazy `VStack` in a `TCard` (`TCard.swift:13`); "Show all N" instantiates every row (`:82-87`) [perf risk with long history].
- Heat map isn't interactive (`StatsCharts.swift:157-165`).
- Odometer disconnected note is honest ✓ (`:70-72`).
**Missing feedback & accessibility:** export gives no confirmation beyond the share sheet; errors via note ✓ (`:97`). Charts have a label only, no summary value (`StatsCharts.swift:29,65,82,98`); heat map is `.ignore` with counts only (`:152-153`); intensity is opacity-only (`:167-170`) — mitigated by Less/More legend. Session rows: counted = filled vs hollow dot + VO value ✓ (`:159-164,178`); row min 44 ✓ (`:174`); summary stacks at AX ✓ (`:120`).
**Top 3 fixes:** (1) Overview (summary + one chart + recent sessions) with Charts / Calendar / Pacing & breaks / Export one level down; move Pacing & breaks to Care or Settings; (2) sticky span control; (3) empty state with "Start your first cycle" → Heat.

## Stats charts (`StatsCharts.swift`) / Session detail (`SessionDetailView.swift`)
- **Job (detail):** see one cycle's curve and whether it counted. Reached from Stats row only — **Heat's Recent cycles rows don't link here** (`CycleRow`, `HeatComponents.swift:321-362`).
- Detail repeats rules: Rip Score "—" plus a paragraph for non-1v1 sessions (`:39-40`); "Quality gate" row is a rule, not session data (`:41`). No actions (delete / export / note).
- Legend by colour word: "orange rules are boosts" (`:19`) but colour is `p.warning`, theme-dependent (`:99`) → copy can be wrong on a theme where warning isn't orange. Add a symbol legend.
- Chart empty state honest ✓ (`:81-83`); axis labels ✓ (`:102-103`); a11y label only (`:106`).
- **Top 3:** shared chart-height token; symbol legend; link Heat recent rows → detail.

---

## Care & maintenance (`Features/Care/CareView.swift`)

**Job:** log a clean / part swap, see when cleaning is due, find help.
**Taps:** Home Care-due row (only when due, `HomeView.swift:83-91`) or Settings → Care (2). Log a clean: "I cleaned it" (1).
**On screen that doesn't serve the job:** 8 sections — cleaning, Warm Q-tip, parts, log, battery, firmware, troubleshooting (5 prose items + 4 links) (`:19-53`). Battery chart, firmware row and troubleshooting prose are reference content beside the daily "I cleaned it".
**Spacing & alignment faults:** ring 54 / stroke 7, HStack gap 14 (`:74-81`), VStack gaps 2/6 (`:83,135`), form gaps 14 and field padding 10 (`:195,202,229,241`), `LogRow` gap 2 (`:168`), help rows pad 2 / gap 4 (`:336,340`).
**Inconsistent components:** part actions are 44 chips (`:145-146`) vs the 54 primary at page level (`:88`); steppers are system controls (`:95,102,205`).
**Dead ends & missing states**
- Silent state changes: "I cleaned it" (`:88`), part "Cleaned"/"Replaced" (`:145-146`) → `care.log` (`Stores/CareStore.swift:82-94`) — no haptic, no toast; the only evidence is a new row in the Maintenance log far below (`:35-43`).
- Destructive taps with no confirm/undo: part trash (`:148-153`), log delete (`:175-179`); log silently truncated to 30 rows (`:40`).
- Troubleshooting tells the owner to go to "Settings → Device → Reconnect / Forget this device / Fault log" as prose (`:311-320`) — no buttons. "Unlock key missing … Rebuild the IPA" is developer copy in owner UI (`:315-316`).
- Care isn't tab-reachable and appears on Home only when due.
- Demo ✓ ("Demo data", `:16`); disconnected ✓ (battery "Now" hidden + note, `:271-284`).
**Missing feedback & accessibility:** targets 44 ✓ (`:149,176,327`); ring is decorative-hidden with a text status ✓ (`:82-86`); due = ring colour + "Cleaning due" text ✓; add forms in a medium sheet with DatePicker + 2 menus + text field + Save may be covered by the keyboard [VISUAL-UNVERIFIED].
**Top 3 fixes:** (1) feedback on every log action (haptic + inline "Logged · Undo"); (2) confirm/undo for removals; (3) Care = cleaning + parts + log; Battery / Firmware / Help one level down; troubleshooting steps as real links.

## Warm Q-tip (`Features/Care/WarmQtipView.swift`)

**Job:** run one low-temp cycle and be told when to swab.
**Taps:** Care → Warm Q-tip (2) → Begin (1) → hold Start (1) = 4+, plus "select lowest profile on Home first" (`:31`).
**Good:** Start/Stop present via `HeatActionArea` (`:39`); "Cancel assist" while active (`:43`); icon + text for finished/aborted ✓ (`:76-81`); swab haptic via `CareStore` (`:246`) ✓.
**Faults / dead ends:** lowest-profile tip is text, not a button (`:30-32`) → owner must leave the page; "Begin" disabled when disconnected with the explanation in another card above (`:35`, `:48`); no toast host → "Start refused"/emergency toasts never show here; "[UNCONFIRMED]" dev tag in user copy (`:50`); `onDisappear` cancels only in `.waitingForStart` (`:52`) — leaving mid-warm leaves the assist running with no "Swab now" cue except by returning here. "Swab now" is a headline label inside a card (`:71-73`).
**Top 3:** (1) inline "Use <lowest profile>" button; (2) reuse the global cycle strip with a "Swab now" state; (3) remove dev tags from copy.

---

## Ramp surfaces today (UI + code), file:line

**How a ramp is armed today — a ramp belongs to a library `Profile` bound to a device slot; the Heat tab is one of two editors.**
- **Path A (built-in preset):** tap row → `RampStore.arm(preset, intensity)` (`RampStore.swift:317-335`): requires `!device.phase.isRunning` and a device key (`:318`); takes the profile bound to the active slot or creates one mirroring the slot chip (`:321-322`); sets `profile.ramp` from `preset.curve(baseF:durationS:intensity:limits:)` (`:324`); `profiles.save` + `profiles.bind(slot:)` (`:325-327`); `enabled = true` (`:328`); stores `ArmedPreset{presetID,intensity,profileID}` in `UserDefaults` key `terpy.ramp.armedPreset.<deviceKey>.<slot>` (`:298-301,329-332`); bumps `armRevision` (`:333`). `disarm()` clears the ramp and key (`:338-347`). **Nothing is written to the device.**
- **Path B (custom curve):** Profiles → ProfileEditor → toggle + `RampCurveEditor` (`ProfileEditorView.swift:74-86`) → `profile.ramp` saved (`:135`) → to run, the profile must also be bound to a slot (Device slots write/bind; `RampStore.rampProfile(slot:)` `:79-82`).
- **Run time:** `RampStore` subscribes to `HeatStore` events (`RampStore.swift:73` → `HeatStore.swift:142`); `.started → begin()` (`:89-131`) when `enabled` and `nextRamp` (`:85`: the bound profile on the *active slot* has a ramp) — so Terpy- and device-button-started cycles both ramp; `.ready/.updated → step()` (`:133-160`); `.ended/.emergencyStop → end()` (`:162-188`); owner `cancel()` (`:193-217`). `HeatStore` has no ramp code; the only `DeviceStore` hook is `rampBoost()` (`DeviceStore.swift:741`). Singleton via `ProfilesHub.ramps(for:)` (`ProfileStore.swift:316-319`), started by `ProfilesHub.start` (`:325`) from Home `.task` (`HomeView.swift:114`) and Heat `.task` (`HeatView.swift:132`).
- Master switch `enabled` persisted at `terpy.ramp.enabled` (`RampStore.swift:44-46,65,72`), default on.

**UI surfaces**
1. **Heat — RampStatusCard:** mounted `HeatView.swift:107`; `HeatComponents.swift:432-470` — master toggle (`:447`), Running badge (`:445`), active ramp name / summary / status (`:449-451`), **Stop ramp** (`:452`), next-cycle copy (`:455-457`), empty copy (`:459`), last-run line (`:463-466`).
2. **Heat — RampPresetsSection:** mounted `HeatView.swift:109`; `RampPresetsSection.swift:8-75` (intensity slider `:29`, armed badge + Remove `:41-44`, captions `:48-54`, 15 rows `:58-64`), `RampPresetRow` `:77-125`, `RampPresetSparkline` `:127-135`. Data: `Packages/TerpyKit/Sources/TerpyKit/Heat/RampPresets.swift:29-30,100-116`.
3. **Profiles — RampCurveEditor:** only used at `ProfileEditorView.swift:84` (card `:74-86`, init `:23-26`, save `:135`); editor `RampCurveEditor.swift:7-229`.
4. **Profile/preset/slot hints:** `EnhancedBadge` (`ProfileComponents.swift:54-58`) in `ProfileRowView` (`:86-88`); preset ramp line (`PresetsView.swift:56-61`); slot card badge + copy (`DeviceSlotsView.swift:62, 67-74`; "Ramps are off (Heat tab)" `:71`); footer (`:116`); review-sheet footer "Ramps and lighting stay in Terpy" (`ProfileComponents.swift:239`); `ProfileFormat.rampSummary` (`:35-39`).
5. **Home:** `ProfilePicker` label "Ramp runs with this slot" (`HomeView.swift:370-374`); `ProfilesEntryCard` "Next cycle ramps with <name>." (`:412,427-430`). **No ramp-running indicator anywhere on Home** (no other `ramps(for:)` consumer).
6. **Settings:** "Reset ramp learning" (`SettingsView.swift:112-118`), dialog (`:119-127`), state (`:8-9`) → `RampStore.resetMemory()` (`RampStore.swift:263-266`). Faults: after one use the button stays disabled "Ramp learning reset" for the view's lifetime (`:116`); `resetMemory` silently returns with no device key (`RampStore.swift:264`) yet UI flips to "done" (`SettingsView.swift:121-122`).
7. **Identifiers / tests:** `rampPreset.<id>` (`RampPresetsSection.swift:122`), `settings.resetRampLearning` (`SettingsView.swift:118`), `screen.heat` via `TScreen(id: "heat")` (`HeatView.swift:27`; `TerpyApp.swift:105`); screenshot suite shoots `heat` (`UITests/TerpyScreenshots/TerpyScreenshots.swift:17-18,56`). **No ramp references in `Extensions/`, `App/Background/` (intents, shortcuts, widgets, Live Activity) or UITests** (grep) → splitting won't break App Intents. Docs naming the Heat-tab ramps: `docs/STATUS.md:208`, `docs/ON_DEVICE_TESTS.md` steps 105-107, `docs/handoff/M5.md`.
8. Related, not UI: `FaceoffIntegration.swift:26` clears a base ramp for bot rounds.

**Implications for the split:** keep `RampStore` as-is. The new page needs (a) an explicit slot selector (today implicit = active slot), (b) one place for enable + status + Stop ramp, (c) preset gallery + custom-curve entry (move `RampCurveEditor` here; ProfileEditor keeps a one-line "Ramp: …" row), (d) "Reset learning" relocated from Settings, (e) copy that says "Heat tab" updated (`DeviceSlotsView.swift:71`), (f) a cycle-strip chip "Ramp running · Stop ramp". Heat tab keeps one row "Ramp: <armed preset> ›".

---

## Cross-cutting issues in this group

1. **No persistent cycle strip.** Start/Stop only on Home, Heat, Warm Q-tip (`HeatActionArea` at `HeatView.swift:61`, `HomeView.swift:171`, `WarmQtipView.swift:39`). Shell has no running state (`ShellView.swift`, `TTabBar.swift`). Toasts mounted on two screens only.
2. **No spacing tokens; off-scale literals everywhere.** Off-scale values in group B + scaffolds: 2 (11x), 3, 5, 6 (12x), 10 (19x), 14 (12x), 18, 20, 22, 28. Same role, different value: field insets 10/12/14; row padding 14x10 / 16x12 / 16 + min 52; button-pair gap 10 vs 12; card padding 16 default vs 14 override (`ProfileComponents.swift:207`, `HomeView.swift:413`); sheet padding 20 vs screen margin 20 (both off-scale); toast inset 16 vs margin 20; chart heights x7; tappable heights 44 / 52 / 54 / 60 / 72. Index of every off-scale `spacing:` / `.padding(N)` hit (`file: line:value`):
   - `HeatComponents.swift`: 160:2 173:14 174:6 293:10 330:2 331:6 376:14 388:6 401:2 407:2 · `HeatView.swift`: 20:18 21:6 22:6 25:10 26:10 · `RampPresetsSection.swift`: 58:10 93:6 96:2 112:14 113:10
   - `DeviceSlotsView.swift`: 29:10 40:14 44:10 75:10 167:10 196:14 · `PresetsView.swift`: 44:2 57:6 69:10 · `ProfileComponents.swift`: 72:6 87:6 124:14 144:14 147:10 154:10 179:10 207:14 284:18 · `ProfilesView.swift`: 27:10 49:14 154:6 · `RampCurveEditor.swift`: 69:10
   - `StatsCharts.swift`: 134:3 136:3 · `StatsView.swift`: 120:10 138:2 158:10 165:2 · `CareView.swift`: 74:14 83:2 135:6 168:2 195:14 202:10 229:14 241:10 340:2 · `WarmQtipView.swift`: 60:6
   - Scaffolds: `TerpyApp.swift`: 89:18 96:20 98:28 · `Components/TCard.swift`: 100:20 · `Components/Controls.swift`: 127:3 214:2 343:2 409:5 416:10 417:6
   (Scan covered `spacing:`, `.padding(N)`, `.padding(.edge, N)`, `padding:`; frame sizes and radii excluded.)
3. **Haptics aren't part of `TButton`.** Only toggle/slider/segmented tick (`Controls.swift:103,280,336`). Profile/Care actions (add preset, duplicate, favorite, log clean, remove part, arm ramp, Save) give no haptic and rely on a banner at the top of a scroll.
4. **Feedback placement.** `ProfileNoticeBanner` (`ProfilesView.swift:25`, `PresetsView.swift:14`) and Care log feedback live in scroll content away from the tapped control; Undo can be off-screen.
5. **Disabled without reason / silent no-ops:** preset segment (`HeatView.swift:86`), Edit slot (`:98`), Write-to-slot buttons (`ProfilesView.swift:96`, `PresetsView.swift:74`, `ProfileEditorView.swift:118`), slot-set buttons (`DeviceSlotsView.swift:171,179`), Settings ramp reset.
6. **Disconnected / Demo not first-class** on Heat, Stats, Presets; only DeviceSlots and Warm Q-tip say anything, and none offers Connect / Demo as the next action.
7. **Over-long config pages:** Heat (10+ cards), Stats (12 sections), Care (8), ProfileEditor (5 cards incl. the full ramp editor).
8. **Fixed 2-up button rows without AX stacking** (`PresetsView.swift:69`, `DeviceSlotsView.swift:75,167`, `RampCurveEditor.swift:69`, `ProfilesView.swift:27`) though the pattern exists in Heat (`HeatView.swift:19-26`) — not shared.
9. **System `Stepper`s** (~32 pt) in a 44 pt-target app: `HeatComponents.swift:391`, `RampCurveEditor.swift:89`, `CareView.swift:95,102,205`, `StatsView.swift:223` [VISUAL-UNVERIFIED].
10. **Motion:** transitions honour Reduce Motion via `theme.reduceMotion` (`HeatView.swift:66`, `HeatComponents.swift:203`, `ProfileComponents.swift:126`); raw animations bypass it (`HeatComponents.swift:58-64,303`). A running ramp has no visual/motion progress at all.
11. **Dev/engineering copy in owner UI:** "path live / N writes" (`HeatComponents.swift:451`), "[UNCONFIRMED]" (`WarmQtipView.swift:50`), "Rebuild the IPA" (`CareView.swift:316`).
12. **Orphan-ish screens:** SessionDetail (Stats only), WarmQtip (Care only), Care (Home only when due), RampCurveEditor (behind a toggle in an editor).
13. **Tab-bar clearance:** all group B screens use `TScreen` → `.clearsTabBar()` (`TerpyApp.swift:101`) ✓; sheets zero it deliberately (`TCard.swift:102`).

---

## Proposed ranked changes (impact vs effort)

| # | Change | Impact | Effort |
|---|---|---|---|
| 1 | **`CycleStrip`** pinned above the tab bar (phase, time left, Stop, Boost; "Ramp running · Stop ramp" chip) on all tabs + pushed screens while running; one `.heatToasts` host in `ShellView` | Very high (checklist 1 & 5; fixes hidden toasts) | M |
| 2 | **Split ramps into a Ramp page** (entry: one row on Heat, one row in Profile editor): grouped presets (Shapes / Match / Curves), intensity, custom curve editor, status, reset learning; remove `RampStatusCard` + `RampPresetsSection` from Heat | High | M–L |
| 3 | Fix silent side-effects of arming: notice/confirm when replacing a custom ramp or creating a library profile; fix stale "Armed" badge; haptic + toast | High | S |
| 4 | Slim Heat to the live job (readout, graph, actions, recap, 3 recent cycles → Stats link); Timers + preset/slot config one level down | High | M |
| 5 | Disconnected/Demo states: guard Heat readout (`HeatView.swift:43`), shared status row, disabled-with-reason + action ("Connect", "Try Demo") on Heat preset segment / Edit slot and on all Write-to-slot buttons | High | S–M |
| 6 | Spacing tokens (`Space.xs…xl` = 4·8·12·16·24·32) in `Theme`; replace the listed literals; one screen margin (20 → 16 or 24), one card padding, one row-card recipe, one field inset, chart-height tokens | Medium–high (enables the rest) | M |
| 7 | Global feedback: haptic in `TButton` (by kind), overlay toast for `ProfileStore.notice` + Care log with Undo (replace scroll-top banner) | Medium–high | S–M |
| 8 | ProfileEditor: show clamp results before dismiss; dirty guard; ramp as a row not an inline card | Medium | S |
| 9 | SlotReviewSheet: gate X/detents by `flow.stage`, sticky CTA, `.large` when plans exist | Medium (safety) | S |
| 10 | Stats: split Overview / Charts / Pacing (→ Care) / Export; sticky span; empty-state CTA; Heat recent rows → SessionDetail | Medium | M |
| 11 | Care: log feedback + undo for removals; Battery / Firmware / Help one level down; troubleshooting as real links; remove dev copy | Medium | S–M |
| 12 | AX/VO: shared `AdaptiveRow` (stack at AX) for 2-up buttons and hub tiles; 44 pt themed stepper; VO time-adjust for ramp keyframes; announce ramp state changes | Medium | M |
| 13 | Profiles list: trailing actions + slot-binding label; distinguish ramp vs lighting badge | Low–medium | S |
| 14 | "Reset ramp learning": move to Ramp page; fix stuck-disabled and silent no-device case | Low | S |
