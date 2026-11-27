# Terpy — UX audit (R1, 2026-11-27)

Status: **draft for owner approval.** No app code has been changed. Approve, cut or reorder §4 and R1 starts.

## 1. Method and limits
- Four read-only code audits, one per screen group. Full per-screen detail with `file:line` is in `docs/ux-audit/`: `A-shell-home-moments.md`, `B-heat-profiles-stats-care.md`, `C-lights-1v1-house.md`, `D-settings-progression-widgets.md`.
- Screens covered: Onboarding, Home, Heat, Lights, 1v1 and its whole match flow, The House, Profiles, Device Slots, Stats, Care, Settings and every sub-screen, Collection/Quests/Stickers, the moments, widgets, Live Activities, intents.
- **Static code read only.** Nothing was run or seen. Anything that needs a render is tagged `[VISUAL-UNVERIFIED]` / `[VU]` in the appendices. No owner screenshots or issue list exist (D2), so the R1 screenshot run goes to the screens this audit ranks worst.
- **Checked by me against the code** (the rest is agent-reported): no `isRunning` in the shell, so no cycle strip (ShellView/TTabBar); `TButton` fires no haptic; `FaceoffStore.quit()` leaves heat running and forfeits the wager, and Quit sits under Stop with no confirm (`FaceoffMatchViews.swift:330-357`); the preheat overlay's Start is one tap with no block reason shown (`BackgroundViews.swift:95-134`). **Correction to an agent claim:** the overlay does *not* bypass safety. `DeviceSession.startHeatCycle` runs `Interlocks.checkStart` (`DeviceSession.swift:558`). The real fault is that the owner learns of a refusal only after tapping, and the refusal toast is mounted on Home and Heat only.
- Taste references: `25 Inspiration/Taste Profile.md` has no Library patterns yet and the Library holds no notes, so none were used. Only the owner's stated rules applied: one locked style, no unnecessary animation, no repetitive card grids, clean and easy to navigate.
- Contrast numbers quoted in appendix D for the Live Activity (Boost 1.21–2.54:1, Stop 3.03:1) were computed by an agent; re-measure before relying on them.

## 2. What the owner is trying to do, and where it breaks
| Job | Where it breaks today |
|---|---|
| Glance and go (Home) | Start/Stop/Boost are scroll content, displaced by the error card; Heat is 10+ cards; disconnected state is only partly designed |
| Stop, from anywhere | Stop exists on Home, Heat, Warm Q-tip, and three ad-hoc copies in 1v1/House. **Lights, Settings (and all its sub-screens), lobby, roster, Care and Stats have none.** Heat toasts (emergency stop, "Stop didn't reach the device") show on Home/Heat only |
| Trust a tap | `TButton` (about 166 uses) has no haptic or pressed state; only toggle, slider and segmented tick. Some controls look live and do nothing (Home preset chips while running, dial VoiceOver adjust off Demo) |
| Know what happened | Results land at the top of long scrolls, away from the control (Device settings, Data & privacy, Collection, App icon, Lights, Profile notices, Care log) |
| Play a 1v1 round | Live layout is not scrollable; Quit and End round sit 10 pt under Stop; Cancel/Quit forfeit a wager without a confirm; a chosen stake is silently dropped if you tap the primary Ready |
| Find things | Settings has 10 sections and about 32 controls; Progression is split across Settings, 1v1 and Lights; Diagnostics, Roster and Firmware each have two doors |

## 3. Cross-cutting findings (all four groups agree)
1. **No shell-level cycle state.** One fix serves every group.
2. **No spacing tokens.** About 25 distinct literals in the shell alone; 58 % of literals in Settings/Progression/widgets are off the 4·8·12·16·24·32 scale. `TScreen` itself uses 20 margin / 18 gap / 28 bottom (`TerpyApp.swift:89,96-98`), all off-scale. Same role, different values: screen margin 14/16/20/24; card padding 14 vs 16; row padding 16×10, 14×10, 16×12; title+caption gap 2/3/4/6; label→card gap 10/12/18; button heights 44/48/54/56/60/72; chart heights ×7. Three left edges (header, section label +4, card content +16). Five separate "title … value" row implementations.
3. **Feel is uneven.** Haptics are not in the button; feedback sits far from the control. Transitions mostly honour Reduce Motion (good; keep it).
4. **Honest states stop at prose.** Disconnected, Demo, disabled and empty states mostly say what is wrong and offer no button.
5. **State is destroyed by view identity.** `switch selectedTab` (`ShellView.swift:13-19`) rebuilds a tab's stack and scroll on every switch; `.id(model.themeID)` (`TerpyApp.swift:57`) rebuilds the whole tree on a theme tap.
6. **Accessibility clusters in fixed layouts.** Non-scrolling `TSheet`, `RankUpTakeover` and live round; `TSegmented` never stacks and has no group label; `TBadge` truncates state; fixed 2-up button rows; system `Stepper`s (~32 pt) and six ~42 pt text fields; no VoiceOver announcements anywhere in 1v1; colour-only state in a few places (Settings notes, log levels, signing urgency, selected lighting look).
7. **Dev copy in owner UI.** "path live / N writes", "[UNCONFIRMED]", "Rebuild the IPA", an "Idle ·" typo, and "Settings → Device" (no such screen).

## 4. Ranked change list (approve this)
Effort: S under a few hours, M about a session, L more. Order is the build order. "Where" gives the starting point; the appendices have the full lists.

### Tier A — Trust and safety of the primary action
| # | Change | Where | Effort |
|---|---|---|---|
| A1 | **Cycle strip with Stop** (phase, time left, Stop, Boost) pinned above the tab bar on every tab and in the 1v1 cover; one `.heatToasts` host in the shell; delete the three ad-hoc Stop copies | `ShellView.swift:26-30`, `HomeView.swift:104`, `HeatView.swift:127`, `FaceoffComponents.swift:285`, `HouseComponents.swift:292` | M |
| A2 | **Pin Start/Stop/Boost on Home** (same component as A1's actions); move `actionError` out of the flow | `HomeView.swift:123-173` | M |
| A3 | **1v1 live round**: scrolling body with pinned controls; Quit and End round moved away from Stop; confirm every `quit()` site and say "heat is still running"; Countdown Cancel returns to pre-round | `FaceoffMatchViews.swift:87,193,207-357,482,634`, `FaceoffView.swift:16` | M |
| A4 | **Preheat overlay**: show the block reason before the tap, mark modal for VoiceOver, switch to Heat on confirm, present above sheets and the cover, show expiry. Start-gesture consistency is Q2 | `BackgroundViews.swift:95-134`, `BackgroundServices.swift:394` | S–M |
| A5 | **Wager**: book the stake on Ready or warn; surface the `try?` failures in double-or-nothing and `markScratched` | `HouseWagerViews.swift:37,85,276-279`, `ScratchOffView.swift:90` | S |
| A6 | **Destructive-action consistency**: confirm "Forget this device" and "Show onboarding again" (and block the latter mid-cycle); Sleep / Power off / Restore disabled mid-cycle with a reason | `SettingsView.swift:149,177`, `DeviceSettingsView.swift:80-86` | S |
| A7 | **Slot-write sheet**: lock the X and detents while writing so the rollback offer can't be lost; sticky CTA, `.large` when plans exist | `TCard.swift:85-95`, `ProfileComponents.swift:191` | S |

### Tier B — Feel
| # | Change | Where | Effort |
|---|---|---|---|
| B1 | **Haptic and pressed state inside `TButtonStyle`**, through the existing `Haptics` service (Haptics Off stays silent and `check-haptics.ps1` still passes); Slot Spin becomes a real button; haptic on theme tile | `Controls.swift:54-90`, `TerpSlotsView.swift:296-301`, `ThemePicker.swift:23` | S |
| B2 | **Honest controls**: disable Home preset chips with a reason; fix the dial's VoiceOver hint and `onAdjust`; visible − / + and a hold-to-edit hint on the dial; in-flight state on Stop/Boost; one shared "disabled because…" caption; guard Heat's readout when disconnected | `HomeView.swift:56-60`, `TDial.swift:37-53,83`, `HeatView.swift:43`, `DeviceStore.swift:677,716,763` | S–M |
| B3 | **Result next to the control**: inline status or toast with Undo for Device settings, Data & privacy, Collection, App icon, Lights, Profile notices, Care log | appendices B, C, D | M |
| B4 | **Disconnected / Demo / empty states with a button** (Connect, Try Demo, Retry) on Heat, Stats, Presets, lobby, pre-round, House off/broke; Device settings handles a nil readout and offers Reconnect | `HeatView.swift`, `FaceoffView.swift:108-117`, `FaceoffMatchViews.swift:75-79`, `HouseView.swift`, `DeviceSettingsView.swift` | S–M |
| B5 | **Keep tab state alive**; stop `.id(themeID)` from resetting scroll (it currently forces the theme refresh, so this needs care) | `ShellView.swift:13-19`, `TerpyApp.swift:57` | M |
| B6 | **Onboarding**: Cancel when re-entered from Settings; Retry / Open Settings on the scan error; Demo demoted to secondary on the scan step; Back cleanup; dismiss keyboard | `OnboardingView.swift:32-34,238-243,273,363`, `AppModel.swift:198` | S |

### Tier C — Rhythm, structure, access
| # | Change | Where | Effort |
|---|---|---|---|
| C1 | **Spacing tokens** (`Theme.space`: 4·8·12·16·24·32), one margin, one section gap, one card padding per size, one title/caption gap, one label→card gap; mechanical replacement of every off-scale literal; a `scripts/check-spacing.ps1` that fails on new literals in `Features/` (same pattern as `check-haptics.ps1`). Values in Q1 | start `TerpyApp.swift:89-98`, `TCard.swift:7,13,78,100` | M |
| C2 | **Shared components**: `AdaptiveRow` (stacks at accessibility sizes), one `ListRow` replacing `FaceoffRow`/`HouseRow`/roster rows, one 44 pt `SettingsValueRow` replacing five variants, a 44 pt themed stepper | `Controls.swift`, `SettingsRows.swift:64`, `FaceoffComponents.swift`, `HouseComponents.swift` | M |
| C3 | **Pin the primary CTA** on pre-round, round result, match result and bot detail (`safeAreaInset`); zero `tabBarClearance` inside the cover (it adds blank bottom margin for a hidden bar) | `FaceoffMatchViews.swift`, `FaceoffRosterView.swift:121`, `FaceoffView.swift:16-21` | M |
| C4 | **Widgets and Live Activities**: Stop dominant and Boost secondary, fix label contrast, `.widgetURL` to Heat, unit in `ContentState`, gate "Heating/Connected" on `updatedAt`, Demo marker on all families, Stop on the Faceoff activity and the Control Center control | `HeatLiveActivity.swift:131-149,153`, `StatusWidget.swift:116-119`, `FaceoffLiveActivity.swift`, `PreheatControl.swift` | S–M |
| C5 | **Accessibility pass**: scrollable `TSheet` and `RankUpTakeover`; `TSegmented` layout and group label; `TBadge` wraps; 2-up rows through `AdaptiveRow`; 44 pt fields and links; VoiceOver announcements for live phase and wager outcomes; ramp keyframe time adjustable by VoiceOver; non-colour state cues | `TCard.swift:78-99`, `RankUpTakeover.swift:25-44`, `Controls.swift:331,413`, `AppSettingsViews.swift:106,136`, `AdvancedView.swift:111` | M |
| C6 | **Screen diet**: House root games first; Lights Looks first with Phases/Presets/Sunset one level down; Stats split (Overview / Charts / Export); Care Battery/Firmware/Help one level down; Settings root slimmed (Device and connection first, link rows for Units/Background/Advanced, Collection + Quests + Stickers + Stats + Care under one Progress hub); duplicate doors removed. The Settings entry moves to a gear in R2 (D1); restructure the content here, change the entry there | `HouseView.swift:19-30`, `LightsView.swift:12-24`, `StatsView.swift`, `CareView.swift`, `SettingsView.swift` | L |
| C7 | **Moments**: ScoreReveal legend and per-component VoiceOver text; "See trophy shelf" button; RankUp feedback once; success haptic at the Subtle level; recap pause under VoiceOver | `ScoreReveal.swift:56-58,132-145`, `TrophyReveal.swift:24`, `RankUpTakeover.swift:51-56`, `MomentFeedback.swift:12-15` | S |
| C8 | **Profile editor**: show clamp results before dismiss; dirty guard | `ProfileEditorView.swift:112,142` | S |
| C9 | **Copy cleanup**: remove dev strings, fix "Idle ·", fix "Settings → Device" references, Device-settings cap notes follow the unit | §3.7 | S |
| C10 | Re-tapping the active tab pops to root; remove the duplicate profile entry on Home | `TTabBar.swift:59`, `HomeView.swift:52-72` | S |

### Carried to R2 (ramp split), not in R1
- Ramp page, one Heat row linking to it, `RampStatusCard` and `RampPresetsSection` out of Heat, `RampCurveEditor` moved from Profiles. Ramps surface in 7 places today (list with `file:line` in appendix B, "Ramp surfaces today"). No intent, widget, Live Activity or UI test references ramps, so the split won't break them. Identifiers to carry: `rampPreset.<id>`, `settings.resetRampLearning`.
- Fix arming's silent side effects: it overwrites the slot-bound profile's ramp, or creates and binds a library profile, with no notice (`RampStore.swift:317-335`); the "Armed" badge goes stale after an edit (`:304-309`). Needs an explicit slot selector, a notice or confirm, a haptic, and a cycle-strip chip "Ramp running · Stop ramp".
- Slim Heat to the live job; timers and slot config one level down.
- Move "Reset ramp learning" to the Ramp page; fix its stuck-disabled state and silent no-device case (`SettingsView.swift:112-127`, `RampStore.swift:263-266`).
- Update the "Heat tab" copy (`DeviceSlotsView.swift:71`), `docs/ON_DEVICE_TESTS.md` steps 105–107, `docs/SMOKE_TEST.md` and the screenshot test.

## 5. Guardrails for R1
- No change to heat, safety or protocol code. A1–A4 reuse `dev.stopHeat()`, `dev.startHeat()` and the existing interlocks. A3 changes what the 1v1 Quit button asks and says, not what `quit()` does.
- Nothing in R1 starts heat on its own. A4 and Q2 only change how the owner's own tap or hold is presented.
- Suggested sessions: **R1a** C1, B1, A1, A2, B5 (tokens, button feel, shell); **R1b** A3–A7, B2–B4, B6, C3; **R1c** C2, C4, C5, C7–C10, then C6 after the owner has seen R1a.
- R1 changes ride on v1.4 code that the owner reports runs well on the Proxy, but the 1v1 and House flows have no recorded device steps.

## 6. Decisions for the owner
| # | Question | Recommendation |
|---|---|---|
| Q1 | Screen margin and rhythm | Margin 16, section gap 24, card padding 16 (compact 12), row gap 12, title/caption gap 4, label→card gap 12. 20 isn't needed on a 6.9" screen, and 16 matches the card padding so header, label and card edges can line up |
| Q2 | Start gesture. Home uses hold-to-start; the 1v1 live round and the preheat overlay start on one tap, and in the live round Start swaps into Stop in the same slot (a double-tap becomes Start then Stop) | Hold to start everywhere except the overlay, which is already a confirm step and gets the block reason plus a larger Cancel. Stop stays one tap everywhere |
| Q3 | Cycle strip form | A slim strip directly above the tab bar, shown only while a cycle runs, with Stop as the full-height right-hand control |
| Q4 | Settings restructure now (R1c) or after the gear move (R2) | Restructure now; move the entry in R2 |
| Q5 | Scope | Approve all of A and B, plus C1–C5 and C7–C10; C6 after R1a lands |
