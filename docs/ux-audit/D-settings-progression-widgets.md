# Terpy UX flow & feel audit — Group D (Settings tree, Advanced, Progression, Background, Widgets/Live Activities)

Read-only. Nothing in the repo was edited. Everything below is from code; anything that needs a running device is tagged **[VISUAL-UNVERIFIED]**.
Paths are relative to the repo root. "Depth" = pushes below the Settings root; taps from anywhere = depth + 1 (the tab tap).
Shared primitives the findings lean on (outside group D, read for context): `App/Components/Controls.swift`, `TCard.swift`, `TTabBar.swift`, `Haptics.swift`, `App/TerpyApp.swift` (TScreen), `App/Features/Shell/ShellView.swift`.

---

## Screen map — the Settings tree

```
Settings tab (SettingsView.swift:15)                1 tap · 10 sections · ~32 interactive controls + ~8 info rows
├─ Stats & history (StatsView)            :18  depth 1 → Session detail (StatsView.swift:155) depth 2          [other group]
├─ Care & maintenance (CareView)          :20  depth 1 → Warm Q-tip assist depth 2; sheets Add part / Log      [other group]
├─ Theme grid (5 tiles)                   :25  in place, no push
│   └─ "Appearance" card :26-54 → App icon (CollectionAppIconPicker) :45 depth 1
│                               → Collection (CollectionView)       :47 depth 1   (inside the Theme/Appearance card)
├─ Units & feel (inline, 5 controls)      :60-82
├─ Demo toggle (inline)                   :84-91
├─ Device card (inline)                   :93, :156-189
│   ├─ Device settings (DeviceSettingsView) :170 depth 1, only when claimed or Demo → 6 confirm dialogs (DeviceSettingsView.swift:80-86)
│   ├─ Reconnect / Forget this device (inline buttons)  :175 / :177
│   └─ Claim a device → onboarding takes over the whole app (model.startClaiming)  :184
├─ 1v1: Roster (FaceoffRosterSettingsView) :98 depth 1 → Rename sheet (depth 2); House toggle :102 inline
├─ App: Notifications :107 depth 1 · Data & privacy :109 depth 1 · Reset ramp learning (inline + confirm) :112
├─ Background & Lock Screen (inline section, BackgroundViews.swift:5-69) → ShareLink to log file
├─ Advanced toggle :134 (reveals rows in place)
│   ├─ Advanced console (AdvancedView) :137 depth 1
│   │   ├─ Path browser (AdvancedView.swift:18) depth 2 → Path detail depth 3
│   │   ├─ Diagnostics (AdvancedView.swift:20) depth 2 → Sensor check (DiagnosticsView.swift:22) depth 3
│   │   └─ Raw frame console (AdvancedView.swift:31; only after typing TERPY) depth 2
│   └─ Diagnostics (SettingsView.swift:139) depth 1 → Sensor check depth 2      ← same screen, second door
└─ About: About Terpy :147 depth 1 → Font licenses depth 2 · Bot photo credits depth 2 ; Show onboarding again (inline, :149)
```

Related screens NOT reachable from Settings:
- Quests, Sticker book, Level card, Daily streak → **1v1 tab only** (`FaceoffView.swift:86-87,148` via `ProgressionLobbyEntries`, `ProgressionCards.swift:202-224`). Taps: tab + 2.
- Lighting looks "Unlocked" row → Lights tab (`LightsView.swift:20`).
- Collection → **Settings only** (`SettingsView.swift:47`). Not linked from the 1v1 lobby, Quests, Sticker book or Lights. Locked items say "Earn the X sticker" (`CollectionSupport.swift:73-75`) with no link to that sticker.

Duplicate doors: Diagnostics ×2 (`SettingsView.swift:139`, `AdvancedView.swift:20`); Roster ×2 (`SettingsView.swift:98`, `FaceoffView.swift:161`); Firmware card ×2 with an identical sentence (`DeviceSettingsView.swift:209-213`, `CareView.swift:55-59`); Odometer in Device settings (`DeviceSettingsView.swift:172-184`) and Stats (header comment `StatsView.swift:4-6`); Stats also on Home Today (`HomeView.swift` TodayCard).
Orphans in group D: none; every screen is reachable.
Copy drift: `FaceoffRosterSettingsView.swift:4-6` and `DeviceSettingsView.swift:36` say "Settings → 1v1 → Roster" / "Settings → Device → Claim a device"; there is no "Settings → Device" screen (it is a card).

### Taps for common tasks
| Task | Taps (incl. tab) | Notes |
|---|---|---|
| Switch theme | 2 | tile grid is first after "Your data" (`SettingsView.swift:25`) |
| Change °F/°C | 2 + scroll | Units card is below the 5-tile grid; grid ≈ 3 rows × ~230 pt [VISUAL-UNVERIFIED] |
| Turn Demo on/off | 2 + scroll | below Units card |
| Reconnect Proxy | 2 + scroll | `SettingsView.swift:175`; the only place in this group |
| Set warn / never-exceed caps | 3 | `DeviceSettingsView.swift:96-103`; row hidden unless claimed or Demo |
| Lock Screen activity on/off | 2 + long scroll | section 8 of 10 (`SettingsView.swift:130`) |
| Back up now | 3 + share-sheet pick | `AppSettingsViews.swift:98` |
| Use an app icon | 3 (+ iOS alert) | |
| Use a collection item | 3 + scroll | one long page |
| Open Diagnostics | 3 (+1 first time: Advanced toggle) | `SettingsView.swift:134,139` |
| See Quests / Sticker book | 3 (1v1 tab → row) | not from Settings or Home |
| Stop a running cycle while in any group-D screen | **no control exists** | cross-cutting #1 |

---

## Settings root (App/Features/Settings/SettingsView.swift)
**Job:** change a preference, check/recover the device connection, find a feature that isn't a tab.
**Taps:** most preferences 2.

**What's on screen that doesn't serve the job**
- Dumping ground: 10 sections, ~32 controls. Content features live here: Stats (`:18`), Care (`:20`), Collection (`:47`), Roster (`:98`), House switch (`:102`). Header comment (`:3-4`) says "everything else is one level down" but Units, Demo, Device, Reset ramp, Background log, Advanced toggle, Version and Show onboarding are all inline.
- Theme picker is five live `TDial` previews (`ThemePicker.swift:60`) before any other preference.
- Collection and App icon rows sit inside the "Appearance" card (`:45-48`) between the match-icon toggle, a 3-line caption (`:41`) and an error line: one card, four jobs.
- Long captions under toggles: `:41` (3+ lines), `:75`, `:88`. "iOS shows an alert each time the icon changes" appears 3× (`SettingsView.swift:41`, `CollectionAppIconPicker.swift:47`, `CollectionSupport.swift:51`).
- Developer rows on the main page: "Cycles logged", "Export background log", "Widgets: Sharing data" (`BackgroundViews.swift:33-49`).
- Connection status + Reconnect (Device card `:156`) is 5th, below the theme grid, though it is the recovery path.

**Spacing & alignment faults**
- One sibling `VStack(spacing: 18)` (`App/TerpyApp.swift:89`) makes label→card gap = card→next-label gap = 18, so section labels float equidistant between cards. `CollectionView.swift:83` and `StickerBookView.swift:49` bind label+card in a 10-pt VStack; `RewardsResultSection.swift:77` uses 12. Same role, three values.
- Inside a card, `TCard` `spacing: 12` (`TCard.swift:13`) puts "Temperature" → control → "Haptics" → control all 12 apart (`SettingsView.swift:62-71`); a label sits as far from its control as from the previous one.
- Screen margin 20 (`TerpyApp.swift:96`), top 8 (`:97`), bottom 28 (`:98`), block gap 18 (`:89`): four off-scale literals in the scaffold. Card padding 16 on-scale (`TCard.swift:7`); sheet padding 20 (`TCard.swift:100`).
- Card-internal label fonts differ: "Appearance" `headline` (`:27-29`) vs "Temperature"/"Haptics" `body` (`:62-69`).

**Inconsistent components**
- Five hand-rolled "title … value" rows: `SettingsView.row` (min 44, `:191-199`), `SettingsValueRow` (min **40**, `SettingsRows.swift:64`), `BackgroundViews.row` (min 44, `body` value font, `:56-67`), `SensorCheckView.row` (no min, monospaced, `:95-106`), plus Device-settings fault rows.
- "Show onboarding again" and "Reset ramp learning" are 54-pt `TButton` pills (`:112,149`) inside cards of 44-pt link rows.

**Dead ends & missing states**
- **Forget this device has no confirmation** (`:177-179`). Real mode calls `dev.forgetDevice()` which disconnects and drops the claim (`DeviceStore.swift:228-234`). Battery LED sweep, a harmless action, gets a confirm (`DeviceSettingsView.swift:25,227`).
- **Show onboarding again** is immediate (`:149-151`): sets `hasOnboarded=false` (`AppModel.swift:203-207`), which swaps out the shell, so the Heat tab and its Stop vanish even if a cycle is running.
- Reduce motion / Reduce transparency bind only the in-app override (`:78-81`, `AppModel.swift:56-57`). With iOS Reduce Motion on, the toggle reads Off while motion is reduced (`TerpyApp.swift:44`). No caption says the two combine.
- Reconnect (`:175`) has no pending state (not disabled, no spinner); only the Status row text changes.
- `AlternateIcons.shared.lastError` renders as bare red text, no icon (`:49-53`).
- Disconnected / Demo for the Device card: handled (status, Reconnect, Claim CTA, Demo label `:156-189`).

**Missing feedback & accessibility**
- No haptic on any `TButton` (`Controls.swift:33-51`; `TButtonStyle` gives a visible pressed state only): Reconnect, Forget, Claim, Reset ramp, Show onboarding, every button in Data & privacy and Device settings. Haptics exist on toggles/segments/slider/tab bar (`Controls.swift:103,137,81`, `TTabBar.swift:61`) and Collection Use/Remove (`CollectionSupport.swift:96,117`). Theme tile tap has none (`ThemePicker.swift:23-28`).
- `TSegmented` has no group-label API (`Controls.swift:116-164`): "Temperature"/"Haptics" are separate Text elements, so VoiceOver reads "Celsius, selected, button" with no group name (`SettingsView.swift:62-71`, `AppSettingsViews.swift:102-104`).
- `SettingsLinkRow` does not hide its icon/chevron (`SettingsRows.swift:20-24,32-34`); `ProgressionCards.swift:230` and `CollectionAppIconPicker.swift:78` hide theirs. [VISUAL-UNVERIFIED: needs VoiceOver]
- State by colour: `SettingsNote` success vs danger differ only by colour (`SettingsRows.swift:85`).
- 44 pt: `SettingsValueRow` 40 (`SettingsRows.swift:64`). Every `TextField` uses `.padding(10)` around ~22 pt body text ≈ 42 pt: `AppSettingsViews.swift:160`, `DeviceSettingsView.swift:161`, `AdvancedView.swift:64,129,194,199`.
- `.clearsTabBar()` ✓ via TScreen (`TerpyApp.swift`, scaffold applies it).
- Live cycle state invisible: no group-D screen reads `phase`/`isRunning`, and `TTabBar` (`TTabBar.swift:31-119`) has no cycle indicator.

**Top 3 fixes**
1. Confirm Forget this device and Show onboarding again (or refuse restart while `phase.isRunning`).
2. Shrink the root to preferences: move Collection/Stats/Care/Roster to a hub; turn Units/Background into link rows; put Device (status + Reconnect) first.
3. One haptic in `TButtonStyle` press; add a group-label parameter to `TSegmented`.

---

## Settings → Device settings (DeviceSettingsView.swift)
**Job:** change a device-side setting (caps, battery, name, clock) or do a power/pairing action.
**Taps:** 3; the write result then sits off-screen.

**What's on screen that doesn't serve the job**
- Nine sections on one scroll: Heat safety, Lights & battery, Clock, Name, Odometer, Fault log, Firmware, Pairing & recovery, Power (`:94-229`). Odometer duplicates Stats; Firmware duplicates Care (`CareView.swift:55-59`); Fault log belongs with Care → Troubleshooting. "Heat safety" caps are app-side prefs (`settings.setCaps`), not device settings, and show with no device.
- Cap notes hard-code °F (`:99,103`: "Default 560 °F", "590 °F") while the sliders honour the unit.

**Spacing & alignment faults**
- `VStack(spacing: 12)` wrapper (`:93`) duplicates TCard's spacing; `.padding(10)` on the name field (`:161`); fault rows use `spacing: 4` / `.padding(.vertical, 4)` (`:193,203`) vs 2 or 6 for the same title+caption role elsewhere (`SettingsRows.swift:25`, `CollectionView.swift:212`).

**Inconsistent components**
- Faults use `TBadge` (`:197`); every other state uses `SettingsNote`. Full-width buttons here vs half-width pairs in Data & privacy.

**Dead ends & missing states**
- **Success/error message renders at the top of the ScrollView** (`:59-60`) while every action is far below (Sync `:146`, Name `:165`, Power `:226-228`). After "Save name to device" the confirmation is off-screen (`write`, `:261-274`).
- **Silent blank state:** if `settingsSession != nil`, not loading and `readDeviceSettings()` returns nil, nothing renders below the caps card: no error, retry or hint (`:64-76`, `:254-258`). Pull-to-refresh (`:79`) is the only retry and is undiscoverable.
- Disconnected: "Connect your Puffco…" + Status row (`:65-69`) but **no Reconnect button** (it is on the parent, `SettingsView.swift:175`). Cached `lastReadout` (`:256`) is not shown offline.
- Demo: "The demo device is starting…" with no indicator or timeout (`:66`).
- Writes (Stealth, Charge limit, Low-battery) flip only after read-back (`:118-137`, `:268`): no in-flight state, not disabled. The toggle haptic fires but the knob does not move for the BLE round trip; a failure snaps back with the error at the top. [VISUAL-UNVERIFIED for latency]
- No cycle gating: Stealth/clock/name writes and Sleep/Power off are offered mid-cycle; only the confirm text says "Any running cycle stops" (`:33-34`).

**Missing feedback & accessibility**
- TButtons: no haptic. Destructive actions are red + confirm ✓ (`:221,228`, dialog `:80-86`).
- Name field ≈42 pt (`:161`); label "Device name" is only a placeholder (`:156`).

**Top 3 fixes**
1. Show write results beside the control (or pinned toast) and an in-flight state on the written control.
2. Handle `readout == nil` (error card + Retry); add Reconnect to the disconnected card.
3. Split: keep caps/battery/clock/name; move Odometer → Stats, Faults/Firmware → Care, Pairing & Power → a "Danger zone" row one level down.

---

## Settings → Notifications (AppSettingsViews.swift:10-62)
**Job:** choose which alerts fire. **Taps:** 3 per toggle.
- Not serving the job: nothing material. "Heater stopped (safety) — Always on" (`:40`) is an info row styled like a toggle row.
- Spacing: only TScreen/TCard defaults ✓.
- States: denied → red note + "Open iOS Settings" ✓ (`:18-24`); not determined → "Allow notifications" ✓ (`:25-35`). Status loads once in `.task` (`:56`); no re-check after returning from iOS Settings [VISUAL-UNVERIFIED].
- Toggles stay enabled when denied (`:38-53`); they write prefs that cannot fire.
- "Needs Terpy connected" (`:47`) with no connection state shown.
- Feedback: TToggle haptic ✓; "Allow notifications" TButton no haptic.
**Top 3 fixes:** disable toggles when denied; re-check on foreground; (low) show connection state next to the battery toggles.

---

## Settings → Data & privacy (AppSettingsViews.swift:68-184)
**Job:** back up, restore, export, wipe. **Taps:** Back up 3 (+ share sheet), Restore 4+, Reset 3 + typing.

**What's on screen that doesn't serve the job**
- Intro paragraph card (`:91-94`) plus per-section notes; three identical-looking Export buttons (`:144-151`).

**Spacing & alignment faults**
- `.padding(10)` on the reset field (`:160`) ≈42 pt; two `HStack` button pairs with default spacing (`:106,136`).

**Inconsistent components**
- Segmented labels via `rawValue.capitalized` (`:104`); "Choose a backup file…" with ellipsis (`:118`) while sibling buttons have none.

**Dead ends & missing states**
- **Status / error / restart notes render at the top** (`:85-89`), but "Back up to folder" (`:109`), Restore/Cancel (`:137-138`) and Reset (`:162`) are mid/low page; results appear off-screen.
- `b.busy` disables only Restore and Reset (`:140,166`); "Back up now", "Choose folder", "Back up to folder" stay tappable; no spinner anywhere.
- Restore preview: nothing shows if `b.previews[restoreMode]` is nil (`:127`); no loading row.
- Demo note ✓ (`:101`). Offline: n/a ✓.
- **Layout at default size:** `HStack { Change folder | Back up to folder }` (`:106-111`) needs ≈ 172 + 197 pt against ≈ 321 pt of card content on a 393-pt phone; TButton shrinks to 0.8 then truncates (`Controls.swift:38-39`). `HStack { Cancel | Restore }` (`:136-139`) has no AX fallback. [VISUAL-UNVERIFIED]

**Missing feedback & accessibility**
- No haptic on Back up / Restore / Reset. Restore dialog marks Replace `.destructive` ✓ (`:175`). Auto-backup segmented has no group label.

**Top 3 fixes:** pinned result banner (or scroll-to-top on change) + `.disabled(b.busy)`; stack both button pairs full-width; visible "Working…" state tied to `b.busy`.

---

## Settings → About (AppSettingsViews.swift:189-219) and Font licenses (SettingsView.swift:217-235)
**Job:** read version/signing/legal. **Taps:** 3; licenses 4.
- Not serving the job: Version is repeated (`SettingsView.swift:146`, `AppSettingsViews.swift:197`); four disclaimer paragraphs in one card with only 12-pt separation (`:208-215`).
- Signing row (`:199`) has no urgency tone; the root's equivalent colours danger (`BackgroundViews.swift:62`). "Refresh in SideStore…" (`:200`) is advice with no action.
- `LicensesView` lives in `SettingsView.swift`, not the About file.
**Top 3 fixes:** drop Version from the root; give signing urgency an icon in both places; split disclaimers into separate cards or a disclosure.

---

## Settings → Advanced (AdvancedView.swift) + Path browser / Path detail / Raw console
**Job:** poke at protocol paths. **Taps:** 2 (toggle) + 1 per level; Path detail depth 3; Raw console needs typing TERPY.

**What's on screen that doesn't serve the job**
- Diagnostics appears here (`:20-21`) and at the root (`SettingsView.swift:139`).
- "Show advanced" reveals rows in place (`SettingsView.swift:134-141`) instead of being a single "Advanced" row; two advanced rows live at root level.

**Spacing & alignment faults**
- `.padding(10)` on four TextFields (`:64,129,194,199`) ≈42 pt; `spacing: 2` (`:68`).

**Inconsistent components**
- Path rows are hand-built NavigationLinks (`:67-76`) with no chevron, unlike `SettingsLinkRow` rows in the same file (`:18-21`).

**Dead ends & missing states**
- **Silent failure:** wrong word in the unlock alert leaves Unsafe writes off with no message (`:41-43`).
- Path search with no match renders an empty `TCard` (`:65-78`); no empty state.
- Path detail: Read/Write when disconnected is not pre-disabled; the error appears only after tapping (`:121,147-154`). Read button and Watch toggle share an `HStack` (`:111-114`) with no AX fallback.
- Locked raw console is a red note with no link back to the toggle (`:182-183`).
- Demo note ✓ (`:35`).

**Missing feedback & accessibility**
- "Write and read back" (`:130`) is a one-tap raw device write, no confirm (allowlist and floor exist; result shown below ✓ `:131`).
- Watch re-reads every 0.5 s (`:140-143`) while lines are `.textSelection(.enabled)` (`:118`): selection likely drops each tick [VISUAL-UNVERIFIED].

**Top 3 fixes:** keep the alert open with an inline "That isn't TERPY"; empty search state; remove the duplicate Diagnostics door.

---

## Settings → Diagnostics (DiagnosticsView.swift) → Sensor check (SensorCheckView.swift)
**Job:** capture a log or check the draw sensor. **Taps:** 3 (+1 first time); Sensor check 4.

**What's on screen that doesn't serve the job**
- Sensor check link sits above the content the screen is named for (`:20-23`); up to 30 + 80 log lines as text (`:47,58`).

**Spacing & alignment faults**
- No literals of its own. `SensorCheckView.row` has no min height (`:95-106`).

**Inconsistent components**
- Fifth "label … value" row implementation (monospaced).

**Dead ends & missing states**
- Empty ✓: "None yet." / "No frames yet. Connect a device or turn on Demo mode." (`:44-45,54-57`). Sensor check disconnected: icon + text ✓ (`:46-51`) but no Reconnect button.
- Refresh at 1 s (`DiagnosticsView.swift:61-66`) and 250 ms (`SensorCheckView.swift:82-87`) with no pause; rows are `.textSelection(.enabled)` (`:30`) so selection likely resets each tick [VISUAL-UNVERIFIED]. Newest-first list pushes down while reading.
- Export: error near the button ✓ (`:38-40`); success is the share sheet ✓.

**Missing feedback & accessibility**
- Log level is colour only (`:75`). `caption2` monospaced lines `.lineLimit(3)` (`:76`). Sensor value also in text ✓.

**Top 3 fixes:** Pause/Resume; "⚠" prefix for warning lines; Reconnect in the not-connected block.

---

## Background & Lock Screen section + Preheat confirmation overlay (App/Background/BackgroundViews.swift)
**Job (section):** keep the Lock Screen activity on; know signing/widget status. **Job (overlay):** confirm a Control/Shortcut preheat.

**What's on screen that doesn't serve the job**
- Section: Cycles logged (`:34`) and Export background log (`:35-49`) are developer items on the main page. Section is silently absent when `BackgroundServices.shared == nil` or in screenshot mode (`:10`).

**Spacing & alignment faults**
- Overlay `HStack(spacing: 10)` (`:115`) off-scale; card `.padding(24)` ✓ (`:130`), chips `spacing: 8` ✓ (`:106`).

**Inconsistent components**
- Own `row` (`:56-67`), value in `body` font vs `numeralsSmall` in siblings.

**Dead ends & missing states**
- Live Activities off: text says go to iOS Settings (`:28-30`), toggle stays enabled, **no "Open iOS Settings" button**, unlike Notifications (`AppSettingsViews.swift:21-23`).
- "App Group missing — widgets show placeholders" (`:33`) states the fault with no next step.
- **Overlay can hide under modals.** It is a root `.overlay` (`TerpyApp.swift:61`); the 1v1 round is a `fullScreenCover` (`FaceoffView.swift:16`) and `tSheet`s are sheets, which present above root overlays. A preheat request during a match or with a sheet open would sit underneath and silently expire after 120 s (`BackgroundServices.swift:279`). [VISUAL-UNVERIFIED]
- **Overlay Start is one tap** (`:117-119` → `confirmPreheat` `BackgroundServices.swift:394-400` → `startHeat()`), while in-app Start is a hold (`HeatComponents.swift:10,48`) and Device settings says "Heat starts only from a deliberate hold in Terpy or the device button. That isn't switchable." (`DeviceSettingsView.swift:104-105`).
- **Overlay ignores `heat.startBlockReason`** (cooldown, hot chamber, battery under minimum, device error; `HeatStore.swift:270`, `HeatControl.swift:16-35`). Start disables only on `phase.isRunning || selectsPending > 0` (`:120`). Any refusal is reported on the Heat tab (`startRefused`), after the overlay has already closed.
- After Start nothing in the app shows the cycle: `confirmPreheat` does not set `selectedTab`, and the tab bar has no cycle indicator.
- Disconnected branch has only "OK" (`:123-128`); no Reconnect.

**Missing feedback & accessibility**
- Overlay is not modal for VoiceOver (`.accessibilityAddTraits(.isModal)` appears only in `RankUpTakeover.swift:50`); tabs behind the scrim stay reachable. No focus move; scrim-tap cancel (`:93`) has no haptic. `.transition(.opacity)` (`:79`) has no animation driver (the only root `.animation` keys on `hasOnboarded`, `TerpyApp.swift:60`), so it probably pops in. [VISUAL-UNVERIFIED]
- Overlay text "…\(tempF)°F" ignores the Celsius setting (`:102`).
- No `ScrollView` (`:94-129`): chips + two full-width buttons in an `HStack` at AX sizes can exceed the screen or clip. [VISUAL-UNVERIFIED]
- Signing urgency colour-only (`:62`).

**Top 3 fixes**
1. Show `startBlockReason` in the overlay (disable Start with the reason) and use the same hold gesture, or document the exception.
2. Present above sheets/covers, switch to Heat on confirm.
3. `.isModal`, focus the card on appear, haptic on appear/Cancel.

---

## Collection (CollectionView.swift, CollectionSupport.swift)
**Job:** equip an owned cosmetic, see what's locked. **Taps:** 3 + scroll.

**What's on screen that doesn't serve the job**
- Six kinds on one scroll (`:22-24`), locked items listed inline with owned. Per-kind hint always visible (`:86-88`). 200-pt inline win-effect preview (`:105-113`).

**Spacing & alignment faults**
- `VStack(spacing: 10)` (`:83`), `Divider.padding(.bottom, 10)` (`:175`), row stacks 10/6/12 (`:177,212,183`), badge `HStack(spacing: 6)` (`:231`): 10 and 6 are off-scale; same-role gaps elsewhere are 12 and 8.
- Preview tile frames 64×56 holding 40/56/64-wide content (`:278,268-273`): ragged title column across kinds [VISUAL-UNVERIFIED].

**Inconsistent components**
- Own `CollectionItemRow` vs `SettingsLinkRow` vs app-icon `optionRow` (`CollectionAppIconPicker.swift:92-117`): icon columns 64 / 32 / 24. The same cosmetic can be applied from Collection, App icon picker and the Lights Unlocked row.

**Dead ends & missing states**
- `message` renders at the top (`:16-18`); Use buttons can be hundreds of points down.
- Lighting-look Use returns nil even when nothing reaches the device (not connected or heating): `selectLook` is fire-and-forget (`CollectionSupport.swift:98-102`). Row flips to "In use"; the owner is never told it only loaded into the Studio.
- Locked items give a source string, not a link (`CollectionSupport.swift:67-77`).
- Demo: card ✓ (`:19-21`, `:47-65`).
- "Remove" (`:243`) un-equips; the label reads like deletion (VO hint is correct, `:245`).
- Use/Remove re-sorts the equipped item to the top of its section (`:126-139`) with no animation, so the tapped row jumps. [VISUAL-UNVERIFIED]

**Missing feedback & accessibility**
- Haptic ✓ on Use/Remove (`CollectionSupport.swift:96,117`). Win-effect preview: no haptic; Reduce Motion behaviour depends on the theme burst (`Celebration.swift:45` documents fade only for spray) [VISUAL-UNVERIFIED]; inline 200-pt reveal changes layout instantly (`:108-112`).
- Row VO label is one sentence ✓ (`:206-209`); badges are icon + text ✓; AX layout ✓ (`:176-189`); actions 44 pt ✓.

**Top 3 fixes**
1. Message beside the tapped row; for looks say "Loaded in Lights Studio. Not shown on the device (not connected)".
2. Per-kind drill-down or segmented kind picker; "Locked (n)" disclosure.
3. Rename Remove → "Use default"; animate the reorder.

---

## Settings → App icon (CollectionAppIconPicker.swift)
**Job:** pick the home-screen icon. **Taps:** 3 + iOS alert tap.
- Not serving the job: explainer card (`:45-57`) repeats root and Collection copy.
- Spacing: `spacing: 12` ✓, `minHeight: 44` ✓ (`:116`); icon width 32 vs 24 in `SettingsLinkRow` (`:77,100`); `spacing: 2` (`:79,103`).
- Missing states: unsupported device shows an error (`:19-21`) while Use buttons for Terpy T/Sage/Purp stay enabled (`:28-33,112`); `message` at top (`:22-24`) vs mid-page Use.
- Feedback: no haptic on success (`CollectionSupport.swift:128-134`); the iOS alert is the visible response.
- A11y: current-row VO label includes "In use" (`:108`) and the badge repeats it (`:110`) [VISUAL-UNVERIFIED]. Locked rows ✓ (`:88-89`).
**Top 3 fixes:** disable Use when `!icons.isSupported`; drop duplicate explainer; haptic on success.

---

## Quests (QuestsView.swift)
**Job:** see this week's three quests + Daily streak. **Taps:** 3 (1v1 → Weekly quests); not from Settings or Home.
- Not serving the job: Daily streak card at the bottom (`:31-32`) duplicates the lobby card (`FaceoffView.swift:87`).
- Spacing: row `HStack(spacing: 10)` (`:67`); icon box 28 (`:71`) vs 24/32 elsewhere; `ViewThatFits` fallbacks ✓ (`:79-83`).
- Dead ends: empty card has no next action (`:40-50`); rows are non-interactive: no "Play a match" / "Open Care" for care quests (`:53-105`). Home already knows the next quest (`HomeView.swift:292`) but does not link here.
- Demo: no marker even though the store keeps a separate demo archive (`CollectionView.swift:45-46`; `QuestsView.swift:13`).
- A11y ✓: card is one VO element with progress/state/XP (`:85-87`); state = icon + badge text; bar decorative (`ProgressionSupport.swift:95`).
**Top 3 fixes:** link from Home "Next up" (`HomeView.swift:292`); Demo label; CTA in the empty state.

---

## Sticker book (StickerBookView.swift, StickerEmblem.swift)
**Job:** see what's earned and how to earn more. **Taps:** 3 (+1 detail sheet); only via 1v1 tab.
- Spacing: grid `spacing: 12` ✓; `.padding(10)` (`:104`); VStack 6/10/14 (`:91,49,137`): 10 and 14 off-scale. Min column 96 → 150 at AX (`:32`).
- Honest states ✓: earned / locked / hidden each have glyph + text (`:70-81,99`; `StickerEmblem.swift:127-134,187-195`).
- Dead ends: "Came with" cosmetics not linked to Collection (`:154-156`); no earned/next-up filter; Demo unlabeled (`:15-16`).
- Feedback: tap opens sheet, no haptic; sheet close 44 pt ✓ (`TCard.swift:85-95`). VO cell label includes how-to ✓ (`:82-86`).
- Emblems fixed at 64 pt (`:92`); names `lineLimit(2)` + `minimumScaleFactor(0.8)` (`:96-98`) [VISUAL-UNVERIFIED clip at AX].
**Top 3 fixes:** Collection cross-link; Demo label; promote Quests/Stickers/Collection into one "Progress" hub reachable from Home.

---

## Progression cards, results, and Lights "Unlocked" row (ProgressionCards.swift, RewardsResultSection.swift, CollectionLightingUnlocked.swift)
**Job:** after a match see XP/level/stickers; in Lights, load an unlocked look.
- RewardsContent ✓: honest, no "play more" copy (`RewardsResultSection.swift:1-6`). Level-up card is `TCard(sticker: true)`, rotated −1.5° on decorated themes (`:148`, `TCard.swift:17`) [VISUAL-UNVERIFIED legibility]. No haptic or motion in this view for level-up / new sticker (feedback may live in `MomentFeedback`, outside group D).
- Spacing: `spacing: 12` (`:77`), 8/12 (`:112,236`), `2` (`:238`).
- LevelCard/Streak AX layouts ✓ (`ProgressionCards.swift:62-64,77`); freeze icons hidden from VO ✓ (`:161`).
- **Unlocked looks:** tap runs `CollectionActions.use` and **discards the returned error text** (`CollectionLightingUnlocked.swift:59`); `.disabled(look == nil)` gives no reason (`:77`). Selected = 2-pt vs 1-pt stroke + text colour (`:64,67`), no check icon. Whole row hidden when nothing is unlocked (`:15`), no pointer to how to unlock. Item names `lineLimit(1)` (`:68`).
**Top 3 fixes:** surface `use()` message in Lights; checkmark badge on the selected look; empty-state link to Collection.

---

## Widgets and Live Activities (Extensions/TerpyWidgets/*, Extensions/Shared/*)

### Intents → tabs (`TerpyIntents.swift`)
| Intent | Surface | Opens app? | Tab | Starts heat? |
|---|---|---|---|---|
| `StopHeatIntent` (`:31-47`) | Live Activity button; Shortcut/Siri (`TerpyShortcuts.swift:8-10`) | no | none | no (stops) |
| `BoostHeatIntent` (`:50-67`) | Live Activity only (`isDiscoverable=false`) | no | none | no (boosts a running cycle) |
| `PuffcoBatteryIntent` (`:70-90`) | Shortcut | no | none | no |
| `PreheatInTerpyIntent` (`:94-115`) | Control Center control; Shortcut | yes | **none**; overlay on whichever tab was last open | no (overlay tap) |
| `StartFlavorIntent` (`:132-156`) | Shortcut | yes | none; pre-selects slot (`BackgroundServices.swift:383-392`), then overlay | no |
| `StartFaceoffIntent` (`:160-180`) | Shortcut | yes | `.faceoff` (`BackgroundServices.swift:376-379`) | no |

"No intent starts heat": **verified**. The only start path is the overlay's own button → `confirmPreheat` → `startHeat()` (`BackgroundViews.swift:117`, `BackgroundServices.swift:394-400`). No widget, activity or control sets `widgetURL`; `grep widgetURL|onOpenURL` over App/ and Extensions/ finds nothing, so tapping any widget or activity opens the app on the last tab, not Heat.

### Heat / Session Live Activity (`HeatLiveActivity.swift`)
**Job:** see the cycle and stop it from the Lock Screen / Island.
- **Stop is not the dominant control.** Stop and Boost are both `.borderedProminent`, both `maxWidth: .infinity`, same font (`:131-147,149`). Stop is first and red; Boost second in the theme accent. Equal weight and size, adjacent, and Boost is offered in `ready` and `active` (`:138`). Stop is offered in preheat/ready/active ✓ (`:129`).
- **Contrast (computed, white label on tint):** Stop `#FF5C5C` 3.03:1; Boost accent Glassware `#FF8A3D` 2.35, Kiln `#FF7D45` 2.54, Acid `#B6FF3B` **1.21**, Sage `#B9D3A0` 1.63, Purp `#C4A1FF` 2.12 (palettes `Themes.swift:61,108,165,218,273`; `WidgetStyle.ember` = theme accent, `TerpyWidgetsBundle.swift:25`). All under 4.5:1 for 15-pt semibold, assuming the system keeps a white label. [VISUAL-UNVERIFIED]
- **Target size:** no `.controlSize` or min height (`:131-147`); default bordered prominent is ≈34–36 pt [VISUAL-UNVERIFIED]. In the Island they exist only in the expanded bottom region (`:49-52`); compact and minimal have none, so Stop from a compact Island is long-press then tap.
- **Feedback:** `intentStopHeat` waits up to 8 s for a connection before acting (`BackgroundServices.swift:341-350`); Live Activity buttons surface no dialog, so there is no visible response until the next activity update. `intentBoost` returns "Boost sent." without consulting the boost block reason (`:352-359`; `d.boost()` is fire-and-forget), so the string can be wrong. [VISUAL-UNVERIFIED]
- **Honest states:** stale/disconnected line ✓ (`:96-99`), cooldown ✓ (`:150-151`), idle ✓. **Typo:** `"Idle ·\(…)"` is missing a space (`:153`).
- **Units:** temps hard-coded °F (`:27-28,109,153`); `ContentState` has no unit (`TerpyActivityAttributes.swift:17-31`), so °C owners see °F.
- **Spacing:** 12 literals, 3 on-scale: padding 14 (`:120`), spacing 14/10/5/3/2 (`:78-91,26,35,102`), HStack 10 (`:130`).
- **A11y:** ring, temperature, Stop/Boost labels ✓ (`:30-32,112-113,137,145-146,178-180`).
**Top 3 fixes:** full-width, `.controlSize(.large)` Stop with Boost smaller/secondary; fix label contrast (dark label on light tints); `.widgetURL` → Heat tab; add unit to `ContentState`.

### Faceoff Live Activity (`FaceoffLiveActivity.swift`)
- No buttons and no Stop even though a round heats the device. Stop exists only on the separate Heat/Session activity, which is present only if started while foregrounded or the Lock Screen toggle is on (`LiveActivityController.swift:50-53,124`; toggle default off via `defaults.bool`). With neither, a Lock Screen during a round has no Stop. [depends on settings]
- No intent starts heat ✓. "You" vs bot are labelled as well as coloured ✓ (`:19,26,44-50`).
- Spacing: `.padding(14)` (`:82`), `.padding(.leading/.trailing, 6)` (`:22,30`).

### Status widget (`StatusWidget.swift`)
- Families: small, medium, circular, rectangular (`:44`).
- **Stale state shown as live:** `statusText` ("Connected", "Heating · 512°F") and the green connected tint render with no staleness check on `updatedAt` (`:116-119,155,217`). If the app dies mid-cycle the last snapshot says "Heating" until the app next runs. Only the small family shows any age, as a baked string (`:127`, `.formatted(.relative…)`) that can read "Updated 2 min ago" for the whole 30-min refresh (`:27`); comment `:26` claims the refresh keeps it honest. Medium uses live `Text(date, style: .relative)` ✓ (`:145`).
- **Demo only marked on small** (`:127`); medium, circular, rectangular can present demo numbers as real.
- Empty state ✓ with next action (`:77,83-84`), and distinguishes "App Group missing".
- Units: `"\(s.peakF)°F · \(s.durationS)s"` (`:144`) — raw seconds (vs `M8Format.duration`), °F regardless of setting.
- Hard-coded `.white` (`:82,122,176`); no `widgetRenderingMode` handling for iOS 26 tinted/clear styles [VISUAL-UNVERIFIED]. Status colours `good/warn/low` fixed (`TerpyWidgetsBundle.swift:48-50`); state also in text ✓.
- Spacing: `spacing: 14` (`:135`), 6 ×5 (`:80,97,136,139,160`), `spacing: 1` (`:208`).

### Control (`PreheatControl.swift`)
- One control, "Preheat in Terpy" (`:11`), honest description (`:15`). **No Stop control** (`ControlWidgetButton(action: StopHeatIntent())` would give Control Center / Lock Screen Stop). Control wording ("Preheat") differs from the overlay ("Start heat?").

---

## Spacing literals in group D (regex over 19 files: `.padding(n)` and `spacing: n`; excludes frame/font sizes)
- 86 literals; **50 (58 %) off the 4·8·12·16·24·32 scale**.
- Off-scale `.padding`: `10` ×8 — `AppSettingsViews.swift:160`, `DeviceSettingsView.swift:161`, `AdvancedView.swift:64,129,194,199`, `CollectionView.swift:175`, `StickerBookView.swift:104`; `14` ×2 — `HeatLiveActivity.swift:120`, `FaceoffLiveActivity.swift:82`; `6` ×2 — `FaceoffLiveActivity.swift:22,30`.
- Off-scale stack `spacing:`: `2` ×12 (`SettingsRows.swift:25`, `AdvancedView.swift:68`, `ProgressionCards.swift:65`, `RewardsResultSection.swift:238`, `CollectionAppIconPicker.swift:79,103`, `HeatLiveActivity.swift:26,35,102`, `FaceoffLiveActivity.swift:18,25,33`); `6` ×12 (`CollectionView.swift:212,229,231`, `StickerBookView.swift:91`, `ProgressionCards.swift:62`, `CollectionLightingUnlocked.swift:61`, `StatusWidget.swift:80,97,136,139,160`, `HeatLiveActivity.swift:83`); `10` ×8 (`CollectionView.swift:83,177`, `QuestsView.swift:67`, `StickerBookView.swift:49`, `ProgressionCards.swift:63`, `BackgroundViews.swift:115`, `HeatLiveActivity.swift:78,130`); `14` ×3 (`StickerBookView.swift:137`, `StatusWidget.swift:135`, `HeatLiveActivity.swift:79`); `5` (`HeatLiveActivity.swift:91`); `3` (`:82`); `1` (`StatusWidget.swift:208`).
- Shared scaffold every screen inherits: margin 20, top 8, bottom 28, block gap 18 (`TerpyApp.swift:89,96-98`); `TCard` padding 16 default and `TCard(padding: 14)` on Home/Moments (`HomeView.swift:295,413,440`, `CycleRecapCard.swift:19`, `TrophyReveal.swift:73`); sheet padding 20 / spacing 16 (`TCard.swift:78,100`); TButton horizontal padding 22 (`Controls.swift:73`).
- **Same role, different values:** title+caption pair = 2 (SettingsRows, Advanced, Progression cards, Rewards, App icon) / 3 (Lock Screen) / 4 (faults `DeviceSettingsView.swift:193`) / 6 (Collection, Stickers). Section label→card = 18 (Settings via TScreen) / 12 (Rewards) / 10 (Collection, Stickers). Icon column = 24 (`SettingsRows.swift:23`) / 28 (Quests) / 32 (App icon) / 64×56 (Collection).
- On-scale and fine: `.padding(.horizontal/.vertical, 4)` (`CollectionLightingUnlocked.swift:41-42`, `StickerBookView.swift:54`, `DeviceSettingsView.swift:203`), 8 ×11, 12 ×10, 16 ×1, 24 ×1 (`BackgroundViews.swift:130`).

---

## Cross-cutting issues in this group
1. **No live cycle state or Stop anywhere in Settings.** No group-D screen reads `phase`/`isRunning` (only the preheat overlay does), and `TTabBar` has no cycle indicator. Writes that end a cycle (Sleep, Power off, Restore profiles) are offered mid-cycle with confirm text only; "Show onboarding again" replaces the shell with no cycle guard.
2. **Results land at the top of long scrolls** (`DeviceSettingsView.swift:59-60`, `AppSettingsViews.swift:85-89`, `CollectionView.swift:16-18`, `CollectionAppIconPicker.swift:22-24`) while the control is mid-page. `TButton` has no haptic anywhere.
3. **Settings is a dumping ground** (10 sections, ~32 controls; Collection/Stats/Care/Roster/House/background log inline) and Progression is split across three tabs with no cross-links (Quests/Stickers in 1v1, Collection in Settings, Unlocked looks in Lights).
4. **Destructive-action friction is inverted:** Battery LED sweep confirms; Forget this device, Show onboarding again and Write-and-read-back do not. The preheat overlay bypasses `startBlockReason` and the hold gesture the app elsewhere calls non-negotiable.
5. **Honest-state gaps:** stale widget "Heating/Connected"; Demo unlabeled on Quests, Stickers and three widget families; in-app Reduce motion ignores the iOS setting; unit preference ignored by widgets, Live Activity, preheat overlay and several notes.
6. **Colour-only state:** `SettingsNote` tones, log levels, signing urgency, selected lighting look.
7. **No spacing tokens:** 58 % of literals off-scale; five row implementations; the 20-pt margin and 18-pt block gap are themselves off-scale.
8. **Accessibility:** `TSegmented` unlabeled as a group; overlay not modal; multi-button `HStack`s with no AX fallback (`AppSettingsViews.swift:106,136`, `AdvancedView.swift:111`, `BackgroundViews.swift:115`); six TextFields ≈42 pt.

## Proposed ranked changes (impact vs effort)
| # | Change | Impact | Effort |
|---|---|---|---|
| 1 | Persistent cycle strip (phase, temp, **Stop**) above the tab bar on every tab; hidden when idle | very high | M |
| 2 | Preheat overlay: show `startBlockReason`, use the hold gesture, `.isModal`, switch to Heat on confirm, present above sheets/covers | very high | M |
| 3 | Confirm on Forget this device and Show onboarding again | high | S |
| 4 | Haptic in `TButtonStyle` press; `TSegmented` group label | high | S |
| 5 | Live Activity: Stop dominant (full-width, large), Boost secondary; fix label contrast; `.widgetURL` → Heat; unit in `ContentState` | high | S–M |
| 6 | Widget staleness: gate `statusText`/phase on `updatedAt`, Demo marker on all families, live relative age on small | high | S |
| 7 | Inline result placement + in-flight states (Device settings, Data & privacy, Collection, App icon) | high | M |
| 8 | Restructure Settings root: Device/connection first; link rows for Units/Background/Advanced; Collection/Stats/Care into a Progress hub | high | M–L |
| 9 | Device settings: handle `readout == nil`, add Reconnect, move odometer/firmware/faults to Stats/Care | medium | M |
| 10 | Spacing tokens 4·8·12·16·24·32 in `Theme`; replace the 50 off-scale literals; one title/caption pair (4), one label→card gap (12), margin 16 or 24 | medium | M |
| 11 | Remove duplicate doors (Diagnostics ×2, Firmware ×2); fold the five value rows into one 44-pt `SettingsValueRow` | medium | S |
| 12 | Stop control widget + Stop button on the Faceoff activity during a round | medium | S |
| 13 | Unlock-alert wrong-word feedback; empty Path-search state; `.disabled` for denied notifications / unsupported icons | low–medium | S |
| 14 | Fix `"Idle ·"` typo (`HeatLiveActivity.swift:153`); Device-settings cap notes follow the unit | low | S |
