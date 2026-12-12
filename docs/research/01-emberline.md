# Emberline — Product / UX Interoperability Study

Research date: 2026-11-09. Scope: product and UX only. Device-access/BLE byte detail deliberately omitted (available from the protocol source). Method: static analysis of the public live build and the public GitHub repo. Each claim is tagged CONFIRMED (file + search string) or INFERRED.

Target: https://emberlineapp.github.io/emberline/ (GitHub Pages)
Source: https://github.com/Emberlineapp/emberline (public, cloned shallow for analysis)

---

## 1. What it is

Emberline is a single-file web app that controls Puffco vaporizers (Peak Pro, original Peak / OG, Opal, Indiglow, Guardian, and Proxy) over Web Bluetooth, wrapped in a gamification layer (ranked points, 1v1, badges, leaderboards, cosmetics). It is pitched for use in Puffco's "Path" browser on iPhone, and there is a companion native iOS app that the same web bundle detects and drives.

- **Author / owner:** GitHub org `Emberlineapp`, created 2026-10-02. One public repo (`emberline`). A linked test org is named in the repo's own agent-notes file (`taupespy-debug/test`) holding test builds and side tools (`oldpeak.html`, `proxylab.html`, `ember-flap.html`). Community hub is a Discord (`discord.gg/JSHyWbxrUV`). CONFIRMED (GitHub API; the repo's agent-notes file).
- **Stack:** Front end is one hand-written ~961 KB `index.html` (inline CSS + vanilla JS, no framework/build step; a content-hash `VERSION='05434bca…'`). Back end is **Supabase**: one Edge Function `player` (leaderboard/profiles/social/notifications), one `stripe` Edge Function (Premium billing), and SQL table definitions. Realtime 1v1/sesh uses **Supabase Realtime** WebSocket broadcast channels. Auth/identity piggybacks on the user's **Puffco account** (ranked requires a Puffco login, verified server-side against `api.puffco.app`). CONFIRMED (`repo/supabase/functions/player/index.ts`; `index.html` `class Relay`).
- **Hosting:** GitHub Pages (static); no PWA manifest or service worker present (both 404). CONFIRMED (curl 404 on `manifest.webmanifest`/`sw.js`).
- **Version / recency:** No semver shown to users. Repo last pushed 2026-11-05; most recent commit "Blinkers are 8 seconds for everyone again (Champion and Legend no longer need 11s)". The app is under active, rapid iteration. CONFIRMED (git log).
- **Protocol note (out of scope):** Emberline appears to use the same Puffco LoRaX BLE protocol the Terpy protocol source already covers; byte-level detail intentionally not extracted here.

Monetization: **Premium** subscription via Stripe (payment link + webhook), granted as a time-boxed `premium:YYYY-MM-DD` award; cosmetic-only perks. CONFIRMED (`stripe/index.ts`; `premium.sql`).

---

## 2. Feature inventory

| Feature | How it works | Evidence |
|---|---|---|
| Device control (heat/session) | Connect a Puffco, pick a heat profile (temp/time/vapor), run a session; live gauge, state chip, battery. 5-tab app: **Session, Profiles, Stats, Social, Settings**. | `index.html` `<nav>` `data-v="home/prof/stats/social/set"` |
| Heat profiles | Up to multiple profiles: target °F, duration, vapor level, boost (+°F/+s), per-profile **preheat light** color/mood. | `index.html` `function phSet`, `DUEL_PUBLIC`, `profTxt` |
| Mood / Lights | Full Puffco mood-light engine (templates: Disco, Fade, Spin, Split Gradient, Lava Lamp, Confetti; Puffcon 2022–2026 and holiday editions). In the native app, camera-color and mic/music light sync. | `<script id="moodData">`; `EMBER_APP.post('music'/'camera')` |
| Ranked Points (RP) | Monthly competitive score computed from session history; six tiers; leaderboard. See §4. | `index.html` `rankFor`, `RANK_TIERS` |
| Blinkers | Count of single hits >=8s; drives a stat tile, RP, and the "Aurum" unlock (100 blinkers). See §3. | `blinker()`, `GOLD_GOAL=100` |
| 1v1 "duel" | Realtime head-to-head match vs friend, matchmaking queue, or practice bot. See §5. | `duelStart`, `Relay('ember-duel-…')` |
| Group Sesh | Realtime "heat up together" session with friends (invite from list); synchronized, not scored. BETA. | `SESH`, `Relay('ember-sesh-…')`, `seshInviteFrom` |
| Social | Follow/unfollow, profiles (avatar, bio, gear, badges, 1v1 record), global + friends leaderboard. See §7. | `follow`/`unfollow` in `player/index.ts`; `drawLeaderboard` |
| Notifications | In-app inbox (`notes`) + web push for 1v1 invites and new followers. Separate "Alerts app" pairs by 6-char code. | `player/index.ts` `notes`, `push_*` actions |
| Badges / awards | Founder (joined Oct 2026), Podium (monthly top-3), Squad (3 referred friends), Bug Hunter, Discord, Premium, Developer. Showcase up to 3. | `player/index.ts` `handedOut`, `showcase` |
| Referrals | Invite link sets `referred_by`; 3 qualifying friends grants the Squad badge. | `player/index.ts` `invites()` |
| Premium (Stripe) | Monthly subscription; perks: GIF avatar, custom/GIF profile banner, banner presets, VR-feature early access. Cosmetic only. | `stripe/index.ts`; `premium`-gated writes |
| Themes | 8 themes incl. a reward-gated gold "Aurum" theme. See §8. | `THEMES` |
| Session share card | Story-size image of last session for social sharing (native share sheet in app). | `EMBER_APP.post('share')` |
| Native iOS app | Same web bundle inside an iOS wrapper that adds background tracking, Live Activity, native BLE/haptics/share/mic. See §6. | `IS_APP`, `window.EMBER_APP`, `appCtx` |
| Anti-cheat | Server-side RP validation, daily caps + 24h lockouts, device/account bans, temp-floor and session-length gates. See §4. | `player/index.ts`; `rankFor`, `notCounted` |

---

## 3. "Preheat light", "blinkers", "ranked score" — behavioral definitions

- **Preheat light:** the light shown on the device during the preheat **countdown** (the heat-up phase before the chamber is ready). Each heat profile stores its own preheat light (a solid color or a mood). "The preheat is the countdown"; the app writes the profile's preheat light when heating starts. CONFIRMED (`index.html` "the preheat is the countdown", `phSet`, `appFx().preheat`).
- **Blinker:** Emberline counts a **blinker = one continuous hit of 8 seconds or longer** (historically 11s for the top two tiers; reverted to 8s for everyone on 2026-11-05). This matches the slang (drawing until the device's light blinks/cuts off), operationalized as a hit-duration threshold measured from heater/inhale telemetry. A blinker is worth +5 RP and triggers a flame animation; 100 lifetime blinkers unlock the "Aurum" gold tier/theme. CONFIRMED (`index.html` "a single hit of 8s or longer", `blinkOf`, `GOLD_GOAL`; git log).
- **Ranked score:** "ranked score" = **RP (Ranked Points) for the current calendar month** (resets on the 1st). It is the number shown on the rank card and the leaderboard and determines tier. CONFIRMED (`index.html` "Rank points (RP): monthly, resets on the 1st").

---

## 4. Ranked scoring (conceptual)

**Metric.** RP is a monthly points total, recomputed deterministically from the local session log (`rankFor(sessions)`), then reconciled with the server value (it never drops below what the leaderboard already has for the account). 1v1 results are added on top (§5). CONFIRMED (`rankFor`, `myRank`).

**Per-session inputs (what earns/loses points):**
- First session of the day: **+3**
- Each additional session: **+1**
- Each blinker (hit >=8s) within a session: **+5** (a session can score several)
- "Extreme" vapor setting: **+1** added to each of the above
- **Dirty penalty:** once the device is >120 dabs past its last cleaning, each further dab **-1** (replaces that session's point) until cleaned — tied to the "Clean meter" (0/150). 
- **Rank tax:** at higher tiers, each session running >=30s costs RP — Blaze -3, Inferno -5, Champion -8, Legend -10 (charged from the tier held when preheat finished). This is a tier-scaled decay that makes high tiers progressively harder to hold/climb.
- **Double-RP events:** during a defined window, sessions and blinkers count 2x.

**Eligibility gates (anti-cheat / integrity):**
- A session only counts if it ran **>=20s** AND the heat profile was set to **>=450°F (232°C)** (enforced from 2026-10-07). Below either, the UI explicitly labels it "Not counted" with the reason.
- **Daily cap:** gaining >1000 RP in one UTC day **locks ranked for 24h** (double-RP bonus cannot trip the lock). Enforced both client- and server-side.
- Server rejects implausible RP drops (a fresh device/browser sending 0 or a large decrease is ignored; only small, expected decreases — rank tax, dirty — are accepted). Tier is always computed server-side from accepted RP, never trusted from the client.
- **Bans:** by account and by device (serial / BLE id); banned identities are frozen.

**Tiers (RP thresholds):** Ember 0 · Flame 50 · Blaze 150 · Inferno 300 · Champion 500 · Legend 5000. CONFIRMED (`RANK_TIERS`; mirrored in `player/index.ts` `tierFor` and `fix-tiers.sql`).

**Where stored.** Current-month RP, tier, blinkers, and profile stats live on the Supabase `players` row (keyed by a hash of the Puffco user id). At month rollover the final score is copied to `month_results` and the top 3 receive Podium badges; the live leaderboard only holds the current month. CONFIRMED (`player/index.ts`; `month-results.sql`).

**Profile stats surfaced:** sessions, hits, days, all-time blinkers (`blAll`), 1v1 W/L/D (`dw/dl/dd`), best hit, clean meter, clean interval, dab streak. Stats tiles in-app include Today, Avg per day, Since clean, Avg session, Avg hit, Blinkers, Lifetime, Streak, Avg temp. CONFIRMED (`player/index.ts` stats whitelist; `tile(...)`).

---

## 5. 1v1 / faceoff design ("duel")

**Structure.** Two players, each on their own device. Phases: **lobby -> count (preheat) -> live -> done**.
- **Countdown = preheat:** on match accept, both devices start heating on a shared 1v1 heat profile; the match goes live once both are Ready (host triggers it so both clocks start together), capped at ~90s so a slow-heating device can't stall. CONFIRMED (`duelCount`, `duelLive`, `DUEL_HEAT_MAX`).

**Two rule modes:**
1. **Timed match** (default public 2-minute matches): a fixed match clock counts down; "every second of every hit scores." 
2. **Survival / clock mode** (friend games): each player has a personal clock; a hit of at least the set minimum length resets your clock; if your clock hits zero you're **OUT**; last one still in wins. Optional overall time cap.

**Scoring.** 10 points per second of every counted hit (a 4.2s hit = 42 pts). Most points wins; tie broken by the single longest hit; still equal = draw. (An earlier "last-one-standing +3 / most hits +2 / longest hit +2" scheme is superseded in the current build.) Hits only count on the designated 1v1 profile and above the temp floor. CONFIRMED (`DUEL_PPS=10`, `duelScore`, `duelDecide`).

**Safety/pacing mechanic:** if the device battery is hot (>=48°C), the player's clock **pauses** (up to 120s of accumulated cooldown), and long runs are bounded by the time cap. Framed as preventing overheating during endurance play. CONFIRMED (`duelHot`, `DUEL_COOL_MAX`).

**Transport (realtime vs async):** **Realtime**, peer-to-peer over a Supabase Realtime broadcast channel named by a short code (`ember-duel-<code>`). Each client broadcasts its own stats (hits, total, blinkers, clock, out) roughly every 1–2s; there is no server-authoritative match engine — each client decides its own outcome from the synced numbers. A separate matchmaking channel (`ember-duel-lobby`) has queued players ping "here" every ~3s and pair when two see each other. **Async fallback:** a 1v1 invite to a friend is also delivered via push/inbox so it arrives when the app is closed, but the match itself is live. CONFIRMED (`class Relay`, `duelSend`, `lobbyPing`, `invite` action).

**RP stakes:**
- Matchmaking queue: fixed **10 RP buy-in**, winner takes both.
- Friend games: optional bet, picked from {0, 5, 10, 25} RP (max 25).
- Win adds the stake to monthly RP; loss subtracts it. **Daily 1v1 cap: net +150 RP/day** from duels (losses still subtract past the cap, so it can be won back). Draws and "opponent left" pay nothing. Server refuses RP drops larger than ~100. CONFIRMED (`DUEL_RP_REAL`, `QUEUE_BUYIN`, `DUEL_BETS`, `DUEL_DAY_MAX`, `duelFinish`).

**Bots / AI:**
- **"Practice vs a bot" is a real user mode** ("Ember Bot"): a simple stochastic opponent that takes hits at random intervals (~every 6–20s) of random length (min + 0–7s), scores random blinkers, and goes OUT at a random time. Practice matches **earn no RP and don't post to the leaderboard or public record** (shown tagged "practice"). CONFIRMED (`duelBot`, `duelStart(...,'BOT',...,true)`, "Practice against Ember Bot").
- A separate scripted **demo** match (fake opponent "Zay.Clouds") plays all animations in ~1 minute and touches nothing real — a showcase, not gameplay. CONFIRMED (`duelDemo`, `DEMO_SCRIPT`).

**What the UI shows during a match:** a VS "arena" — a countdown clock ring and avatar per player, running hit count, best hit, a live per-hit timer while pulling, "+points" pops, flame bursts on blinkers, LEADING indicator and lead swaps, a red low-clock state, then VICTORY/DEFEAT/DRAW with score and confetti, and a you-vs-them stat table. Match history keeps the last 50. CONFIRMED (`duelArena`, `duelArenaUpdate`, `duelFinish`, `duelHist`).

---

## 6. Preheat / blinkers / background behavior and the sideload concept

This is the core of what a native app delivers over the web version.

**The web constraint.** iOS Safari has no Web Bluetooth, so the web app only works in a special Web-Bluetooth browser — Puffco's **Path** browser (or Bluefy) on iPhone; Chrome/Edge elsewhere. The app detects this and tells users so. While a web page is backgrounded or the phone is locked, iOS **freezes the page**, so it cannot keep a BLE connection, keep counting, or drive the device. CONFIRMED (`index.html` "Open this page in Path browser", `IS_BLUEFY`, background freeze comment).

**The native app (`window.EMBER_APP` bridge).** The same web UI runs inside an iOS wrapper (repo references `ios/Emberline/BackgroundTracker.swift`) that adds exactly the capabilities a browser lacks:
- **Native Bluetooth** with no browser limits (and no relay needed to reach the Puffco API). INFERRED from `EMBER_APP.native`, `EMBER_APP.http`.
- **Background tracking while closed:** on backgrounding, the page hands its unfinished session to the native tracker (`emberBgPause`); the native layer keeps reading the device and recording sessions **with hit timing, so blinkers still count**; on return (`emberBgResume`) those sessions are logged like any other, so **RP, blinkers and streaks accrue while the app was closed/locked**. The page pre-computes the exact light effects (preheat light, blinker/disco light, overheat-warning light, torch) so the native tracker can play them on the device while the page is frozen. CONFIRMED (`index.html` "tracking while the app is closed", `appFx`).
- **Standing connection / instant reconnect:** the app holds a connection and reconnects the moment the device wakes. CONFIRMED ("the app keeps a standing connect to your Peak").
- **Live Activity (lock screen + Dynamic Island):** `post('live', …)` streams session phase, temp, ready countdown, hit count, best hit and a blinker flag to a native Live Activity — i.e. **preheat light status, blinkers, and live session progress on the lock screen**. Backend code also references **home-screen widgets** fed by clean-meter and dab-streak stats. CONFIRMED (`index.html` Live Activity block; `player/index.ts` "for the iPhone app's widgets").
- Native **Taptic haptics**, native **share sheet**, **camera-color** and **mic/music** light sync, and **up to 3 devices** at once. CONFIRMED (`EMBER_APP.post('haptic'/'share'/'camera'/'music'/'multi')`).

**Net for Terpy:** the gamification (ranked score, blinkers, 1v1) and the device control are already fully specified by Emberline's web build; the differentiators a native sideloaded app provides are (1) background BLE tracking with the phone locked, (2) Live Activity / widgets, (3) instant background reconnect, and (4) native BLE without a special browser. Emberline has already shipped these natively; there is no separate "announcement" of a future app — it exists in the codebase and is detected at runtime. Public announcements/changelog appear to live in Discord, not in-app.

---

## 7. Social

- **Graph:** asymmetric follow/unfollow. "Friends" = **mutual follow**; 1v1 invites and group-sesh invites require friendship. CONFIRMED (`follow`/`unfollow`, `invite` requires both follow rows).
- **Leaderboard:** monthly, two scopes — **global** and **Friends** (you + everyone you follow). Rows show username, avatar, RP, tier; tap a name for their profile. No chronological "activity feed" / posting wall exists. CONFIRMED (`drawLeaderboard`, "Friends leaderboard").
- **Profiles:** avatar (GIF if Premium), bio (160 chars), gear owned (peak/proxy, with edition), showcased badges, 1v1 W/L/D record, follower/following counts, stats. CONFIRMED (`player/index.ts` profile writes; `index.html` profile render).
- **Group Sesh:** realtime "heat up together" with friends over an `ember-sesh-<code>` channel; invite friends from the list; synchronized social session, not scored. BETA. CONFIRMED (`SESH`, `seshInviteFrom`).
- **Notifications:** in-app inbox + optional web push for 1v1 invites and new followers; a standalone "Alerts" home-screen app can pair by 6-char code for lock-screen alerts without a Puffco login. CONFIRMED (`player/index.ts` `notes`/`push_*`).

Terpy's plan to drop social and replace it with 1v1-vs-bots maps cleanly: the duel engine already supports a self-contained bot opponent with no network, leaderboard, or account.

---

## 8. Themes and visual style

Dark-first, neon/ember aesthetic over a near-black purple background (`#0b0a10`), glassmorphism cards, radial glow/ambient, animated splash with a flame mark. Display fonts are arcade/pixel-leaning: Chakra Petch, Saira Semi Condensed, Pixelify Sans, Silkscreen, Anton, Barlow Condensed; body uses SF/system rounded. Heavy use of fire/ember metaphors (tiers Ember→Legend, "blaze", flames on blinkers, gold confetti). CONFIRMED (inline `:root`, font `<link>`, `.spl*`).

**Theme system (8):** Nightfall (default, purple dark), Glacier (cyan dark), Orchid (magenta dark), Forest (green dark), Paper (light), Sky (light-blue), "Match phone" (auto light/dark), and **Aurum** (gold, reward-gated — unlocked at 100 blinkers). Each theme is a set of CSS custom-property tokens. CONFIRMED (`THEMES`).

---

## 9. Ideas Terpy should adopt or avoid

**Adopt**
- **Background tracker + Live Activity + widgets** as the headline native value — this is precisely the web gap and Emberline's architecture (hand over session on pause, reconcile on resume, pre-computed light effects) is a proven template.
- **Deterministic, replayable scoring** (recompute the whole month from the session log) — robust to multi-device and offline, easy to re-derive after sync.
- **Duel engine design**: the two rule modes, points = seconds-of-hits, the preheat-as-countdown start, per-1–2s stat broadcast, and especially the **self-contained bot opponent** (Terpy's core). It already runs with zero backend.
- **Integrity gates** worth keeping even without a leaderboard, for honest personal stats: temp floor, min session length, dirty/clean-meter penalty, daily caps/lockouts.
- **The hot-battery clock-pause** as a safety-framed pacing mechanic during endurance play.
- Token-based theming; a reward-unlock theme is cheap delight.

**Avoid / reconsider (for a personal, single-user app)**
- Everything coupled to a **Puffco login + Supabase**: identity, leaderboard, follows, push, Premium. Terpy is personal/offline — strip the account layer; keep scoring local.
- **Realtime matchmaking lobby and friend duels** (networked) — unnecessary if 1v1 is vs bots; keep only the local duel loop + bot.
- **Monetization/Premium cosmetics, referrals, badges tied to a server** — no backend to grant them.
- **No server-authoritative match engine**: Emberline's clients self-adjudicate from broadcast stats, which is exploitable; irrelevant for solo-vs-bot but don't copy it if any real-player play is ever added.
- Dependence on the **Path browser** — the entire reason to go native; don't ship a browser-bound build as the product.

---

## Evidence index

Downloaded to: `…\scratchpad\dl\emberline\` (live `index.html`; repo clone under `repo\`). All line numbers are in `repo/index.html` unless noted.

1. Stack/author/hosting — GitHub API (`users/Emberlineapp`, repo tree); the repo's agent-notes file L3–L8; curl 404 on manifest/sw.
2. Build/version — `VERSION='05434bca…'` L2483; git log head 2026-11-05.
3. RP model — `/* Rank points (RP): monthly … */` L5246; `RANK_TIERS` L5249; `RANK_TAX`/`RANK_TAX_SECS` L5251; `rankFor` L5264–5294; `notCounted` L5257; `RANK_DAY_MAX` L5259; "How points work" L5355–5365.
4. Server RP validation/tiers/bans/seasons — `player/index.ts`: `tierFor` L292, daily lock L296–333, drop guard L325–333, bans L147–160, month rollover + podium L302–324.
5. Blinker definition — `blinker()` L3480, `blinkOf` L5253, `GOLD_GOAL=100` L3469, L8253; git commit "Blinkers are 8 seconds for everyone again".
6. Duel — `DUEL_OPTS`/`DUEL_PUBLIC`/`DUEL_RP_REAL`/`DUEL_BET_MAX` L3314–3318; `duelNet` L9320; `DUEL_DAY_MAX` L9321; `QUEUE_BUYIN`/`DUEL_BETS` L9351–9352; `duelStart` L9382; `duelCount`/`duelLive` L9446–9456; scoring `DUEL_PPS` L9586, `duelScore` L9589, `duelDecide` L9597; `duelFinish` L9611; `duelBot` L9576; `duelDemo` L9286; hot-clock `duelHot`/`DUEL_COOL_MAX` L9378/9463.
7. Transport — `class Relay` L8825 (`/realtime/v1/websocket`, broadcast) L8831–8853; lobby L9885–9925; `invite` async push `player/index.ts` L216–233.
8. Native app / background — `IS_APP`/`EMBER_APP.native` L2835; background tracker block L3944–3977 (`appFx` L3949, `appCtx` L3971); Live Activity L3979–3996; widgets note `player/index.ts` L397.
9. Browser constraint — "Open this page in Path browser" L3104–3113; `IS_BLUEFY` L3062.
10. Social — `follow`/`unfollow` `player/index.ts` L237–258; leaderboard scopes L6393–6403; Group Sesh `SESH` L3274, `seshOpen` L2079.
11. Themes — `THEMES` L4611–4620; palette/fonts `:root` L181, font `<link>` in `<head>`.
12. Premium/Stripe — `stripe/index.ts` (full); `premium.sql`; premium-gated writes `player/index.ts` L366–389.
