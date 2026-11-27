# Terpy UX audit — Group A (shell, shared components, Onboarding, Home, Moments)

Scope read: App/TerpyApp.swift, Shell/ShellView.swift, Components/{TTabBar,TCard,Controls,TDial,ThemePicker,Celebration}.swift, Onboarding/OnboardingView.swift, Home/HomeView.swift, Moments/*.swift. To judge Home's primary action I also read the code it calls (HeatComponents.swift HeatActionArea/HoldToStartButton/StopBoostRow/toasts, DeviceStore start/stop/boost/selectProfile, HeatStore recap/haptics, FaceoffView/FaceoffMatchViews call sites of the Moments views, AppModel onboarding/demo). Nothing in the repo was edited. Static read only: anything that needs to be seen running is tagged [VISUAL-UNVERIFIED]. Paths relative to repo root `App/`.

Scale used for spacing review: 4 · 8 · 12 · 16 · 24 · 32 (0 allowed). "Off-scale" = any other literal in a padding/spacing/Spacer(minLength:).

---

## RootView / TScreen (TerpyApp.swift)
**Job:** resolve the theme, route to Onboarding or Shell, give every screen one scaffold (backdrop, scroll, header, margin).
**Taps:** none (scaffold).
**On screen that doesn't serve the job:** n/a.
**Spacing & alignment faults**
- Screen margin is 20 (TerpyApp.swift:96): off-scale. The same role uses other values: Onboarding StepLayout 24 (OnboardingView.swift:71,77), PreheatConfirm card 24, TSheet 20 (TCard.swift:100), Heat toast 16 (HeatComponents.swift:201), tab bar 14 (+6 inner) (TTabBar.swift:46,50). Four different left/right edges for "screen margin".
- Stack spacing 18 (TerpyApp.swift:89) and Onboarding 18 (OnboardingView.swift:70): off-scale; header `.padding(.bottom, 4)` (:92) is on-scale but stacks with the 18.
- Bottom padding 28 (:98) is off-scale and is added on top of the tab-bar clearance margin (ShellView.swift:25 = bar height + 16 via `.clearsTabBar()` :101): double gap (~28 + bar + 16) under the last card. [VISUAL-UNVERIFIED]
**Inconsistent components:** `TScreen` hides the nav bar by default (`showsNavBar = false`, :84, :103). Pushed screens must opt in with `showsNavBar: true` to get a way back. Group A pushes (Profiles, Care, Stats, House) all opt in (verified by grep), but nothing enforces it for a new screen.
**Dead ends & missing states**
- `.id(model.themeID)` on the whole shell (TerpyApp.swift:57) re-creates the entire view tree on every theme change: scroll offset, `@State` (open sheets, `showProfiles`, `editProfile`), and every NavigationStack path in the shell are discarded. Applies to the Theme picker in Settings (SettingsView.swift:25) and Onboarding (OnboardingView.swift:163): tapping a tile resets the scroll to the top, so the owner loses their place after every tile tap. Inferred from view identity; [VISUAL-UNVERIFIED].
- Home has no `title:` so no `.isHeader` element at the top for VoiceOver (HomeView.swift:15); the first text is the device name in `theme.type.title` with no header trait (HomeView.swift:194).
**Missing feedback & accessibility:** Reduce Motion is resolved correctly (system OR in-app override OR screenshot mode) and flows to `theme.motion` (TerpyApp.swift:44). `TScreen` bottom clearance exists and is applied (`.clearsTabBar()` :101) for every screen built on it.
**Top 3 fixes**
1. Stop re-identifying the tree on theme change (`.id(model.themeID)` :57); keep identity and let `Theme` environment drive redraw, or at least keep selection/scroll via `ScrollViewReader`/`scrollPosition`.
2. One screen margin token (recommend 16) used by TScreen, StepLayout, TSheet, toast, tab bar.
3. Drop the extra `.padding(.bottom, 28)` (:98); the tab-bar clearance already supplies the bottom space.

---

## ShellView (Shell/ShellView.swift)
**Job:** switch between the five tabs and keep the primary controls reachable.
**Taps:** 1 per tab switch (TTabBar).
**On screen that doesn't serve the job:** n/a.
**Spacing & alignment faults:** clearance = bar height + 16 (:25) is on-scale; initial guess 76 (:8) is a magic number replaced by measurement.
**Inconsistent components:** tab bar theme is separately capped at `.xxLarge` (:28) while screens use native Dynamic Type; the Home dial is capped at `.xLarge` (HomeView.swift:39): three different type ceilings in one view tree.
**Dead ends & missing states**
- **No live-cycle strip anywhere (checklist 5).** The only bottom inset is the tab bar (:26–30; grep for `safeAreaInset` finds only this one). While a cycle runs, Lights, 1v1 and Settings show no cycle state and no Stop. Stop calls exist only on Home/Heat (HeatComponents.swift:125,129), the match flow (FaceoffMatchViews.swift:336, FaceoffComponents.swift:293) and House (HouseComponents.swift:300). A cycle started from the device button while the owner is in Lights/Settings is invisible in-app.
- **Heat toasts are only installed on Home and Heat** (`.heatToasts(model)` HomeView.swift:104, HeatView.swift:127). On the other tabs the emergency "Stop didn't reach the device / Reconnecting — Stop is queued" toast (HeatStore.swift:366-380) has no visual. (VoiceOver users still get an announcement: HeatStore.swift:412.)
- `switch model.selectedTab` (:13-19) builds only the selected tab. Every tab switch destroys the other tabs' NavigationStack, scroll offset and `@State`. Example: push Profiles library from Home, tap Heat, tap Home: back at Home root. Any unsaved edit on a pushed editor (ProfileEditorView) is lost on a tab tap. [VISUAL-UNVERIFIED for scroll; follows from the `switch`.]
- A full-screen cover hides the tab bar and everything under it during a 1v1 match (FaceoffView.swift:16); Stop is provided inside the flow, which is fine, but the toast host is not.
**Missing feedback & accessibility:** tab selection has no badge/indicator for "cycle running" so state cannot be seen from any tab.
**Top 3 fixes**
1. Add a compact status strip as a second `safeAreaInset(edge: .bottom)` above the tab bar, shown only when `device.phase.isRunning`: phase · temp · time left · Stop (44 pt min), visible on every tab and in Demo.
2. Move `.heatToasts` up to ShellView so toasts show on every tab.
3. Keep tabs alive (ZStack with all five stacks, hidden/`allowsHitTesting(false)` when inactive, or `TabView` with a custom bar) so path/scroll/state survive.

---

## TTabBar (Components/TTabBar.swift)
**Job:** switch tabs, show where I am.
**Taps:** 1.
**On screen that doesn't serve the job:** n/a (five labelled items; icon+label).
**Spacing & alignment faults**
- Off-scale: `HStack(spacing: 2)` :41, `.padding(6)` :46, `.padding(.horizontal, 14)` :50, `VStack(spacing: 3)` :63.
- Bar edge inset 14 ≠ screen margin 20 (TerpyApp.swift:96): bar sticks out 6 pt each side vs cards. [VISUAL-UNVERIFIED]
**Inconsistent components:** selection cue differs per theme (pill / inset well / spray stroke, :89-103): intended; the shape cue is always present, so not colour-only. ✔
**Dead ends & missing states**
- Re-tapping the active tab is a silent no-op (`guard tab != selection else { return }` :59): no pop-to-root, no scroll-to-top, no haptic. From a pushed screen (tab bar stays visible, ShellView.swift:26) the owner cannot use the tab to get back.
**Missing feedback & accessibility**
- Haptic + animation on change ✔ (:60-61). Item min height 52 (:72), width ≈ 1/5 of bar ✔ ≥ 44.
- `.isTabBar` + `.isSelected` ✔ (:49,85). Tab bar text is capped at xxLarge (:52, ShellView.swift:28), so at AX sizes the labels stay small while icons are a fixed 19 pt (:65). [VISUAL-UNVERIFIED]
- No "cycle running" cue on the Heat tab (see ShellView).
**Top 3 fixes**
1. Re-tap on active tab → pop to root / scroll to top, with a `selection` haptic.
2. Add a running indicator (dot/glyph + a11y value "cycle running") on Home/Heat tab items.
3. Align bar horizontal inset to the screen-margin token.

---

## TCard / TScreenHeader / TSectionLabel / TSheet (Components/TCard.swift)
**Job:** shared container, title, section label, themed sheet.
**Taps:** n/a (TSheet close = 1).
**On screen that doesn't serve the job:** n/a.
**Spacing & alignment faults**
- Default card padding 16 (:7) but callers override to 14 in at least 6 places: HomeView.swift:295, 413, 440, CycleRecapCard.swift:19, TrophyReveal.swift:73 (14 is off-scale). Same role (compact card) = 14; regular card = 16: two paddings, one off-scale. TCard internal spacing 12 ✔ (:13) but Home/Recap cards then add their own HStack spacing 10 (HomeView.swift:441, CycleRecapCard.swift:20).
- `TSectionLabel` is inset `.padding(.horizontal, 4)` (:64) while `TScreenHeader` has none (:49) and cards start at the margin: three left edges (header at margin, section label at margin+4, card text at margin+16). [VISUAL-UNVERIFIED]
- `.padding(.top, theme.decorated ? 6 : 0)` (:46), `spacing: 4` header (:28): 6 is off-scale. TSheet `.padding(20)` (:100) off-scale.
**Inconsistent components:** `TSheet` is the themed sheet but Onboarding's calibrate sheet uses raw `.sheet` + NavigationStack (OnboardingView.swift:397-406) with a "Done" in the nav bar and no theme re-injection / presentation background: different sheet chrome. [VISUAL-UNVERIFIED]
**Dead ends & missing states**
- `TSheet` content is not scrollable (`sheetContent()` inside a plain VStack, :78-99) and the detents are `.medium`/`.large` (:103). Home's Profiles sheet (list of every slot + "Open profile library", HomeView.swift:348-401) is ~4×(52+12)+54 ≈ 310 pt of rows plus header; at the medium detent or any large Dynamic Type the last row/button can be clipped with no way to scroll. [VISUAL-UNVERIFIED]
**Missing feedback & accessibility:** close button 44×44 ✔ labelled ✔ (:88-95). Header trait ✔ (:83, :32, :65). Section labels uppercase via `.uppercased()` (:59): VoiceOver reads fine, but all-caps + tracking 1.2 at `caption` size is small at large sizes (tracks with Dynamic Type).
**Top 3 fixes**
1. Wrap sheet content in a `ScrollView` (or `ScrollView` only when content > detent) so nothing clips.
2. Replace 14/6/20 with the scale: card large 16 / compact 12; sheet margin = screen-margin token.
3. Remove the 4 pt inset on `TSectionLabel` or give the header the same inset.

---

## Controls (Components/Controls.swift): TButton, TToggle, TSlider, TSegmented, TBadge
**Job:** every tap target in the app.
**Taps:** 1.
**On screen that doesn't serve the job:** n/a.
**Spacing & alignment faults (off-scale):** TButton horizontal padding 22 (:73; chips 14); `.padding(.horizontal, 2)` segment label (:343); TBadge `.padding(.horizontal, 10)`/`.vertical, 6` (:416-417) and icon spacing 5 (:409); toggle knob `.padding(3)` (:127); `VStack spacing: 2` (:214). Inside one file the chip uses 14 and the primary 22: no relation to the 8-pt scale.
**Inconsistent components**
- Three press treatments: `TButtonStyle` (surface `.pressed`, glass scale 0.97, Purp sink :69-88), `.buttonStyle(.plain)` with no pressed state (tab items TTabBar.swift:83, StatusRail profile chip HomeView.swift:237, every NavigationLink card HomeView.swift:79,89,99, ThemePreviewTile ThemePicker.swift:97), and TToggle/TSegmented `.plain` buttons (:134, :356). A pressed state for the `.plain` ones is not defined in code. [VISUAL-UNVERIFIED how they render]
- Stop is `.destructive` while running (HeatComponents.swift:100) but `.secondary` in cooldown (:129): same control, different weight.
**Dead ends & missing states**
- Disabled state = opacity 0.45 only (:86); the *reason* is supplied only by some callers (Boost has one, HeatComponents.swift:107; Home preset chips and "Edit slot" don't).
**Missing feedback & accessibility**
- **No haptic in TButton/TButtonStyle** (no `Haptics` reference between :33-90). 166 `TButton(` call sites vs 26 `Haptics.*` call sites in the whole app (grep): Retry now, Use Demo mode, Dismiss, Get started, Continue, Finish, preset chips, See roster, Continue (rank up) are all visual-only taps. Start/Stop/Boost get haptics from HeatStore (`willStart`/`willStop`/`boostSent`), the rest don't.
- Chip selection (`TButton(kind:.chip)` HomeView.swift:57) changes state with no haptic, and `selectProfile` is silently ignored when running or disconnected (DeviceStore.swift:763-768) while the chip still looks tappable.
- `TSlider`: `DragGesture(minimumDistance: 0)` (:274) inside a ScrollView: a touch-down anywhere on the 44 pt row immediately sets the value (tap-jump), and a vertical scroll that starts on a slider is captured. Haptic per step ✔ (:280). VoiceOver adjustable ✔ (:303-309) but no announcement of the snapped value. [VISUAL-UNVERIFIED for scroll conflict]
- `TSegmented`: HStack of N segments (:331) never switches to a vertical layout at AX sizes (unlike TSlider header :214, TButton :38). Labels can be user profile names (HeatView.swift:86-89); with `minimumScaleFactor(0.75)`, `lineLimit(3)` at AX, narrow segments will clip. [VISUAL-UNVERIFIED]
- `TBadge` `lineLimit(1)` with no scale/wrap (:413): Home puts `dev.link.label` in it (HomeView.swift:203); long link states will truncate at large sizes, hiding the state text.
- Targets: TButton min 54 (:74), chip 44 (:74), toggle row 44 (:131), slider 44 (:271,285), segment 44 (:346) ✔. Toggle ✓/✕ glyph + position = not colour-only ✔.
**Top 3 fixes**
1. Put a `selection` haptic (and a Reduce-Motion-safe press state) in `TButtonStyle` on press-down; give `.plain` cards a shared `TPressableStyle`.
2. Make disabled buttons carry a visible reason (TButton `disabledReason:` param rendering the caption) and stop leaving chips tappable-but-inert.
3. TSegmented: switch to a vertical/Menu layout at AX sizes or when labels don't fit; TSlider: use `highPriorityGesture`-free drag with `minimumDistance ~4` so scroll still works.

---

## TDial (Components/TDial.swift)
**Job:** read heater temp/phase/time at a glance; adjust the target.
**Taps:** read = 0. Adjust target (sighted) = **no touch path**. Edit profile = long-press 0.45 s (:37).
**On screen that doesn't serve the job:** four concentric/inline layers (thick temp ring, thin cycle ring, Ready dot, boost counter) plus per-theme ambient layers. Boost count `bolt` icon + number (:301) has no label for sighted users.
**Spacing & alignment faults:** off-scale internal literals `spacing: 2` (:277,282), `spacing: 10` (:299), `.padding(.top, 6)` (:309), gauge `spacing: 6` (:481,498), `.padding(ringWidth + 14)` (:150). They are internal geometry, low priority. Ring geometry constants duplicated in ReadyBloom (:26-27 "must match TDial"): drift risk.
**Inconsistent components:** `TGauge` ring/bar (:464+) is a second gauge language beside the dial (used by HeatView.swift:31).
**Dead ends & missing states**
- `onAdjust` is only reachable from the VoiceOver adjustable action (:45-53); there is no drag/tap/stepper on the dial. Home still wires `onAdjust` (HomeView.swift:30). So sighted owners cannot change the target on the dial; the hint says "Swipe up or down to change the target" (:83) whenever `onAdjust != nil`.
- `setActiveProfileTemp` guards on `canEditProfiles` = **Demo source and not running** (DeviceStore.swift:192, 785-786). On a real device, or during a cycle, the VoiceOver swipe is a silent no-op while the hint promises a change. Violates "no control changes state silently" and "honest states".
- Long-press to edit the profile is undiscoverable: no on-screen hint, no pressing feedback during the 0.45 s (no `onPressingChanged`), haptic only on completion (:38). The same action also exists as the "Edit profile" a11y action ✔ (:54) but not as a visible control.
- Disconnected: heater shows "--" ✔ (:283) but Home passes `phase: .idle` (HomeView.swift:21) so the label reads "IDLE" (DialPhase.swift:10), implying the device is idle rather than unknown. Target still shows a number (HomeView.swift:20).
**Missing feedback & accessibility**
- One adjustable element with full value string ✔ (:41-56, :67-78). Ring/state not by colour alone: phase label text + timer ✔; cooldown vs active ring colour is secondary to the label ✔.
- Reduce Motion: ring animation → 0.2 s ease (Theme.swift:176), head pulse and ambient layers gated ✔ (:30,:222).
- Dynamic Type capped at xLarge (:35), so the temperature/time text inside the dial never reaches AX sizes; VoiceOver value covers it. Acceptable but flag.
**Top 3 fixes**
1. Give the dial a visible adjust path (− / + stepper under the dial, 44 pt, 5 °F step, disabled with reason when not editable), or hide `onAdjust` + the "Swipe up or down" hint when `!canEditProfiles`.
2. Show the long-press affordance ("Hold dial to edit" caption or a pencil button) and a pressing-state ring so there is feedback < 100 ms.
3. When `!deviceAvailable` show phase "Offline" (not "Idle") on the dial.

---

## ThemePicker (Components/ThemePicker.swift)
**Job:** pick a theme (onboarding step + Settings).
**Taps:** 1 per tile (+ Continue in onboarding).
**On screen that doesn't serve the job:** each tile renders a full live `TDial` scaled 290→96 (:60-66) just to preview; fine for the job, heavy for 5 tiles (perf, not UX).
**Spacing & alignment faults:** grid spacing 12 ✔ (:19), tile padding 12 ✔ (:82), VStack spacing 8 ✔ (:59): this file is on-scale.
**Inconsistent components:** the selected ring is 3 pt in the *current* theme's accentText (:90-91) while other selected controls use fill/glow; fine and documented.
**Dead ends & missing states:** none; tile is a single button; no way to preview without applying (applies immediately → crossfade of the whole app, see RootView `.id`).
**Missing feedback & accessibility**
- No haptic on tile tap (:23-27) although it triggers a full-app change. The change *is* the visual feedback, but see RootView: scroll resets after each tap.
- Combined a11y label + `.isSelected` ✔ (:98-100). "Selected" badge has icon + text ✔. At AX sizes switches to 1 column ✔ (:13). Tile heights uniform via Grid ✔ (:18).
- Tile height is open-ended: `Spacer(minLength: 0)` + fixed 96 dial + 2-line title; at AX one column is fine. [VISUAL-UNVERIFIED]
**Top 3 fixes**
1. Add `Haptics.selection()` on tile tap.
2. Fix the scroll/identity reset (see RootView #1).
3. Commit button semantics: apply on tile tap is fine; show "Applied" status line for VoiceOver (announce `"<Theme> theme applied"`).

---

## Celebration (Components/Celebration.swift)
**Job:** decorative win burst; must never block the primary action.
**Taps:** none (decorative).
**On screen that doesn't serve the job:** by design; plays 1.4 s (round) / 2.2 s (match) (:11-14).
**Spacing & alignment faults:** n/a (canvas drawing). Frame sizes are set by callers (180/240/340, ScoreReveal.swift:50, FaceoffMatchViews.swift:557, RankUpTakeover.swift:23).
**Inconsistent components:** `CelebrationBurst` is the only burst; `WinEffectBurst` replaces it when equipped (:30-32).
**Dead ends & missing states:** none.
**Missing feedback & accessibility**
- `allowsHitTesting(false)` ✔ and `accessibilityHidden(true)` ✔ (:37-38, :58-59): cannot hide Stop or take a touch.
- Reduce Motion ✔: still frame at progress 0.45 fading in/out (:107-113, :124-129). The still frame still shows scattered particles, which is acceptable.
- Particle work: `TimelineView(.animation(minimumInterval: 1/60))` (:115) with per-particle `.shadow` filters (:212, :274, :286), up to 61 particles in `.match` embers (34×1.8): battery/thermal only; not a UX fault.
- No haptic/sound here; callers use MomentFeedback ✔.
**Top 3 fixes**
1. None blocking. Optionally cap the burst frame to the card it decorates, not the screen.
2. In RM mode, remove particles from the still frame (a soft glow) to avoid a "frozen confetti" look. [VISUAL-UNVERIFIED]
3. Share one `importance`→frame mapping instead of per-caller magic heights (180/240/340).

---

## OnboardingView (Features/Onboarding/OnboardingView.swift)
**Job:** get from first launch to a connected (or demo) Home.
**Taps:** Demo path: Welcome → "Try Demo mode" = **1**. Real path: Get started → Continue (theme) → Continue (bluetooth) → tap device row → name/Finish = **5** + the iOS Bluetooth prompt.
**On screen that doesn't serve the job:** Welcome bullet list repeats the tab names (:101-103); ConnectStep bundles 4 jobs (status, device info, name, optional calibration, :326-374), calibration is an optional detour on the critical path.
**Spacing & alignment faults (file:line)**
- Margin 24 (:71,77) vs app margin 20 (TerpyApp.swift:96).
- Off-scale: stack spacing 18 (:70), 6 (:45), 10 (:245), 14 (:286), 3 (:426), `Spacer(minLength: 40)` (:92,183), `.padding(.vertical, 20)` (:190), `.padding(.vertical, 24)` (:95) is on-scale.
- Actions block: `.padding(.top,12) .padding(.bottom,12)` (:78-79) vs content 8 top (:72): 8/12 mix. [VISUAL-UNVERIFIED]
- `Spacer(minLength:)` (:92,183) inside a ScrollView's VStack does not expand; the intended vertical centring of Welcome/Bluetooth content won't happen on tall phones, content hugs the top. [VISUAL-UNVERIFIED]
**Inconsistent components**
- ScanStep makes "Use Demo mode" the **primary** (filled) button (:273) while the real job (tap your Puffco row) is a card list above it. Welcome/Bluetooth use primary for the real path and secondary for Demo (:107-113, :203-210). Same action, opposite weight.
- The top-bar back chevron (:32-34) goes to the previous step with no side effects, but the "Back to scan" button in ConnectStep calls `dev.forgetDevice()` first (:383-386): chevron-back from Connect leaves a claimed device and a live connection attempt behind.
**Dead ends & missing states**
- **Re-entering from Settings has no way out.** `startClaiming()` sets `hasOnboarded = false` (AppModel.swift:198-201). Onboarding has no Cancel/Close; the only exits are claim a device or Demo, and Demo calls `setDemoMode(true)` (AppModel.swift:184) (ConnectStep's version also `forgetDevice()`s, :388-391). An owner who just wanted to look and leave is pushed into Demo and/or loses the claimed device.
- ScanStep error state (`bt.bluetooth.problem`) is text only (:238-243): no Retry, no "Open Settings", no Demo CTA inside the card. Empty state is a caption (:266-270) with no timeout help ("Not seeing it? Hold the button…"); the spinner scans forever (:245-250).
- Name field: `.submitLabel(.done)` (:363) but no `.onSubmit`/`scrollDismissesKeyboard` anywhere in the file; the keyboard stays up and can cover the pinned Finish button. [VISUAL-UNVERIFIED]
- Connect failure state ✔ (icon + text + Retry/Back/Demo, :330-333, :381-391); connecting ✔ spinner.
**Missing feedback & accessibility**
- Step dots have a combined label "Step n of m" ✔ (:52-53); Back is 44×44 ✔ and hidden+disabled on first step ✔ (:41-42). Dot indicator is not colour-only (selected is wider) ✔.
- No haptic on Get started / Continue / Finish / Back (TButton gap). Device claim has `Haptics.tick` ✔ (:261).
- Scan row `accessibilityElement(.combine)` + hint ✔ (:264,308); SignalBars give "Signal n of 4, x dBm" ✔ (:437-439).
- ScanStep shows sample devices in screenshot mode only ✔ (:252).
**Top 3 fixes**
1. Add a Cancel/"Back to app" exit when `hasOnboarded` was true before; never flip Demo on a user's behalf from that path.
2. ScanStep: Retry + "Open Settings" in the problem card; after ~15 s show "Not seeing it?" help; make the Demo button secondary.
3. Make the chevron-back from Connect do the same cleanup as "Back to scan"; dismiss keyboard on Done.

---

## HomeView (Features/Home/HomeView.swift) incl. StatusRail, BatteryPill, TodayCard, ProfilePicker, ProfilesEntryCard, CareDueRow
**Job:** see the device state and start/stop/boost a cycle; switch preset.
**Taps:** Start = hold ≥ ~0.7 s on the button (HeatComponents.swift:8, :47-56). Stop = 1 tap. Boost = 1 tap. Switch preset = 1 tap on a chip (idle + connected only) or 2 via the rail chip → sheet row. Edit slot = long-press the dial (hidden).
**On screen that doesn't serve the job**
- Three duplicate paths to the same thing (profile): rail profile chip + sheet (:214-239, :348-401), Quick presets chip row (:52-72), Profiles card (:74-80). Heat tab adds a fourth (HeatView.swift:85-89).
- Below the fold: Profiles card, Care row, Today card, House row (:74-101): reference/navigation content competing with the control surface; fine as "one level down" entries but they are 4 full-width cards.
**Spacing & alignment faults (file:line)**
- Off-scale: `.padding(.vertical, 6)` dial (:41), HStack `spacing: 10` chips (:55), rail `spacing: 10/6` (:188-191), `.padding(.horizontal, 14)` chip (:233), card `padding: 14` ×3 (:295, :413, :440), `spacing: 10` ×3 (:136, :328, :441), `spacing: 6` (:254), `spacing: 2` (:327,:366,:446), chips scroller `.padding(.horizontal, 2)` + `.padding(.trailing, 8)` (:63-64: uneven 2/8 inset), `.padding(.vertical, 8)` (:62) ok.
- Same role, different values: card padding 14 on Today/Profiles/Care/Recap vs TCard default 16 on error/disconnected cards (:126, :134); row HStack spacing 10 vs 12 (TCard).
- BatteryPill `minHeight: 40` (:264) vs profile chip 44 (:234): adjacent controls with different heights in the same rail; pill is not tappable so 40 is not a target fault, but the rail's baseline wobbles. [VISUAL-UNVERIFIED]
**Inconsistent components**
- Chevron: Today card and Profiles card draw an un-hidden chevron inside a combined element (:301-303, :417); CareDueRow hides it (:451-452).
- Rail profile chip is a custom button (:214-237) vs `TButton(kind:.chip)` used for the same profile concept in Quick presets (:57).
- `ProfilePicker` disables rows when running/disconnected (:390); the Quick-presets chips (:56-60) do not.
**Dead ends & missing states**
- **Primary action is scroll content, not pinned** (checklist 1). Start/Stop/Boost are inside TScreen's ScrollView at roughly 3rd position (rail → dial 280 → actions) (:16-43). At default size they land around mid-screen (estimate: rail ≈ 130 + dial 292 + 3×18 spacing ≈ 480 pt below the status bar; [VISUAL-UNVERIFIED]); at AX sizes the rail stacks vertically (:187-190) and the dial is still 280+, so Stop can fall below the fold with no sticky copy.
- `actionError` card is inserted **above** the action area (:125-132), pushing Start/Stop down by a full card height at the worst time (a failed Stop).
- Recap card sits *below* the action area ✔ (:45-50) so Start/Stop never moves when it appears, but it self-dismisses after 8 s (HeatStore.swift:114,339) and when it leaves, the Quick presets/cards below jump up with only `.animation(theme.spring…)` (:103): possible mis-tap. [VISUAL-UNVERIFIED]
- Disconnected states: device-source card has spinner, label, detail, Retry (primary), Demo (:135-148) ✔; no-device card says "Claim your Puffco in Settings → Device" (:161) as prose only: the next action is not a button (could set `model.selectedTab = .settings`). `.keyMissing` hides Retry (:145) and offers only Demo.
- Demo: only signal is a small "Demo" badge in the rail (:206); no "Exit Demo" on Home (only Settings toggle, SettingsView.swift:86). Demo card appears only when `link.detail != nil` (:153).
- Quick presets: while running, chips stay enabled and a caption says to stop first (:67-71); tapping is silently ignored (DeviceStore.swift:765). While disconnected, chips are tappable and silently ignored (DeviceStore.swift:767).
- `dev.profiles` empty: no empty state (:56).
**Missing feedback & accessibility**
- Start: hold fill starts on touch-down (HeatComponents.swift:58-63, visual < 100 ms ✔); quick tap → hint text + selection haptic ✔ (:24-29); completion → `willStart` impact ✔. No haptic at hold begin. Reason shown when blocked ✔ (:72-76).
- Stop: haptic + `pendingIntent` immediately (HeatStore.swift:366-372) ✔, but the pending spinner exists only on the Heat tab (HeatView.swift:38); on Home there is no in-flight state, and repeated taps are silently ignored (`!stopInFlight`, DeviceStore.swift:677).
- Boost: haptic only after the BLE write returns (`await session.boost` then `boostSent` → haptic, DeviceStore.swift:716-727): no feedback inside 100 ms except the button press visual; no in-flight/disabled state → double-tap boosts twice. [VISUAL-UNVERIFIED timing]
- Heat toast overlays the top of the screen over the rail/dial (:104; HeatComponents.swift:198-206) with a 44×44 dismiss ✔ and a VoiceOver announcement ✔ (HeatStore.swift:412).
- Targets: chips 44 ✔, rail chip 44 ✔, stop/start 54 ✔, dial hit area 280 ✔, Retry/Demo 54 ✔. Under 44 pt tappable: none found in this file.
- VoiceOver: dial adjustable ✔ (but see TDial: lies on a real device), profile chip label ✔ (:238), cards combined with hints ✔ (:322, :424, :456). Battery "charging" ✔ (:267). Low battery is conveyed by red icon colour at < 20 % (:257) while the glyph changes at 30/60 %: the < 20 % threshold itself is colour-only (number is still shown).
- Reduce Motion: recap transition → opacity ✔ (:48-49); ReadyBloom RM variant ✔.
**Top 3 fixes**
1. Pin the primary action: sticky action bar (Start/Stop/Boost) above the tab bar on Home (and the same component as the live strip on other tabs); move `actionError` below it or into a toast.
2. Remove one profile path (drop Quick presets or the rail chip); disable chips with a visible reason when running/disconnected; add "Go to Settings" button in the no-device card.
3. Add in-flight state + immediate haptic for Boost/Stop on Home; add Exit-Demo affordance next to the Demo badge.

---

## CycleRecapCard (Moments/CycleRecapCard.swift)
**Job:** tell me how the cycle went, then get out of the way.
**Taps:** 0 to read; 1 to dismiss (card, or ✕ 44×44 :30-38).
**On screen that doesn't serve the job:** stats ok (4 numbers); "new best" line optional.
**Spacing & alignment faults:** `padding: 14` (:19), `spacing: 10` (:20), `spacing: 2` (:68): off-scale; compact-card 14 vs 16.
**Inconsistent components:** a second dismissal model: entire card tappable (:57-58) plus an inner ✕, whereas Heat toasts dismiss via ✕ only.
**Dead ends & missing states:** auto-dismisses at 8 s (HeatStore.swift:114): no way to re-open it from Home; the data persists under Heat → Recent cycles ✔ (HeatView.swift:111-118). No "View in history" link on the card.
**Missing feedback & accessibility**
- Combined element with custom label ✔ (:59-60) and a named "Dismiss" action ✔ (:62), hint says it dismisses itself ✔. 8 s is short for VoiceOver users reading a 5-fact summary; no pause while VoiceOver is focused on it.
- Spoken temp string: `replacingOccurrences("°","degrees ")` (:106) yields "degrees  F"/"degrees C" with a double space/odd phrasing. [VISUAL-UNVERIFIED how VO reads it]
- Stat row at non-AX: up to 4 equal columns with `minimumScaleFactor(0.6)` (:46-47, :73); at xxxLarge "At temperature" wraps to 2-3 lines; AX switches to a VStack ✔ (:41-44).
**Top 3 fixes**
1. Pause the 8 s timer while VoiceOver is running / while the card has a11y focus.
2. Add a "View cycle" link to the recent cycle row.
3. Use the compact-card token (12) and the card-spacing token.

---

## ReadyBloom (Moments/ReadyBloom.swift)
**Job:** celebrate "Ready" on the dial ring without blocking it.
**Taps:** none.
**On screen that doesn't serve the job:** decorative only (ring flash + head pulse), plus a toast and haptic already signal Ready (HeatStore.swift:412, 429-430).
**Spacing & alignment faults:** hard-coded `ringInset 15`, `ringWidth 18` (:26-27) must equal TDial's (TDial.swift:182,22): off-scale-agnostic but a drift hazard.
**Inconsistent components:** overlay is applied only on Home (HomeView.swift:34-38), not on any other dial usage.
**Dead ends & missing states:** replays only if the moment is < 2 s old (:66) ✔ (doesn't replay on return to Home).
**Missing feedback & accessibility:** `allowsHitTesting(false)` ✔, `accessibilityHidden` ✔ (:59-60); Reduce Motion = brightness fade ✔ (:67-72). Ready is conveyed non-visually by haptic + announcement ✔. If the owner is on Lights/Settings at Ready, the bloom is lost and only the toast-less announcement/haptic remains (toasts are Home/Heat-only, see ShellView).
**Top 3 fixes**
1. Cover Ready from every tab via the live strip (flash the strip's phase label).
2. Share ring constants with TDial (single source) so the overlay can't drift.
3. No motion change needed; keep Reduce Motion variant.

---

## ScoreReveal (Moments/ScoreReveal.swift) — 1v1 round result
**Job:** show who won the round, with the five component scores.
**Taps:** 0 (3 s auto) or 1 anywhere to skip (:54-55, :217-221).
**On screen that doesn't serve the job:** count-up + six staged ticks for a 3 s reveal; fine as a game moment, skippable.
**Spacing & alignment faults:** `spacing: 3` (:118), `spacing: 2` (:79,:133), stamp `.padding(.horizontal, 14)` (:164), `spacing: 8` ✔, `.frame(height: 14)` bar track.
**Inconsistent components:** two bar styles per component (8 pt for you, 4 pt for the bot, :138,:143) with no legend; the header names "You"/opponent but the bars are not labelled.
**Dead ends & missing states**
- The player-vs-bot distinction in the bars is colour (accent vs accent2) + thickness only (:136,:141). Numbers per component show only *your* value (`c.mine`, :125); the bot's per-component values are never in text.
- VoiceOver: the whole card is `.ignore` + a label with totals only (:56-58, :176-185): the five component scores are not available to VoiceOver at all.
- Stamp + header text always present ✔ (not colour-only: crown/flag/equal icon + text, :152-160).
**Missing feedback & accessibility**
- Skip tap ✔ with `isButton` trait and "Double tap to skip" hint ✔ (:58-59). Whole card is the tap target (≥ 44) ✔.
- Reduce Motion ✔ (instant, fade in, :192-196). VoiceOver also skips animation ✔ (MomentFeedback.swift:52). Sound + Full haptic per tick ✔ (MomentFeedback.swift:22-26).
- At AX sizes numbers are hidden until done (`if !ax || done`, :124): intentional.
- Stop stays above the card while the device is heating ✔ (FaceoffMatchViews.swift:421).
**Top 3 fixes**
1. Add a legend ("You ▬ / Bot ▬") and include both values per component in the finished state text.
2. Put component rows into the VoiceOver label (or `accessibilityChildren`) once `done`.
3. Use scale values (8/4) for spacing.

---

## RankUpTakeover (Moments/RankUpTakeover.swift)
**Job:** announce a rank change; one Continue.
**Taps:** 1 (Continue).
**On screen that doesn't serve the job:** burst 340 pt behind content (:21-24) is decorative; copy line is flavour.
**Spacing & alignment faults:** `VStack(spacing: 22)` (:25) off-scale; ranks `HStack(spacing: 14)` (:32) off-scale, `VStack 10` (:33) off-scale; chip padding 16/12 ✔ (:93-94); `.padding(.horizontal, 24)` ✔, `.padding(.bottom, 24)` ✔ (:43,45).
**Inconsistent components:** takeover blocks the whole screen with one button (fine) but is **not** a TSheet/ScrollView: it's a raw ZStack.
**Dead ends & missing states**
- No ScrollView: display title + two rank chips (stacked vertically via ViewThatFits at large sizes, :31-34) + body + Continue between two `Spacer()`s (:26,:40). At AX Dynamic Type this stack can exceed the screen and clip; Continue is pinned only if it fits. [VISUAL-UNVERIFIED]
- It is hidden whenever a cycle is running (FaceoffView.swift:35), so it can't cover Stop ✔; but when it re-appears, `onAppear` plays the sound, haptic and VoiceOver announcement again (:51-56). If a cycle starts/stops while it's pending, the owner hears/feels the rank-up twice. [inferred from conditional insertion]
**Missing feedback & accessibility:** `.isModal` ✔ (:50), header ✔ (:30), announcement ✔ (:54), RM fade ✔ (:47,52). Rank chips combined ✔; "Was/New rank" text + icon difference ✔ (:80,:89). Haptic only at the Full level (MomentFeedback.swift:46-49); at default Subtle the biggest moment in the app has sound only.
**Top 3 fixes**
1. Wrap content in a ScrollView with Continue pinned via `safeAreaInset(edge: .bottom)`.
2. Guard the onAppear feedback with a `@State played` flag (or play from the store once).
3. Play at least one `Haptics.notify(.success)` at Subtle level.

---

## TrophyReveal + PersonalBestCallout (Moments/TrophyReveal.swift)
**Job:** tell me I earned a trophy / a personal best.
**Taps:** 0; no action on the card.
**On screen that doesn't serve the job:** "Unlocked" list can include future promises such as "A lighting look · arrives in an update" (doc :11): a reward that isn't available yet.
**Spacing & alignment faults:** `HStack spacing: 14` (:18), `padding: 14` (:73), `spacing: 1` (:83): off-scale. Emblem 72 + title `theme.type.title` in an HStack (:18-29) with no AX layout switch; at AX the title/body column narrows beside a fixed 72 pt emblem. [VISUAL-UNVERIFIED]
**Inconsistent components:** TrophyReveal is a sticker card (rotated −1.5° when decorated, TCard.swift:17) while PersonalBestCallout is a flat TCard: two reveal treatments on the same result screen.
**Dead ends & missing states:** **"It's on your shelf" (:24) with no button to the shelf**; the trophy shelf screen exists (FaceoffTrophyShelfView) but the reveal doesn't link to it.
**Missing feedback & accessibility:** a11y combined with explicit label ✔ (:46-47, :51-55); RM = fade, no scale ✔ (:41,44). "Unlocked" caption has no header trait (:31). Star icons hidden ✔ (:82). Opacity 0 for the first 0.2 s ✔ harmless.
**Top 3 fixes**
1. Add "See trophy shelf" `TButton` (44+) → FaceoffTrophyShelfView.
2. AX layout switch for the emblem row.
3. Hide or label "arrives in an update" rows as "Coming later" with a distinct icon (not a checkmark-like unlocked state).

---

## LadderTierCallout (Moments/LadderTierCallout.swift)
**Job:** tell me new opponents opened; go see them.
**Taps:** 1 (See roster).
**On screen that doesn't serve the job:** overlapping emblems (`spacing: -10`, :22) up to 6, hidden from a11y (:27) while the names list repeats them ✔.
**Spacing & alignment faults:** negative spacing −10 (:22) deliberate overlap; no scale issue otherwise.
**Inconsistent components:** sticker-style card, rotated when decorated (TCard.swift:17) with a full-width button inside: a tilted tap target. [VISUAL-UNVERIFIED]
**Dead ends & missing states:** good: it has the one action it needs and names the destination.
**Missing feedback & accessibility:** `.contain` + label (:40-41); fade/rise, delayed 0.3 s with the spring (:38), RM 0.3 s ease ✔; the button is hit-testable during the 0.3 s it's invisible (opacity 0, :35). "See roster" is a TButton: no haptic (Controls gap). Emblems 48 pt, not tappable.
**Top 3 fixes**
1. TButton haptic (shared fix).
2. `allowsHitTesting(shown)` during the fade-in.
3. Spacing −10 → emblem size token.

---

## MomentFeedback (Moments/MomentFeedback.swift)
**Job:** one place for sound + haptic of moments.
**Taps:** n/a.
**On screen that doesn't serve the job:** n/a.
**Spacing & alignment faults:** n/a.
**Inconsistent components:** haptics gated to Full only (`fullHaptic` :12-15) → at the default Subtle level (AppModel.swift:94-95) round-win, match-win, rank-up and score ticks have **no haptic at all**; Ready (HeatStore.swift:429-430) and Start/Stop do, so the moment set is uneven. Round loss: sound only (:34-35); draw reuses `.scoreTick` (:36-37).
**Dead ends & missing states:** `skipAnimatedReveals` = VoiceOver only (:52); Reduce Motion is handled separately inside ScoreReveal (:192) ✔.
**Missing feedback & accessibility:** obeys Sound effects + Haptics level ✔ (header :5-8).
**Top 3 fixes**
1. Subtle level: one `Haptics.notify(.success)` for win/rank-up.
2. Give a loss a distinct soft haptic (or none by design, documented).
3. Centralise "once per moment" guards here (id-based) so views can't replay on re-appear.

---

## Cross-cutting issues in this group
1. **No persistent live-cycle state or Stop outside Home/Heat** (ShellView.swift:26-30; Stop only at HeatComponents.swift:125,129, match flow, House). Toasts also Home/Heat-only (HomeView.swift:104, HeatView.swift:127).
2. **Primary action is scroll content on Home** (HomeView.swift:123-173) and gets displaced by the `actionError` card (:125-132), the recap/above-fold content at AX sizes; no sticky bar.
3. **Haptics are not part of the button.** `TButtonStyle` has none (Controls.swift:54-90): 166 TButton sites vs 26 `Haptics.` sites app-wide; chip/profile/theme/continue taps are visual-only. Several controls are silent no-ops in states where they look active (preset chips HomeView.swift:56-60 vs DeviceStore.swift:763-768; dial adjust on a real device TDial.swift:45-53 vs DeviceStore.swift:785-786; re-tap active tab TTabBar.swift:59; repeated Stop DeviceStore.swift:677).
4. **State destroyed by identity:** `switch selectedTab` (ShellView.swift:13-19) and `.id(model.themeID)` (TerpyApp.swift:57) reset stacks, scroll and sheets.
5. **Spacing has no tokens.** Group A uses ~25 distinct literals; off-scale ones: 2 (≈15 uses), 3, 5, 6 (≈11), 10 (≈11), 14 (≈13), 18, 20, 22, 28, 40, −10. Same role, different values: screen margin {14, 16, 20, 24}; compact card padding {14} vs regular {16}; row HStack spacing {8, 10, 12}; chip padding {14, 22}; stack spacing {12, 18}. Left edges: header at margin, `TSectionLabel` +4, card content +16 (TCard.swift:49,64).
6. **Honest next actions are prose, not buttons** in several states: no-device card (HomeView.swift:161), scan problem (OnboardingView.swift:238), disabled controls with no reason (Home chips).
7. **Accessibility gaps clustered in fixed layouts:** TSheet not scrollable (TCard.swift:78-99), RankUpTakeover not scrollable (:25-44), TSegmented never stacks (Controls.swift:331), TBadge truncates state (Controls.swift:413), dial text capped at xLarge (TDial.swift:35) and tab bar at xxLarge (ShellView.swift:28).
8. **Dial affordances are invisible or dishonest:** hint promises a change that only works in Demo, long-press edit has no visible hint or press feedback (TDial.swift:37-40, :83).
9. **Reduce Motion is well covered** (theme.motion, bursts, bloom, takeover, reveal, dial). Only the hold-to-start linear fill is not gated (HeatComponents.swift:60; it is functional progress, acceptable).
10. **Onboarding re-entry from Settings is a trap** (AppModel.swift:198-201; no cancel in OnboardingView).

## Proposed ranked changes (impact vs effort)
| # | Change | Impact | Effort | Where |
|---|---|---|---|---|
| 1 | Live-cycle strip with Stop above the tab bar, on every tab; add running marker to tab item | Very high (checklist 1, 5) | M | ShellView.swift:26-30, TTabBar.swift |
| 2 | Pin Start/Stop/Boost on Home (sticky bar, same component as #1); move `actionError` out of flow | Very high | M | HomeView.swift:123-173 |
| 3 | Haptic + shared pressed state inside `TButtonStyle` and a `.plain` replacement for cards/chips/tiles | High | S | Controls.swift:54-90 |
| 4 | Make inert controls honest: disable preset chips with reason when running/disconnected; show reason for disabled TButton; fix VO hint and `onAdjust` when not editable; give Stop/Boost in-flight state | High | S–M | HomeView.swift:56-60, TDial.swift:83, DeviceStore.swift:677/716 |
| 5 | Keep tab state alive (don't rebuild on `switch`; stop `.id(themeID)` reset) | High | M | ShellView.swift:13-19, TerpyApp.swift:57 |
| 6 | Onboarding: Cancel/exit when re-entered from Settings; Retry/Open Settings in scan error; demote Demo to secondary on scan; chevron-back cleanup; keyboard dismiss | High | S | OnboardingView.swift:32-34, 238-243, 273, 363; AppModel.swift:198 |
| 7 | Spacing tokens: `Theme.space` (4/8/12/16/24/32), margin=16, card=16/12, replace 14→12/16, 10→8/12, 18→16, 20→16, 22→24, 28→24, 40→32, 2/3/5/6→4; one mechanical pass | Medium–high | M | all group A files (list above) |
| 8 | Dial: visible − / + stepper + hold-to-edit hint/press feedback; "Offline" phase label when not connected | Medium | S–M | TDial.swift:37-40, HomeView.swift:21 |
| 9 | Move `.heatToasts` to ShellView | Medium | S | HomeView.swift:104, HeatView.swift:127 |
| 10 | TSheet and RankUpTakeover scrollable; TSegmented AX/vertical layout; TBadge wrap | Medium | S | TCard.swift:78-99, RankUpTakeover.swift:25-44, Controls.swift:331,413 |
| 11 | Moments: legend + VO per-component text in ScoreReveal; "See trophy shelf" button in TrophyReveal; once-only feedback in RankUp; Subtle-level success haptic | Medium | S | ScoreReveal.swift:56-58,132-145; TrophyReveal.swift:24; RankUpTakeover.swift:51-56; MomentFeedback.swift:12-15 |
| 12 | Re-tap active tab → pop to root; theme tile haptic; recap pause under VoiceOver | Low–medium | S | TTabBar.swift:59, ThemePicker.swift:23, HeatStore.swift:339 |
| 13 | Remove duplicate profile entry on Home (Quick presets or rail chip) | Low–medium | S | HomeView.swift:52-72 |

[VISUAL-UNVERIFIED] summary: scroll reset after theme tap, tab-bar vs margin alignment, three left edges, sheet clipping at medium detent/AX, Welcome/Bluetooth vertical centring, rotated-card tap, emblem row at AX, keyboard over Finish, Boost latency, `.plain` pressed state, TSegmented at AX.
