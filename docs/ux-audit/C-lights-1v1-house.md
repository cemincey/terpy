# Terpy UX flow & feel audit — Group C (Lights · 1v1/Faceoff · The House)

Read-only. Paths relative to `App/Features/` unless noted. `[VU]` = [VISUAL-UNVERIFIED] (needs a run). Shared files read for context: `Components/Controls.swift`, `Components/TCard.swift`, `TerpyApp.swift` (TScreen), `Features/Shell/ShellView.swift`, `Stores/FaceoffStore.swift`, `Stores/DeviceStore.swift`, `Stores/HeatStore.swift`, `Features/Heat/HeatComponents.swift`.

Scale used for spacing: 4·8·12·16·24·32. Off-scale = 1,2,3,5,6,10,14,18,20,22.

## 0. Facts that drive many findings

- **No live-cycle strip exists anywhere in the shell.** `ShellView.swift:12-31` renders the tab content and `TTabBar` only; `grep isRunning` in Shell/ and TTabBar returns nothing. Stop lives on Home/Heat plus three ad-hoc copies: live round (`FaceoffMatchViews.swift:334-338`), `FaceoffRunningStop` (`FaceoffComponents.swift:285-302`), `HouseRunningStop` (`HouseComponents.swift:292-309`).
- **`TButton` fires no haptic** (`Components/Controls.swift:32-51`). Only TToggle (`:103`), TSlider (`:280`) and TSegmented (`:336`) do. Every primary button below is silent unless its action or store plays one.
- **`TScreen` sets the layout tokens for every screen:** margin 20 (`TerpyApp.swift:96`), stack gap 18 (`:89`), top 8 (`:97`), bottom 28 (`:98`). `TCard` is padding 16 / inner gap 12 (`TCard.swift:7,13`). `TSheet` is padding 20 / gap 16 (`TCard.swift:78,100`). 20, 18 and 28 are off-scale.
- **The 1v1 match is a `fullScreenCover`** (`FaceoffView.swift:16-21`). It re-injects theme and model but not `tabBarClearance = 0`, which `TSheet` does reset (`TCard.swift:102`). Every `TScreen` inside the cover (pre-round, round result, match result) therefore still adds `tabBarHeight + 16` of bottom margin (`ShellView.swift:25`, `:41-45`) for a tab bar that is hidden. The Ladder roster sheet at `FaceoffMatchViews.swift:643-663` is a plain `.sheet` and does the same. [VU] for the exact height; the mechanism is in code.
- **`FaceoffStore.quit()` does not stop heat and forfeits any wager** (`Stores/FaceoffStore.swift:700-712`). It is called with no confirmation from 6 places (see cross-cutting #3).
- **Home uses hold-to-start** (`Heat/HeatComponents.swift:10,137`) with a `.secondary` Stop (`:129`). 1v1 live uses a one-tap "Start heat" and a `.destructive` Stop in the same slot (`FaceoffMatchViews.swift:336-342`).

---

## Lights (LightsView.swift)

**Job:** change the lantern/light colour, or turn it on or off. Secondary: sunset fade, per-phase colours, presets.

**Taps:**
- Lantern on/off: 1 (`:115`).
- Brightness: 1 drag (`:129`).
- New colour: swatch (`:279`) + "Show on lantern" (`:215`) = 2. Zero if live preview applies (`:207`, connected + idle).
- A Look: 1 (`:351`), but it only edits the studio (`LightingStore.swift:138-146`); it reaches the device via live preview or "Show on lantern".
- Sunset fade: lantern on, segmented, Start = 3 (`:152-156`).

**What's on screen that doesn't serve the job:** 7 sections and ~30 controls in one scroll (`:12-24`).
- Status, then a Lantern card holding four jobs (lantern, auto-off, brightness+stealth, sunset: `:108-168`).
- A Studio card with ~12 controls (`:172-225`).
- Then Looks (`:19`), unlocked Looks (`:20`), Heat phases (`:22`), Presets (`:24`).
- "Looks" is the fastest path to a colour but sits below the 12-control editor.
- Heat phases and Presets are config and belong one level down.
- Long captions inside cards (`:125`, `:136`, `:157`, `:318`, `:388`).

**Spacing & alignment faults:**
- Status row gap 18 (`:41`); badge rows 6 (`:50`, `:54`); label stack 6 (`:118`, `:352`); colour-slot row 10 (`:235`); palette grid 10/12 (`:276`); `.padding(3)` ×2 (`:243`, `:294`); `.padding(10)` (`:549`); preset text stack 2 (`:447`).
- Looks row padding 4/4 (`:368-369`).
- Same role "gap between chips": 8 in `:310`, `:331`, `:410`; 10 in `:235`, `:276`.
- Orb 96, strip heights 10/24/28/40, slot dots 36 are literals.

**Inconsistent components:**
- Preset delete is a bare trash `Button`, no confirm, no undo (`:462-468`); elsewhere destructive actions use `TButton(kind: .destructive)` (`:148`).
- Colour slot and swatch are hand-built circles with a 3-pt ring (`:238-249`, `:279-297`).
- "Use studio / Same as idle / Edit in studio" are chip TButtons (`:410-420`); other actions are full-width.
- `iconButton` (`:261-271`) duplicates the close-button style in `TSheet` (`TCard.swift:85-93`).

**Dead ends & missing states:**
- Disconnected: controls are `.disabled(!store.canWrite)` (`:117`, `:131`, `:135`, `:156`, `:217`). The reason and the Retry/Demo actions live only in the status card at the top (`:78-98`). Scrolled down, you see greyed controls and no reason.
- "Start sunset fade" is disabled when the lantern is off with no inline hint (`:156`); the explaining error (`LightingStore.swift:299-301`) is unreachable because the button is disabled.
- "Use as … color" is disabled while heating, no reason (`:222`).
- Result and error feedback for every write (`store.note`, `store.error`, busy spinner) renders only in the status card (`:52`, `:63-71`). Flip Stealth or drag Brightness lower on the page and the confirmation or failure is off-screen. [VU]
- No Stop or live-cycle indicator on this tab, although the screen knows a cycle runs: "Preview pauses during a heat cycle" (`:208-211`), orb goes dark while heating (`:39`).
- Empty Presets text is good (`:436-440`). No loading state while the first device read is pending. [VU: what toggles show before read-back]

**Missing feedback & accessibility:**
- No haptic on Retry, Try again, Start/Cancel sunset, Show on lantern, Use as profile colour, Apply/Delete/Save preset, Use studio, Edit in studio (TButton is silent; `LightingStore.swift` has no `Haptics` calls). Haptics exist only on swatches, slots, moods, Looks (`:238`, `:281`, `:314`, `:351`).
- Applying a preset (`:443`) has no visible change at the tap point; the note appears at the top.
- VoiceOver for colour slots reads "Color 1, #7fe3ff" (`:248`): a hex string.
- 5-way phase segmented (`:391-399`): at AX sizes labels wrap by character. [VU]
- Colour slot row: Proxy allows 6 colours (`Packages/TerpyKit/.../Lighting/LightingModel.swift:89`); 6 swatches + minus = 7×44 + 6×10 = 368 pt in a card interior of 390−40−32 = 318 pt. The HStack (`:235-258`) has no wrap. [VU, arithmetic from code]
- Status card (`:41-62`): 96-pt orb plus badges with `lineLimit(1)` (`Controls.swift:413`) truncates at large sizes. [VU]
- Reduce Motion: nothing animates here. n/a.
- Targets: swatches/slots/+−/trash all 44. No sub-44 taps. `.clearsTabBar()` via TScreen.
- Not colour alone: selected swatch has a check (`:289`) and `.isSelected`. Looks selection is a 2-pt ring + tint (`:355-358`) with `.isSelected` (`:365`): marginal.

**Top 3 fixes:**
1. Put the result line next to the touched control (or one pinned toast), and a disabled reason under every disabled control.
2. Re-order and split: status + lantern + brightness, then Looks, then Studio, then "Phases & presets" and "Sunset" as pushed sub-screens.
3. Add the live-cycle strip with Stop (cross-cutting #1) and a haptic on write success/failure.

---

## 1v1 lobby (FaceoffView.swift → FaceoffLobbyView)

**Job:** start a match (Daily, Quick, Ladder…). Secondary: see rating.

**Taps:**
- Daily: row (1) → pre-round → Ready (2) → Start heat (3).
- Quick/Ladder/Steady/Precision: mode row (1) → roster → bot row (2) → sheet Start (3) → pre-round → Ready (4) → Start heat (5).
- Between 3 and 4 is a hard-coded 450 ms sleep so the sheet can dismiss before the cover presents (`FaceoffRosterView.swift:123-127`).

**What's on screen that doesn't serve the job:**
- The House entry row is first, above the rating (`FaceoffView.swift:70`): the casino ahead of the game.
- Then Rating (`:85`), Level (`:86`), Streak (`:87`), optional restore (`:89-106`), optional no-device (`:108-117`), 6 mode rows (`:122-126`), Match settings (`:128-144`), More (progression, trophies, calibrate, roster names: `:146-166`), permanent "How you're scored" (`:168`, `:275-295`).
- Launcher, stats, settings and documentation share one scroll. The scoring card is static help; difficulty is config.

**Spacing & alignment faults:**
- Row gap 12 (`:122`, `:147`) vs roster rows 10 (`FaceoffRosterView.swift:19`) vs roster-settings rows 10 (`FaceoffRosterSettingsView.swift:35`): same role.
- Rating card gaps 6 and 8 (`:204`, `:214`); scoring rows gap 10 (`:284`).
- Row padding: `FaceoffRow` 16/10 (`FaceoffComponents.swift:334-335`), `HouseRow` 16/10 (`HouseComponents.swift:344-345`), roster row 14/10 (`FaceoffRosterView.swift:64-65`), roster-settings row 14/0 (`FaceoffRosterSettingsView.swift:55`); min heights 54/54/64/54.
- Title/subtitle stack gap 2 in four files.

**Inconsistent components:**
- `FaceoffRow` and `HouseRow` are near-duplicates (`FaceoffComponents.swift:305-341`, `HouseComponents.swift:314-351`).
- Chevron defined 3 ways: private (`FaceoffView.swift:173-177`), inline (`:265-267`), `HouseChevron` (`HouseComponents.swift:353-362`).

**Dead ends & missing states:**
- No device: a card says "Rounds need your Proxy, or Demo mode in Settings" with **no button** (`:108-117`). Lights offers "Retry now" and "Use Demo mode" in the same situation (`LightsView.swift:86-92`).
- Ghost "Locked" is a disabled row whose subtitle states the next step (`:251-261`): fine.
- The disclaimer gate hides the game but not the House link above it (`:70` vs `:71-73`).
- After a mid-cycle quit the lobby has no Stop.

**Missing feedback & accessibility:**
- Mode rows, "Got it", "Restore", "Keep it" are silent (no haptic; visual press only).
- Rating card `.combine` (`:225`). Targets ≥ 54. `.clearsTabBar()` via TScreen. OK.
- Rows have `Spacer(minLength: 8)` and no stacking fallback at AX sizes (`FaceoffComponents.swift:331`); subtitles wrap. [VU]

**Top 3 fixes:**
1. Order: Daily/Quick/Ladder first, rating compact, House row below the modes; give the no-device card `Use Demo mode` / `Retry` buttons (reuse the Lights block).
2. Move Match settings into the pre-round or behind a row; move the scoring card into a help sheet.
3. Merge `FaceoffRow` into `HouseRow`; one row padding token (16/12).

---

## Opponent roster (FaceoffRosterView.swift)

**Job:** pick an opponent and start. **Taps:** row (1) → detail sheet → Start (2).

**What's on screen that doesn't serve the job:** all tiers listed, no marker for "your next fight" in Ladder (`:15-24`); the unlock rule caption sits after the list (`:25-28`). Locked rows open a full sheet whose only content is a lock reason.

**Spacing & alignment faults:** row padding 14/10 (`:64-65`); detail stack 14 (`:90-91`); stat rows 6 (`:143`); row gap 10 (`:19`). 14/10/6 are off-scale; FaceoffRow uses 16/10 for the same role.

**Inconsistent components:** detail is a `tSheet` titled with the bot name while the screen has a nav bar. Stat bars are hand-built `GeometryReader` capsules (`:150-156`), not `HouseProgressBar` (`HouseComponents.swift:428-444`) or `RipMeter`.

**Dead ends & missing states:** locked detail has a lock label and no CTA or link to the blocking tier (`:130-134`).

**Missing feedback & accessibility:**
- **Start is below the fold of a medium-detent sheet.** `TSheet` uses `[.medium, .large]` (`TCard.swift:103`). `BotDetail` is a ScrollView: header, play style, 6 stat rows, signature, presets, H2H, then Start (`:89-136`), roughly 550+ pt in a ~400 pt visible area. [VU]
- The 450 ms sleep + `close()` (`:123-127`) is a window where nothing visibly responds to the tap beyond the sheet closing.
- Row `.combine` + hint (`:71-72`) and stat labels (`:163-164`) are good.

**Top 3 fixes:** (1) Pin Start outside the ScrollView, or open at `.large`. (2) Mark and scroll to "next fight" in Ladder. (3) Replace the 450 ms sleep with an `onDismiss` handoff.

---

## Pre-round (FaceoffMatchViews.swift:6-167)

**Job:** confirm opponent and rules, optionally wager, press Ready.
**Taps:** Ready (1); with a wager: chip + Place (≥ 2) + Ready.

**What's on screen that doesn't serve the job:** score line, opponent card with banter, Rules card (segmented, preset load, 3 notes), "Your profile" card with a long caption, Wager card (stake chips, details, odds note, prop chips, prop description, prop stake chips, Place), a warning, Ready, Quit (`:18-88`). Ready is the 8th block.

**Spacing & alignment faults:** header row gap 14 (`:21`); score line `padding(.horizontal, 4)` (`:102`); `VStack(spacing: 4)` (`:30`). Inside the cover the bottom margin includes `tabBarClearance` for a hidden tab bar. [VU]

**Inconsistent components:** wager chips are `ViewThatFits` + TButton chips (`HouseWagerViews.swift:298-319`) vs segmented controls (`:113`).

**Dead ends & missing states:**
- **No device:** warning text only (`:75-79`); Ready disabled (`:84`). The tab bar is hidden, so Settings is unreachable; the only exit is "Quit match". No Demo or Retry button.
- **Ready ignores a running cycle:** `disabled(!dev.isConnected || store.presetBusy)` (`:84`). **No Stop on the pre-round** (no `FaceoffRunningStop`, unlike `:421`, `:527`).
- **A selected stake is dropped silently.** Stake and prop chips are local `@State` (`HouseWagerViews.swift:37-39`). Select "25", tap the primary Ready, and the match starts with no wager and no notice. Only the secondary "Place wager" books it (`:85`).
- Preset load has a disabled reason (`:129-132`) and error text (`:148-150`): good.

**Missing feedback & accessibility:**
- Ready: store fires a heavy impact (`Stores/FaceoffStore.swift:431`). OK.
- "Quit match": no confirm although the wager note says leaving forfeits (`HouseWagerViews.swift:83`, `:188`).
- Score line `.ignore` with label (`:103-104`). OK.
- At AX sizes Ready is many screens down. [VU]

**Top 3 fixes:** (1) Pin Ready (and Quit as a text button) in a bottom `safeAreaInset`; set `tabBarClearance` to 0 in the cover. (2) If a stake is selected and not placed, Ready places it or asks. (3) Add `FaceoffRunningStop` and a Demo/Retry action when disconnected.

---

## Countdown (FaceoffMatchViews.swift:171-203)

**Job:** wait 3 s. **Taps:** 0. Clean: number, one line, Cancel.

**Spacing & alignment faults:** margins 24 (`:196`) and bottom 24 (`:194`); pre-round and live use 20 (`TerpyApp.swift:96`, `FaceoffMatchViews.swift:224`). Three margins in one flow.

**Dead ends & missing states:**
- **"Cancel" calls `store.quit()`** (`:193`): label says "back", effect is leave the match and forfeit the stake, no confirm.
- No Stop here, though the owner can press the device button during the 3 s.

**Missing feedback & accessibility:** haptic per number (`FaceoffStore.swift:431,437`) + tick sound (`MomentFeedback.swift:18-20`): good. Reduce Motion: scale 1 vs 2.4 and opacity transition (`:182`, `:186`). The VO label exists (`:187`); per-tick announcement not present. [VU]

**Top 3 fixes:** (1) Cancel returns to pre-round. (2) Add the running-Stop block. (3) One margin value.

---

## Live round (FaceoffMatchViews.swift:207-381) — the checklist-1 screen

**Job:** run the cycle and stay in control: Start, Stop, watch meters.
**Taps:** Start heat (1) and Stop (1) share one bottom slot.

**What's on screen that doesn't serve the job:** bot header + bot Rip Meter + bot curve, hairline, your header, temp, clock, your Rip Meter, your curve, pulls line, link note, then controls (`:217-222`, `:228-325`). Two 70-pt curves (`FaceoffComponents.swift:101`). The bot half is as tall as yours.

**Spacing & alignment faults:** root `VStack(spacing: 14)`, `.padding(.horizontal, 20)`, `.padding(.vertical, 12)` (`:216`, `:224-225`); controls gap 10 (`:330`); bot meter gap 8 (`:248`). 14 and 10 are off-scale.

**Inconsistent components:**
- Start: Home is hold-to-start (`HeatComponents.swift:10,137`); here a one-tap `TButton` (`:340`).
- Stop: Home `.secondary` (`HeatComponents.swift:129`); here `.destructive` (`:336`).
- `HoldToDraw` (`:384-404`) and `DemoHold` (`FaceoffCalibrationView.swift:157-178`) are copy-pasted.

**Dead ends & missing states:**
- **Stop is not covered by anything in this stage:** no sheet, no overlay, no `CelebrationBurst`; `showRankUp` is gated on `!isRunning` (`FaceoffView.swift:34-36`); burst is `allowsHitTesting(false)` (`Components/Celebration.swift:37,58`).
- **The layout isn't scrollable.** `FaceoffLiveView` is a bare `VStack` with a `Spacer` before the controls (`:216-223`): no ScrollView, no `ViewThatFits`. At large/AX Dynamic Type the two cards grow, the `Spacer(minLength: 0)` collapses, and the bottom controls (Stop, End round, Quit) are pushed off-screen first. [VU for the size; the structure guarantees it at some size]
- **Start→Stop is a same-spot swap on a one-tap button.** After Start, the optimistic phase flips (`DeviceStore.swift:648`) and Stop appears under the finger. A double-tap becomes Start then Stop (Stop cancels the pending start, `DeviceStore.swift:674`, `:656-659`). Hold-to-start on Home avoids this.
- **Quit and End round sit 10 pt under Stop** (`:351-355`). A mis-tap ends the round or forfeits the wager with no confirm, and `quit()` leaves the cycle running (`FaceoffStore.swift:700-712`); you land in a lobby with no Stop.
- "Start heat" is disabled when disconnected with no reason (`:341`). The link-loss note is a small caption inside the "You" card (`:319-323`) with no Reconnect action.
- Stop has no "Stopping…" state here; it relies on `dev.phase`. `actionError` is caption text (`:348-350`).

**Missing feedback & accessibility:**
- Start/Stop give a medium impact via `heat.willStart/willStop` → `haptic(nil)` (`HeatStore.swift:358`, `:372`, `:434-436`): OK.
- **No VoiceOver announcements** for "Window open", "Preheating", "Ease off" or link loss: no `UIAccessibility.post` anywhere in `Faceoff/` (grep); House does announce.
- The bot half's `TimelineView(.animation(minimumInterval: 1/30))` (`:246`) redraws at 30 fps while the bot is shown. Data, not decoration, so no Reduce Motion variant is needed; battery cost. [VU]
- Targets: Stop/Start/End/Quit 54, HoldToDraw 56. OK. Not colour alone: "Ease off" label + icon + tick (`FaceoffComponents.swift:128-132`, `:140-145`).

**Top 3 fixes:**
1. ScrollView body + controls pinned in `safeAreaInset(.bottom)`; collapse the bot half to one line + meter at large sizes.
2. Start via the Home `HoldToStartButton` (or arm-then-confirm), never sharing the Stop slot; Quit/End round into a "⋯" menu with a confirm when a wager is open or a cycle runs.
3. `quit()` while `dev.phase.isRunning` should say "Your device is still heating" and offer Stop first.

---

## Round result (`:408-496`) and Match result (`:512-726`)

**Job:** see who won; continue (Next round / Rematch / Done).
**Taps:** Next round (1) after about 7 blocks of scroll; Rematch/Done (1) after about 12.

**What's on screen that doesn't serve the job:**
- Round result: running-stop, ScoreReveal, PB callout, banter, breakdown, bot events, report, Next, Quit (`:421-484`). Next round is the 7th block.
- Match result: Stop, rating, wager line, trophy reveal, ladder callout, PB callout, banter, Unlocked, Rounds, `RewardsResultSection`, restore card, Rematch, Double-or-nothing, Done (`:527-636`). Four celebrations stacked in one scroll.

**Spacing & alignment faults:** roster-sheet wrapper `padding(.horizontal, 16)` / `.padding(.top, 8)` (`:648-649`) vs 20 elsewhere. Breakdown columns fixed 64/84 pt (`FaceoffComponents.swift:199-201`, `:237`, `:244`).

**Inconsistent components:** plain `.sheet` + toolbar "Done" for the Ladder roster (`:643-663`) vs `tSheet` + X elsewhere. Unlock rows: tappable for opponents, plain text for the rest, same styling (`:685-709`).

**Dead ends & missing states:**
- Stop is shown at the top (`:421`, `:527`) and scrolls away with the content; scrolling to Next round puts it off-screen. Not pinned.
- Rank-up takeover is correctly gated off while a cycle runs (`FaceoffView.swift:34-36`) and disappears if a cycle starts mid-view.
- "arrives in an update" unlock rows (`FaceoffComponents.swift:393-398`) are non-actionable text under "Unlocked".
- A failed double-or-nothing is silent: `_ = try? economy.placeDoubleOrNothing(...)` and `guard … else { return }` (`HouseWagerViews.swift:276-279`).

**Missing feedback & accessibility:**
- ScoreReveal skips via `onTapGesture` on a non-button (`Moments/ScoreReveal.swift:55`); VoiceOver skips reveals (`MomentFeedback.swift:52`); Reduce Motion variants present (`ScoreReveal.swift:53`, `:195`, `:233`).
- Match-win burst is an overlay with `allowsHitTesting(false)` (`:557`): never blocks touch.
- Breakdown at AX: fixed 148 pt of columns leaves names to wrap; numbers shrink to 0.5. [VU]
- No explicit winner announcement beyond the title. [VU]

**Top 3 fixes:** (1) Pin one primary CTA ("Next round" / "Rematch") + Stop in a bottom bar. (2) Collapse Rounds, Unlocked, Rewards into one "Details" disclosure. (3) Show failed double-or-nothing as a visible line.

---

## Faceoff sub-screens

### Trophy shelf (FaceoffTrophyShelfView.swift)
- **Job:** look at trophies/history. **Taps:** 1 from lobby (`FaceoffView.swift:149`).
- Doesn't serve: 15-row recent-matches list shares the screen with trophies and unlocks (`:48-94`).
- Spacing: tile padding 10 (`:39`), grid gaps 12 (`:25`), stacks 6/2/2 (`:28`, `:73`, `:82`).
- States: empty trophies card (`:12-23`) and "No matches yet." (`:65-68`) are honest but have no "Play a match" action.
- Unlock rows are text-only (`:51-57`) with "usable in an update" (`:58`): dead rows.
- Fix: action in empty states; collapse the unlock list; tiles open the bot.

### Calibration (FaceoffCalibrationView.swift)
- **Job:** calibrate the draw sensor. **Taps:** open (1) → Start (2) → rest 4 s → 3 pulls.
- Doesn't serve: the permanent "Pull-warn level" card under the flow (`:110-119`).
- Spacing: stat stack 2 (`:142`).
- States are well covered: disabled-with-reason (`:97-107`), failed (`:76-86`), done (`:60-75`), cancel (`:56`), `onDisappear` stop (`:121-123`).
- Gap: Start is disabled while a cycle runs ("Wait for the heat cycle to finish", `:103-105`) with no Stop on the screen.
- No haptic when a pull is counted. [VU]
- Progress and steps have labels/values (`:31-33`, `:138`).
- Fix: Stop in the running block; haptic per counted pull; pull-warn to its own row.

### Roster names (FaceoffRosterSettingsView.swift)
- **Job:** rename a bot. **Taps:** row (1) → type → Save (2).
- Doesn't serve: photos + parody toggles with two long captions share one card (`:17-32`).
- Silent side effect: Parody on forces Bot photos off (`:26`); disclosed in the caption (`:29`) but not at the moment of change.
- Spacing: row padding 14 / min 54 (`:55-56`); text field min 48 (`:82`) is a fifth height.
- Two entry points (`SettingsView.swift:100`, `FaceoffView.swift:161`): not orphaned. No haptic on Save.

### Bot photo credits (BotPhotos.swift:75-111)
- Reachable from Settings → About (`Settings/AppSettingsViews.swift:204`).
- `Link("Source")`/`Link("License")` are caption-size, 3 pt apart (`:91`, `:99-102`): taps well under 44 pt.

---

## The House (HouseView.swift, HouseComponents.swift)

**Job:** claim a free pull/spin, or pick a game and play.
**Taps:** lobby row (1) → House → row (2) → game button (3).

**What's on screen that doesn't serve the job:** order is Stop (if running), Balance, Earned today (2 rows + bar + caption), Free today, Games, Stats (7 rows), Ledger (3 rows + link), Odds (`HouseView.swift:19-28`).
- The first card under the balance is about *matches* (paid-match cap), not the House.
- Stats and ledger are history; the free pull is the third section. [VU for position]
- Duplicate destinations: Capsule as "Free capsule pull" (`:133`) and "Capsule machine" (`:186`); Scratch as "Free scratch cards" (`:150`) and "Scratch-offs" (`:199`).

**Spacing & alignment faults:**
- `HouseRow` 16/10 (`HouseComponents.swift:344-345`).
- `HouseRarityBadge` padding 10/6, icon gap 5 (`:408`, `:418-419`) duplicates `TBadge`'s literals (`Controls.swift:409`, `:416-417`).
- `HouseValueRow` gaps 8/10, min 32 (`:375-376`, `:395`); `HouseLedgerRow` 2/10 (`HouseView.swift:297-309`); `HouseBalanceLine` 6 (`HouseComponents.swift:271`).
- Corner radii 28/10/12 are literals (`CapsuleMachineView.swift:144`, `TerpSlotsView.swift:194`, `ScratchOffView.swift:244`), not `theme.shape`.

**Inconsistent components:**
- `HouseRunningStop` copies `FaceoffRunningStop` with different wording ("Your device is heating." vs "…still heating.", `HouseComponents.swift:303` vs `FaceoffComponents.swift:296`).
- Disabled explanations differ per game: Slots explains (`TerpSlotsView.swift:36-40`); Capsule and Scratch don't (`CapsuleMachineView.swift:236`, `ScratchOffView.swift:55`).

**Dead ends & missing states:**
- House off: text only, "Turn it on in Settings → 1v1 → The House" (`HouseView.swift:336`, `CapsuleMachineView.swift:328`), no button.
- Broke: balance below price, no free credit → greyed button, no "how to earn" path.
- "Used" and "Spun this week" (`HouseView.swift:142`, `:172`) say nothing about when it returns.
- Full ledger with no entries is an empty card, "Last 0 entries" (`:277-284`); the inline section has "Nothing yet." (`:247-251`).
- `saveError` is shown on the balance card (`:75-79`) without a Retry.

**Missing feedback & accessibility:**
- Balance count-up: sound + Full haptic (`HouseComponents.swift:15-18`, `:248`), Reduce Motion path (`:249`). Good.
- Rarity/status never colour-only (`:75-83`, `:400-425`). Rows `.combine` (`:349`); `HouseValueRow`/`HouseLedgerRow` stack at AX (`:375-376`, `HouseView.swift:297-299`). `HouseEntryLink` has a hint (`:462`). Good.
- Stop is first in the scroll, not pinned (`HouseView.swift:19`).

**Top 3 fixes:** (1) Order: Free today → Games → balance as compact header → "More" rows (Earned, Stats, Ledger, Odds) as sub-screens. (2) House-off and broke states get buttons ("Open Settings", "How to earn"). (3) One pinned Stop strip.

---

## Wager UI (HouseWagerViews.swift)

**Job:** optionally stake Terps. **Taps:** stake chip (1) + Place (2); with a prop: +2 to +3.

**What's on screen that doesn't serve the job:** a prop-bet sub-form (4 kinds, description, stake chips, payout line) nested in the pre-round card (`:94-116`), on a screen whose job is "Ready".

**Spacing & alignment faults:** chip rows gap 8 (`:306-307`). OK.

**Inconsistent components:** chips here (`:312-318`) vs `TSegmented` for bets on Slots (`TerpSlotsView.swift:63`): same role, different control.

**Dead ends & missing states:**
- Unavailable states are explained: wagers used up, stake cap, not connected (`:55-60`, `:88-90`). Good.
- Place error is text only (`:63-65`, `:164`); `Haptics.selection()` plays only on success (`:162`).
- Silent drop on Ready (see Pre-round); silent failure of double-or-nothing (`:276-279`).
- The wagers odds section is only reachable from the House root Odds sheet (`HouseView.swift:38`); the pre-round card has inline notes only (`:83`).

**Missing feedback & accessibility:** chip rows are labelled (`:72`, `:100`, `:108`); selection is by fill + `.isSelected`. The placed card is `.combine` (`:190`). No announcement when the wager is placed. [VU]

**Top 3 fixes:** (1) Collapse prop bets behind "Add a prop bet". (2) Place on Ready or warn. (3) Haptic + announcement on both outcomes; visible double-or-nothing failure.

---

## Capsule machine (CapsuleMachineView.swift)

**Job:** pull a capsule. **Taps:** 1 (Free pull / Pull for N), then "Later"/"Use now" (1) to pull again.

**What's on screen that doesn't serve the job:** pity card (`:46`) and Odds button (`:47`) below the pull buttons. Fine.

**Spacing & alignment faults:** button stack 10 (`:224`), action row 10 (`:290`), stage 200×200 with radius 28 (`:144-147`), badge row 8 (`:257`).

**Inconsistent components:** "Use now" plays `Haptics.selection()` (`:297`); the pull buttons don't. The reveal card is the only card with a coloured sticker shadow (`:256`).

**Dead ends & missing states:**
- **No skip.** Drop 750 ms + crack 700 ms (`:86-91`), pull buttons disabled during it (`:239`). Reduce Motion/VoiceOver jump straight to the end (`:84`, `HouseComponents.swift:58`).
- Disabled "Pull for N Terps" with no reason when broke (`:236`).
- `replayPending` replays a booked pull on re-entry (`:53`, `:72-80`): honest.
- Stop is first in the scroll (`:32`); nothing covers it during the animation.

**Missing feedback & accessibility:** rarity-voiced haptic (`HouseComponents.swift:20-31`); the balance is held so the cost shows at once (`:34`, `:63`); the result is announced (`:98`); the stage has a state value (`:171`, `:174-180`); Reduce Motion handled (`:167`). First haptic arrives ~750 ms after the tap.

**Top 3:** (1) Tap-to-skip on the stage. (2) Show why Pull is disabled and where to earn. (3) Haptic at pull time.

---

## Weekly wheel (PrizeWheelView.swift)

**Job:** spin once. **Taps:** 1.

**Spacing & alignment faults:** wheel 260 / frame 270 literals (`:172`, `:189`); slice label frame 66 (`:214`); pointer `offset(y: -8)` (`:225`).

**Dead ends & missing states:**
- 3.2 s animation, no skip (`:91-95`); Spin disabled meanwhile (`:53`).
- After the spin, "This week's spin is used." has no return time (`:56-58`).
- Wheel + result card + Spin + Odds may not fit one screen. [VU]
- No pinned Stop.

**Missing feedback & accessibility:**
- No haptic at tap; the wheel moves at once (visual OK). Haptic at landing only for capsule outcomes (`:101`); plain Terps outcomes get only the count-up (`HouseComponents.swift:248`).
- Wheel is `.ignore` with label and a value listing segments (`:190-192`); the result is spoken (`:103`); the highlight is a 5-pt stroke (`:207`): not colour alone.
- Reduce Motion: jump to result (`:88`, `:97`). Good.

**Top 3:** (1) Tap-to-skip. (2) Haptic on tap and landing for every outcome. (3) Next-spin text.

---

## Terp Slots (TerpSlotsView.swift)

**Job:** spin. **Taps:** 1 per spin (hold = repeat).

**What's on screen that doesn't serve the job:** nothing major. The page needs more than a screen (title, Stop, balance, machine, result line, bet, spin, odds), so Spin scrolls.

**Spacing & alignment faults:** reel gap 6, padding 10/6, row gap 8 (`:59`, `:183`, `:191`, `:215`, `:221`); reel cell heights 56/38 and glyphs 52/34 (`:237-241`); payline frame 64 (`:196`); spin control gap 2, `minHeight: 60` (`:285`, `:292`): a fifth button height (44 chip, 54 TButton, 56 hold, 60 spin).

**Inconsistent components:**
- **The spin control is not a `Button`:** `onTapGesture` + `onLongPressGesture` on a surface (`:296-301`). No pressed state and no touch-down feedback, on the screen's primary action. TButtons show `.pressed` (`Controls.swift:69`).
- Bet is a segmented control (`:63`); wager stakes are chips (`HouseWagerViews.swift:71`).

**Dead ends & missing states:**
- Hold-to-spin starts at a 0.45 s press (`:297`); a slow deliberate tap becomes auto-repeat that keeps spending while the finger is down (`:123-127`). By design, but a slow tap is a normal motion.
- Reels step every 60 ms (~16 Hz) while spinning (`:102-117`); Reduce Motion/VoiceOver skip (`:97`).
- Below-bet message exists (`:36-40`); no "how to earn".
- Stop is first in the scroll (`:27`), far from Spin.
- `replayPending` silently acknowledges every pending slots reveal (`:146-148`).

**Missing feedback & accessibility:** reel stops give sound + haptic each (`HouseComponents.swift:34-37`), the first at ~600 ms; **nothing at touch-down**. VO: button trait, action, disabled value (`:302-306`); the result is announced (`:135`). The result line keeps its height (`:263`). Win payline is a thicker stroke + text (`:195`, `:255`): not colour alone. Target 60.

**Top 3:** (1) Make it a real Button style with a pressed state and an immediate haptic. (2) Raise the hold threshold or show a "keep holding" indicator. (3) Pin Stop.

---

## Scratch-offs (ScratchOffView.swift)

**Job:** buy a card and scratch it. **Taps:** buy (1) + scratch or Reveal all (1).

**What's on screen that doesn't serve the job:** nothing major; "Cards to scratch" is relevant (`:60-74`).

**Spacing & alignment faults:** card side 300, cell 100, foil stroke 30 (`:121`, `:288`); button stack 10 (`:48`); winner ring `padding(6)` (`:246`), check `padding(8)` (`:251`).

**Inconsistent components:** the only game with a skip ("Reveal all", `:149`).

**Dead ends & missing states:**
- Buy disabled with no reason (`:55`).
- `DragGesture(minimumDistance: 0)` on a 300-pt card inside the page ScrollView (`:156-159`): vertical scratching may fight scrolling. [VU] "Reveal all" is the fallback.
- **`try? economy.markScratched(...)`** (`:90`) swallows the error: the result shows, and a persistence failure is invisible.
- Cards survive relaunch (`:40`).

**Missing feedback & accessibility:** per-cell sound + selection haptic (`HouseComponents.swift:46-49`); `.win` haptic on a win (`:92`); a loss has text only. Reduce Motion (`:174`, `:181`). VO cells have labels, value and a "Scratch" action (`:255-257`); the result is announced (`:93`). Winner = ring + check (`:243-252`) + "winning match" in the value: not colour alone. No haptic at purchase; the balance drops at once (`:81`), which is visible feedback.

**Top 3:** (1) Show why Buy is disabled. (2) Surface `markScratched` failure. (3) Haptic on buy.

---

## Odds sheet (HouseOdds.swift) and glyphs (HouseGlyphs.swift)

- Odds is a `tSheet` that carries its own Stop (`:20`): the only place in the group where a sheet re-provides Stop. Good.
- Spacing: stack 16 (`:19`) vs TScreen 18; `padding(.bottom, 24)` (`:25`).
- `.wagers` is reachable only from the root Odds sheet.
- Section titles have `.isHeader` (`:50`). Rows stack at AX.
- Glyphs are `accessibilityHidden` with callers naming the symbol (`HouseGlyphs.swift:64`, `ScratchOffView.swift:234`); shape identifies the symbol. No findings.

---

# Cross-cutting issues in this group

1. **Live cycle state and Stop are not global.** No strip in the shell (`ShellView.swift:12-31`). Lights, lobby, pre-round, countdown, roster, trophies and calibration have no Stop. House and result screens have a copy that scrolls away. Only the live stage has a fixed-position Stop, and it isn't scroll-safe. After a mid-cycle `quit()` the owner lands in a lobby with a heating device and no control.
2. **Primary action position.** Ready, Next round, Rematch/Done, bot-detail Start, Spin, Pull, Place wager, Show on lantern sit at the end of scrolls. Nothing in the group uses `safeAreaInset` (grep: no hits).
3. **Quit, Cancel, End round have no confirmation and hide a forfeit.** `store.quit()` call sites: `FaceoffMatchViews.swift:87`, `:193`, `:354`, `:482`, `:634`, and the cover binding at `FaceoffView.swift:16`. Countdown "Cancel" = quit.
4. **Silent state changes and failures.** Stake chip dropped on Ready; `try?` on double-or-nothing (`HouseWagerViews.swift:278`); `try?` on `markScratched` (`ScratchOffView.swift:90`); Parody toggle flips Bot photos (`FaceoffRosterSettingsView.swift:26`); Lights results shown away from the control.
5. **Haptics.** `TButton` is silent. Slot Spin, Wheel Spin, Pull, Buy, Place wager failure, every Lights button: nothing at touch-down. Reel/capsule/wheel haptics arrive 0.6-3 s later. Add haptic + pressed state in `TButtonStyle` once.
6. **Disabled-without-reason.** Live Start heat, Capsule Pull, Scratch Buy, Start sunset, Use as profile color. Slots and the wager card do it right (`TerpSlotsView.swift:36`, `HouseWagerViews.swift:88-90`).
7. **Disconnected/Demo.** Lights offers Retry + Use Demo (`LightsView.swift:86-92`); the lobby and pre-round show text only (`FaceoffView.swift:108-117`, `FaceoffMatchViews.swift:75-79`), and the pre-round is inside a cover with the tab bar hidden. House works with no device (`HouseView.swift:9`) and shows a "Demo wallet" badge (`:57-60`): good.
8. **Spacing tokens.** Off-scale literals counted in group C by script: gaps 1×1, 2×13, 3×1, 5×1, 6×12, 10×11, 14×4, 18×1; paddings 3×2, 6×3, 10×7, 14×3, 20×1. Plus TScreen 20/18/28. Same-role conflicts:
   - Screen margin: 20 (TScreen), 24 (countdown `:196`), 16 (roster sheet `:648`), 20 (TSheet).
   - Row padding: 16/10 (`FaceoffRow`, `HouseRow`), 14/10 (roster), 14/0 (roster settings).
   - Row gap: 12 (lobby, House) vs 10 (roster, roster settings, capsule/scratch buttons).
   - Button heights: 44, 48, 54, 56, 60.
   - Section gap: 18 (TScreen) vs 16 (odds sheet, TSheet).
   - Card padding is one value (16): good. `HouseRarityBadge` and `TBadge` repeat 10/6/5 as separate literals.
9. **Moment stacking.** Match result piles 10+ blocks before the exit buttons (`:527-636`).
10. **Reduce Motion** is handled well in House and the moments (wheel, slots, capsule, countdown, reveal, burst). Gaps: no skip for non-VoiceOver users on wheel/capsule; the 30 fps meter is data.
11. **Accessibility gaps:** no announcements in Faceoff; hex-string colour labels in Lights; fixed table columns in `BreakdownTable`; caption-size Links under 44 pt; non-scrolling live layout; 7×44 colour row over 318 pt. [VU] for the clipping extent.
12. **Cover environment.** The match cover inherits `tabBarClearance` and adds an empty bottom margin.
13. **Orphans:** none. Roster settings has two entries; credits live in Settings → About; calibration is also in onboarding (`Onboarding/OnboardingView.swift:399`). House is reachable from the 1v1 lobby and Home only, and hides entirely when off.

# Proposed ranked changes (impact vs effort)

| # | Change | Impact | Effort | Where |
|---|---|---|---|---|
| 1 | Global live-cycle strip with Stop in `ShellView` and in the match cover; delete the three ad-hoc Stop copies | Very high | M | `ShellView.swift`, `FaceoffComponents.swift:285`, `HouseComponents.swift:292` |
| 2 | Live round: ScrollView body + pinned bottom controls; Start via hold/arm; Quit/End round into a confirmed menu | Very high | M | `FaceoffMatchViews.swift:207-357` |
| 3 | Confirm or relabel every `quit()` site; Countdown Cancel returns to pre-round; warn "device still heating" | High | S | `FaceoffMatchViews.swift:87,193,354,482,634` |
| 4 | Pin the primary CTA on pre-round, round result, match result, bot detail via `safeAreaInset(.bottom)`; zero `tabBarClearance` in the cover | High | M | same file, `FaceoffRosterView.swift:121`, `FaceoffView.swift:16-20` |
| 5 | Haptic + pressed state in `TButtonStyle`; real Button style for Slot Spin | High | S | `Controls.swift:54-90`, `TerpSlotsView.swift:276-308` |
| 6 | Wager: place on Ready or warn; surface double-or-nothing and `markScratched` failures | High | S | `HouseWagerViews.swift:85,276-279`, `ScratchOffView.swift:90` |
| 7 | Inline disabled reasons (shared caption); Demo/Retry in lobby and pre-round | High | S | `FaceoffView.swift:108-117`, `FaceoffMatchViews.swift:75-79`, `CapsuleMachineView.swift:236`, `ScratchOffView.swift:55`, `LightsView.swift:156,222` |
| 8 | Lights: feedback beside the control; Looks first; Phases/Presets/Sunset one level down | Medium-high | M | `LightsView.swift:12-24` |
| 9 | House root: games first, stats/ledger/earned one level down; House-off and broke states get buttons | Medium | S | `HouseView.swift:19-30` |
| 10 | Spacing tokens {4,8,12,16,24,32} in the theme; one margin (16) and section gap (24) via `TScreen`; one `ListRow` replacing `FaceoffRow`/`HouseRow`/roster rows | Medium | M | `TerpyApp.swift:89-98`, `TCard.swift:7,13,78,100` |
| 11 | VoiceOver announcements for live phase changes and wager outcomes; colour names in Lights | Medium | S | `FaceoffMatchViews.swift`, `LightsView.swift:248` |
| 12 | Skip on wheel/capsule; next-available text on "Used" states | Low-medium | S | `PrizeWheelView.swift:91`, `CapsuleMachineView.swift:86`, `HouseView.swift:142,161` |
| 13 | Colour-slot row wrap; 44-pt link rows | Low | S | `LightsView.swift:235`, `BotPhotos.swift:99` |

Quick wins (S effort, high impact): 3, 5, 6, 7.
