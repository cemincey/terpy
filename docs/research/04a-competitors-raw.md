# 04a — Competitors, re-examined (R5 part A, raw findings)

Date: 2026-12-02. Baseline: reports 01/02/03 dated 2026-11-09.
Method: unauthenticated GETs of public pages and bundles, the public iTunes lookup API, the public GitHub API/repo, and public Puffco support pages. Nothing executed, no accounts, no backend probing, no credentials. Nothing copied; features are paraphrased.
Tags: CONFIRMED = seen in served file or public record. [UNCONFIRMED] = not verifiable statically.

---

## 1. puffsn0w — https://puffsn0w.terpscoops.com/

**Net change since 2026-11-09: none found.**

- `index.html` still loads the same asset set and version tags: `services/config.js?v=6.0 … app.js?v=6.1`, `curve-theme-engine.js?v=6.1`. Source: GET https://puffsn0w.terpscoops.com/
- `service-worker.js` cache name is still `puffsn0w-cache-v6.5`. Source: GET /service-worker.js
- `curve-governor.js` still reports `6.0.0`. Source: GET /curve-governor.js
- Line counts match the line references in report 03: `app.js` 7830 lines (report cites up to L7800), `puffco-ble.js` 3169 (cites up to L2967), `curve-governor.js` 1183 (cites L1173).
- Marquee banner mentions "new curve themes with custom node skins & live temp cursors" and "enhanced BLE connection error recovery & diagnostics". Both are already in report 03 (§B.1 curve themes, §B.2 diagnostics). Source: `index.html`, `telemetry-banner-group`.
- Limit: I could not hash-diff against the 2026-11-09 download; the original copies are no longer on disk (only `demo/ icons/ services/` dirs remain). "No change" rests on matching version strings and line counts. A same-version edit would not show. [UNCONFIRMED at byte level]

Feature set re-verified as present in the served files (all already in report 03 §B.2):
- Curve Studio with share link, QR, share card, camera QR scan: `curves-data.js`, `qr-code.js`, `qr-scanner-engine.js` served.
- Telemetry analyzer: `services/telemetry-analyzer.js` served.
- Lantern with 4-zone brightness, timeout, host-timed effects: `puffco-ble.js`.
- BLE diagnostics, walkthrough tour, theme customizer, bug-report upload: `app.js`, `services/api-client.js`, `services/ble-errors.js`.

---

## 2. Official Puffco app (Puffco Connect)

**Net change since 2026-11-09: none in the web app. iOS wrapper updated.**

- Web app https://www.puffco.app/ serves the same bundles as report 02. Main bundle is still `index-459069e37ad39086ee0b6528c22ab051.js` (10,345,607 bytes), version string still `3.14.3`, `<title>` still "Puffco Connect". Source: GET https://www.puffco.app/ and the referenced `/_expo/static/js/web/*.js`. The filename is content-hashed, so "unchanged" is a strong signal here.
- On iOS the official route is the **Path Browser** (PLUGCO, LLC), not a native "Puffco Connect" app.
  - Puffco's iOS instructions say to install Path Browser and open www.puffco.app in it. Sources: https://www.puffco.com/pages/path-browser-ios-instructions and https://www.puffco.com/pages/the-peak-pro-support-page
  - Store record: Path Browser 1.8.24, released 2026-11-10, notes "Bug fixes and improvements." Source: https://itunes.apple.com/lookup?id=1519521388&country=us ; listing https://apps.apple.com/us/app/path-browser/id1519521388
  - The only dated change is that wrapper bump (no feature content).
- No native iOS app named "Puffco Connect" appeared in iTunes search ("puffco", "puffco connect", "puffco peak pro"); only third-party logging apps. [UNCONFIRMED whether a separate native listing exists]
- Public marketing claims (https://www.puffco.com/pages/app-experience): four heat settings plus saved custom profiles (temp, duration, vapor control); mood lights from an uploaded image with animations and exclusive lighting; account metrics (dab counts, duration, daily averages, most-used temps and moods) with sharing; diagnostics used for warranty claims.
- Support page (https://www.puffco.com/pages/the-peak-pro-support-page): vapor control Standard/High/Max, plus XL with the 3DXL chamber; "Ready Mode" (needs Power Dock; starts the selected heat profile when the device is lifted). I did not check whether report 02 lists Ready Mode. [UNCONFIRMED whether new to our notes]
- Compatibility: iOS 15+, Android 12+, iOS needs steady internet. Source: https://www.puffco.com/pages/app-compatibility
- No public changelog for the web app itself was found.

---

## 3. Emberline — https://emberlineapp.github.io/emberline/ , repo https://github.com/Emberlineapp/emberline

**Net change since 2026-11-09: yes, active.** Repo last pushed 2026-11-17T23:32Z (GitHub API `repos/Emberlineapp/emberline`). The served `index.html` still has `VERSION='05434bca…'`, the same prefix as report 01, so the live Pages build may lag the repo or the constant isn't bumped per commit. [UNCONFIRMED which commits the live build contains]

New since 11-09 (https://api.github.com/repos/Emberlineapp/emberline/commits):

| Date | Commit | Change | Evidence |
|---|---|---|---|
| 11-11 | 203ec6d, 6659fe4, 9739c17 | **Weekly badges** for Nov 9–15: Cloud Nine (free; 9 sessions each with a blinker), Gold Rush (Premium), Long Haul (Premium; one 15 s hit). Difficulty retuned twice in one day. | Commit messages; served index.html has ids `wk-cloud9`, `wk-longhaul`, `week:'2026-11-09'`. |
| 11-11 | 467e4a3 | One-time banner announcing weekly badges; tap opens badges. | Commit message. |
| 11-12 | 8218952 | iPhone app labelled **Beta** (splash, Settings version line). Test-build button limited to the developer's profile id. | Commit diff; served index.html has `#splBeta` shown when `EMBER_APP.native`. |
| 11-13 | 66c0358 | Weekly badges can go in the profile showcase. | Commit message. |
| 11-13 | 639fa98 | **"Ember Token" random drop**: server-side 1-in-20,000 roll when a session reaches Ready; max 12 rolls/day, 2 min apart; win = a month of Premium plus a badge. | `supabase/functions/player/index.ts` diff, action `ember_roll`. Not in served index.html (0 matches). |
| 11-14 | e6f0fcc | Ember Token prize raised to a year of Premium. | Commit diff. |
| 11-17 | 201cf87 | Earned badge ids are sent with stats and restored on a new phone, the iPhone app, or a cleared browser. | Commit diff (`myBadgeIds`, `bdg`). |
| 11-17 | 5c9dd37 | **Premium alerts** (server): notify when a friend is online or someone is in the 1v1 queue. App reports presence (≤ every 30 min online, ≤ every 10 min queue); iPhone app shows them as phone notifications. | `player/index.ts` diff, actions `alerts` and `presence`. |

Unchanged from report 01 (context only): ranked points, blinkers, 1v1, group sesh, follows/leaderboards, Stripe Premium, camera/music light sync and session share card in the iPhone app (commit 4a76387, 11-04, predates the report), up to 3 live devices, per-profile preheat light.

Notes for the gap analysis:
- Ember Token is a Premium-granting lottery with server-held odds. Gambling-style and money-linked: D8, avoid for Terpy.
- Premium alerts need a server, accounts and presence reporting: D5.
- Weekly time-boxed badges rely on blinker/long-hit goals, Premium gating and social features: D8 conflict. Not a build candidate as written.
- Badge restore exists only because badges live server-side; not relevant offline.

---

## Issues
- `web_extract` was unavailable; I used direct HTTP GETs from Python.
- No byte-level diff possible for puffsn0w (11-09 downloads mostly gone).
