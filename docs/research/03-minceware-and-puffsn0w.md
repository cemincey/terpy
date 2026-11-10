# 03 — MinceWare and puffsn0w (static analysis)

Researcher 3 of 3 · 2026-11-09 · Scope: https://minceware.cemincey23.workers.dev/ and https://puffsn0w.terpscoops.com/

## How this was done

- I downloaded both sites with curl and read the code statically. Nothing downloaded was executed. I connected to no device, logged in nowhere, and submitted no forms. The only other requests were unauthenticated GETs to see whether the APIs are live (`/api/social` on MinceWare; `/api/health`, `/api/curves`, `/api/leaderboard` on puffsn0w).
- Downloads are in `C:\Users\cemin\AppData\Local\Temp\claude\a9cfc1406fa1a066\0a8a8004-3b83-4ba1-bb7a-947959f5c70a\scratchpad\dl\minceware` and `...\scratchpad\dl\puffsn0w`.
- MinceWare ships minified Vite bundles and serves no source maps: every `.map` URL returns the SPA `index.html`. I pretty-printed the bundles with `scratchpad\tools-c\jsfmt.py` into `scratchpad\dl\minceware\_pretty\`. Line numbers written "stats L821" or "index L767" refer to those pretty-printed copies of `assets/stats-iOvZ7OCT.js` and `assets/index-Df1GfzeM.js`. Each also has a search string that works on the minified file.
- puffsn0w ships unminified, multi-file vanilla JS. `puffco-ble.js:L25` means line 25 of the downloaded file.
- Labels: **CONFIRMED** means I saw it in code (file plus search string given). **INFERRED** means reasoned from code but not proven. **[UNCONFIRMED]** means it needs a device or server to check.
- **Secrets are not reproduced here.** Both apps embed the same 16-byte Lorax handshake key. I compared the two with `tools-c\keycmp.py`, which printed only the lengths and a match result: both 16 bytes, identical. Locations:
  - MinceWare: `assets/stats-iOvZ7OCT.js`, identifier `Sn=Uint8Array.from([` (16 decimal bytes), defined right after the version-characteristic UUID constant `xn`.
  - puffsn0w: `puffco-ble.js:L25`, `const LORAX_MASTER_HANDSHAKE_KEY = new Uint8Array([` (16 hex bytes).
  - puffsn0w also has a Supabase publishable key (prefix `sb_publishable_`, about 40 chars) in `services/config.js` → `supabaseAnonKey` default. Not copied.

---

## Executive summary

1. **MinceWare is the owner's own app.** It is a Preact + @preact/signals + Vite PWA served by a Cloudflare Worker, and its manifest calls it a "Puffco Proxy controller". It talks the newer **Lorax** GATT protocol, unlocks with SHA-256 challenge-response, and works through a VFS of string paths such as `/p/app/mc`.
   - It is the most protocol-careful of the two. Every value's binary format is detected (float32 vs scaled int32 vs tick counters), every write is read back and verified, variable-length writes use a *truncate* flag, and it can pipeline commands (LIMITS opcode) and take push notifications (event characteristic `43312cd1-…`).
   - It builds real **CBOR lighting documents**: animated Proxy moods (disco, fade, spin, slide, split, plus the particle moods lava and confetti) and profile colors.
   - It ramps temperature **without flash writes** by writing the live session target and live session time.
   - It has a large lifestyle layer: strains with terpenes, stash with cost per dose, a journal with ratings, temperature suggestions, a pet "high meter", badges, and a friends leaderboard backed by `/api/*` on the Worker.
   - No local source folder was found (searched read-only, see §A.1).
2. **puffsn0w is a public third-party PWA on Vercel + Supabase.** It is branded "Puffco Jailbreak Controller" and its version is 6.0.0.
   - It uses the **same Lorax core**: the same UUIDs, handshake, framing, path set and parsing heuristics.
   - Its unique strengths are a **free-form keyframe heat-curve studio** (≤10 keyframes, 15–120 s, 350–590 °F) with QR/link sharing, and an **adaptive curve governor**. The governor drives `/p/app/thc/temp`, checks the result against the heater command `/p/app/htr/tcmd`, and falls back to the boost-override path `/p/app/tmpo`. It also keeps deep diagnostic logs, a simulator, a BLE diagnostics wizard, 4-zone brightness, vapor intensity, and 18 themes plus 12 curve themes.
   - Its protocol code takes more shortcuts. It uses float32 for values whose format varies by model, writes legacy 8-byte colors over Proxy CBOR profile colors, never sets the truncate flag, and has a CBOR codec that encodes integer map keys as strings (the codec is unused anyway). Several features exist in the client but are not wired into the UI (§B.12).
3. **Lineage.** Neither site credits anyone or links a repo. But the two share many idiosyncratic heuristics:
   - the time-unit taxonomy `u32/cs/t5/ms/f32/f32c/f32m` and its rate bands;
   - the firmware alphabet `ABCDEFGHJKMNPRTUVWXYZ`;
   - the 3×45 ms stop burst with a 2.5 s guard;
   - an identical connect and retry ladder;
   - identical decode thresholds.

   This is strong evidence of shared lineage (INFERRED). Which came first is [UNCONFIRMED]. Fingerprints for the Emberline and puffco.app researchers to cross-check are in §C.3.
4. **Neither app has a 1v1 faceoff or bot mode.** The building blocks Terpy needs for one exist across the two (draw-sensor normalization, puff counting, temperature-dip pull detection, a simple thermal simulator). See §D.

---

# A. MinceWare — https://minceware.cemincey23.workers.dev/

## A.1 What it is

| Item | Finding | Label / evidence |
|---|---|---|
| Identity | "MinceWare", manifest description "Puffco Proxy controller", `robots: noindex`, hosted on the owner's Cloudflare Workers subdomain `cemincey23` | CONFIRMED: `manifest.webmanifest`, `index.html` |
| Owner/build | The owner's project, built with Claude: an unlock error string says "…Send this message to Claude." | CONFIRMED: stats L1414, search `Send this message to Claude`. Authorship INFERRED |
| Stack | Vite (`__vite__mapDeps`, `vite:preloadError`), Preact `jsx` runtime and `render`, @preact/signals (`__$f`, `__$u` in `shouldComponentUpdate`), Lightning CSS (`--lightningcss-light` tokens) | CONFIRMED: index L1, stats L691–720, CSS |
| Bundles | `assets/index-Df1GfzeM.js` (UI, 109 KB), `assets/stats-iOvZ7OCT.js` (shared module: protocol, state and data, 110 KB; the misleading name comes from Vite chunk naming), `assets/demo-CzEzRSF2.js` (demo seed, loaded only with `?demo`), `assets/index-B8ku_2CP.css` (68 KB) | CONFIRMED |
| PWA | `sw.js` cache `mw-v1`: pages network-first, `/assets/*` and Google Fonts cache-first, Bluetooth never routed through it. Registered unless `?demo` | CONFIRMED: `sw.js`, index L3677 |
| Backend | The same Worker serves `/api/*` JSON with Bearer auth. Unauthenticated GET `/api/social`, and even `/api/nope`, return `401 {"error":"Sign in first"}`, so auth middleware runs before routing | CONFIRMED by probe. Storage (KV/D1/R2) not visible [UNCONFIRMED] |
| Local source | Read-only search for folders whose names contain "minceware": none in `OneDrive\Desktop` or `OneDrive\Documents` (recursive Glob), none in `C:\Users\cemin\Documents` (depth ≤3; the recursive Glob timed out there). `C:\Users\cemin\Desktop` and `C:\Users\cemin\source` do not exist. The vault has no "minceware" mention | CONFIRMED (negative) |
| Visual style | The default theme `studio` is light and editorial: white background, Times New Roman display serif, Schibsted Grotesk body, black accent, ember `#e8441a`. The root dark tokens use black `#000`, Bricolage Grotesque, accent `#8fd3ff`, ember `#ff6a3d`. Decorative per-theme `.scene` backgrounds (stars, sun dot, a mountain line, a perspective grid). Bottom tab bar with 7 tabs. 6 dial styles (ring, line, blocks, thermometer, liquid, gauge). 12 themes: Studio, OLED, Dark, Racer (Orbitron and Press Start 2P), Broken (VT323), Reality, Winamp, Outreach, Mala, Mono, Strain (colors from the active strain), Custom (user bg/surface/text/ember). An optional night theme switches by hour | CONFIRMED: CSS `:root{`, `[data-theme=studio]{`; stats L723–755 (`tn` list) |

## A.2 Feature inventory

| Feature | How it works | Evidence |
|---|---|---|
| Connect/reconnect | `requestDevice` (iOS: acceptAllDevices), `getDevices()` resume of `mw.lastDevice`, known-devices list (max 8), exponential reconnect 1 s→10 s | CONFIRMED: stats L1330–1446 (`pick`, `resume`, `onDisconnected`) |
| Lorax unlock | SEED (op 0) → SHA-256(key16 ‖ seed[0:16])[0:16] → UNLOCK (op 1) | CONFIRMED: stats L1079–1081 `crypto.subtle.digest`, L1426–1434 |
| Fast link | LIMITS (op 2) gives max in-flight. Pipeline window = min(4, maxInFlight), verified by 3 concurrent state reads; priority lanes now/hi/lo | CONFIRMED: stats L1261–1305 (`ei` class), L1481–1509 |
| Live push (experimental, off by default) | Event characteristic `43312cd1-…`: OPEN/WATCH handles for state, temp and inhale; ACK batching | CONFIRMED: stats L1063–1078, L1523–1563 |
| Heat start/stop/boost | `/p/app/mc` ← [7] / [8] / [9]. Hold 700 ms to start. Stop is a 3× burst | CONFIRMED: stats L824, L1683–1722 |
| Safety | 600 °F cutoff, 4 s stale-temp stop, target-over-limit stop, start interlocks (state, 480 °F chamber, 12 % battery), boost interlocks vs the user warn temp | CONFIRMED: stats L720–722 (`F={minF:350,…}`), L1663–1704 |
| Profiles (4 slots) | Read name/temp/time/boost/color; edit temp, time, name (≤16), boost and color with verify; select; long-press to rename; queue up to 8 "up next" | CONFIRMED: stats L1569–1606, L1727–1778; index L367–390, L476–491 |
| Timer-unit learning | Detects the profile-time unit (`u32/cs/t5/ms/f32/f32c/f32m`) from profile bytes or by timing `/p/app/stat/elap`; cached per device (`mw.tfmt.<id>`) | CONFIRMED: stats L1007–1042, L1613–1632 |
| Heat ramp | Parametric shapes (terp, rise, banger, finish, match, custom) × intensity, executed via live target + live time (no profile flash write); shareable `#ramp=` links; ramp library | CONFIRMED: stats L1952–2177 |
| Presets | Concentrate type × size, pearls add time, per-user tunes. Loads into **profile 4** (slot index 3). Stock/community preset list | CONFIRMED: stats L1991–2068; index L981–1005 |
| Strains | About 150 strains with terpenes and colors, custom strains, favorites, terp/high/clouds temperature plans, "mine" overrides | CONFIRMED: stats L2178–2374 |
| Stash | Items (name, type, grams, cost); cost per dose; auto-deduct per dose; low-stock toast below 0.3 g; auto-load strain settings | CONFIRMED: stats L2375–2457 |
| Session log | Auto-logs each heat session (peak, curve, battery before/after, puffs, hard pulls, strain), rating flavor/clouds 1–5, notes, photo, CSV export, PNG share card | CONFIRMED: stats L2470–2536; index L3012–3030, L3206–3209 |
| Gamification | High meter with 3 pets (Towel, Pup, Mask), 7 badges, streak, 12-week heatmap, hour histogram, friends leaderboard | CONFIRMED: stats L1197–1240; index L492–503, L3181–3205, L3291–3466 |
| Coaching | Dab coach text, draw meter, too-hard-pull warning with vibration, chime on ready, screen wake lock | CONFIRMED: index L413–451, L936–938; stats L2458–2469 |
| Habits | Time-of-day preset plans, daily cap, tolerance break, cleaning reminder every N dabs, "Reclaim pass" after a hot dab | CONFIRMED: index L390–495, L899–935 |
| Lights | Lantern on/off, 10 looks, single color, brightness, moods (Proxy), tempo, density, react-to-inhale, sunset timer, react-to-music (microphone), stealth | CONFIRMED: index L2668–2933; stats L1891–1951 |
| Device care | Fault log with 18 decoded codes, coil resistance vs baseline, battery capacity/resistance/voltage trends, charge limit, low-battery warning, clock sync, trip counter, rename, forget pairings, restore original profiles, raw path reader | CONFIRMED: stats L830–838, L1779–1890; index L2081–2107, L2351–2370, L2569–2647 |
| Backup | Exports every `mw.*` localStorage key to `minceware-YYYY-MM-DD.json` (`{app:'minceware',v:1,at,data}`) and restores it | CONFIRMED: index L2037–2080 |
| Shortcuts | `?tab=`, `?ramp=<saved name>`, `?strain=`, `?profile=1..4` select things but never start heating; `#ramp=<base64url JSON>` imports a ramp | CONFIRMED: index L3498–3516; stats L2120–2133 |
| Demo | `?demo` (static seeded state, persistence disabled), `?demo=heat` (shows a heating session) | CONFIRMED: `demo-CzEzRSF2.js`; stats L732–737 |

## A.3 Screens and UX flow (CONFIRMED: index L3498–3610, `ca` tab map)

- **Shell:** a header shows the device name or "MinceWare" and a battery pill (%, ⚡ when charging, "full in Xh Ym"). A "Reconnecting to …" banner, a toast stack, an error boundary per tab ("This tab hit an error … Try again"), and a `beforeunload` guard while heating.
- **Home**
  - Disconnected: a dial placeholder and a **Connect** button.
  - Idle: a draggable dial sets the active profile temperature on release, with a confirm above the warn temp. Ticks run from minF to maxF. Chamber readout. A session-time stepper (±5 s, debounced 700 ms) appears only after the timer unit is learned. Profile tiles: tap to select, long-press 550 ms to rename. **Hold to start**. A rating card for the last session. Cards for the cleaning reminder, the reclaim pass and the up-next queue.
  - Heating: the dial shows live temp, fill and target. State text (e.g., "Ready, take your hit"). Coach line, draw meter with the pull-warn marker, time left, profile name, **Boost** (hidden while ramping) and **Stop**.
- **Profiles:** list of the 4 slots with Queue, Rename and Edit. The editor covers name, temperature, time, boost (°F, s), a color picker (Proxy) with live preview, and stock/community presets ("Use").
- **Strains:** search, kind filter (all/indica/hybrid/sativa), terp filter, favorites. The strain card shows terp/high/clouds plans. Custom strains. Stash management (grams, cost, grams per medium dab, auto-load).
- **Ramp:** base temp, length, intensity, shape (start, end, hold first, smooth or linear), a concentrate selector for "match", a curve preview, start/stop, save to library, share link, and "Shape from last session".
- **Lights:** lantern on/off, Looks, Custom (single color, brightness), Motion (mood chips, tempo, density, react to inhale; Proxy only), Effects (sunset 15/30/60 min, react to music).
- **Social:**
  - Leaderboard (day/week/month): requires an account.
  - Friends: request, accept, decline, remove.
  - You: account, sign out, delete account, then the history block (pet, last 8 sessions, heatmap, hours, badges, CSV).
- **Settings:** theme, accent, units, night theme hours, accent follows profile, larger text, pet on Home, dial style, warn above / never exceed (°F), shortcuts, backup and restore, then device, health, diagnostics and link sections (§A.8).

## A.4 BLE / device protocol

### A.4.1 Scan filters (CONFIRMED: stats L1330–1346, `ai=/iPhone|iPad|iPod/i`)
- **iOS (Bluefy):** `{acceptAllDevices:true, optionalServices:[Lorax]}`. Web Bluetooth name/service filters are unreliable there.
- **Other platforms:** `filters:[{services:[Lorax]}, {namePrefix:'Puffco'}, {namePrefix:'Peak'}, {namePrefix:'PEAK'}, {namePrefix:'Proxy'}, {namePrefix:'PROXY'}]`, `optionalServices:[Lorax]`.
- If the browser blocks Bluetooth (`/messageHandlers/`), the app tells the user to open it in Bluefy.

### A.4.2 UUIDs (CONFIRMED: stats L821, L1063)
| Role | UUID | Properties used |
|---|---|---|
| Lorax primary service | `e276967f-ea8a-478a-a92e-d78f5dd15dd5` | — |
| Command (write) | `60133d5c-5727-4f2c-9697-d842c5292a3c` | `writeValueWithoutResponse`, falling back to `writeValue` on error (`noWwr`) |
| Reply (notify) | `8dc5ec05-8f7d-45ad-99db-3fbde65dbd9c` | `startNotifications` |
| Version (read) | `05434bca-cc7f-4ef6-bbb3-b1c520b9800c` | read once after connect, errors ignored (likely triggers OS pairing: INFERRED) |
| Event (notify) | `43312cd1-7d34-46ce-a7d3-0a98fd9b4cb8` | push/watch events, only when "Live push" is on |

### A.4.3 Framing and opcodes (CONFIRMED: stats L1045–1065, `lr(`, `ur(`, `dr(`, `pr(`, `hr={ACK:3`)
- **Command frame:** `[seq u16 LE][opcode u8][payload…]`. Seq increments with wrap and skips 0 (`seq+1&65535||1`).
- **Reply notification:** `[seq u16 LE][status u8][data…]`. Status 0 means OK. Replies are matched to pending requests by seq. The default timeout is 3000 ms.

| Opcode | MinceWare name | Payload | Reply data |
|---|---|---|---|
| 0x00 | SEED | — | ≥16-byte seed |
| 0x01 | UNLOCK | 16-byte token | — |
| 0x02 | LIMITS | — | `[maxPayload u16][maxOpenFiles u16][maxInFlight u16]` (all LE) |
| 0x03 | ACK (event acks) | repeated `[seq u16][opcode u8]` (≤60 entries per ACK, sent 30 ms after the last event) | — |
| 0x10 | READ | `[offset u16 = 0][maxLen u16 LE][path UTF-8]` (no terminator) | value bytes |
| 0x11 | WRITE | `[offset u16 = 0][flags u8][path UTF-8][0x00][value…]` | — |
| 0x20 | OPEN (watch handle) | `[flags u8 = 0][path UTF-8]` | `[handle u16]` |
| 0x23 | WATCH | `[handle u16][250 u16][400 u16 (=500 ms/1.25)][0 u16][size u16]`; field meanings [UNCONFIRMED] | — |
| 0x24 | UNWATCH | (declared, not used) | — |
| 0x26 | CLOSE | `[handle u16]` | — |

- **WRITE flags:** `create=1, exclude=2, truncate=4`. MinceWare sets **truncate** for variable-length values: names, CBOR color and mood docs, preview, restore (CONFIRMED: stats L1057–1059, `write(e,t,n)` → `n?fr.truncate:0`).
- **Event notification** on `43312cd1`: `[seq u16][opcode u8][body]`. Opcode 0 carries repeated `{handle u16, len u8, value[len]}`. Opcode 1 or 2 carries a list of pruned handles (u16 each). Watched values are trusted as "fresh" for 800 ms (CONFIRMED: stats L1066–1078, L1540–1563).
- **Conflict:** puffsn0w declares 0x20 = READ, 0x21 = WRITE, 0x30 = WATCH, 0x31 = UNWATCH but never uses them (§B.4). Treat both maps as [UNCONFIRMED] until checked against the official app or a device.

### A.4.4 Path table (CONFIRMED: stats L825–826, object `U={state:`/p/app/stat/id`…`; decoders L827–1140)
Unit notes: "°C f32|i10" means float32 °C **or** int32 tenths of °C, detected per device. G(x, scale, range) is the dual-format detector in §A.4.5. All multi-byte values are little-endian.

| Name | Path | Type / encoding | Unit / range | R/W | Meaning |
|---|---|---|---|---|---|
| state | `/p/app/stat/id` | u8 enum | §A.6 | R (watch) | operating state |
| temp | `/p/app/htr/temp` (fallback `/p/htr/temp`) | °C f32 (−80…520) or i32/10 (\|i\|≤6000) | °C | R (watch) | chamber temperature |
| target | `/p/app/htr/ttag` | °C f32 (150…400) or i32/10 (1500…4000) | °C | R | session target |
| elapsed | `/p/app/stat/elap` | u32 or f32 in the device's time unit | s after unit decode | R | session clock (also used to time the unit) |
| total | `/p/app/stat/tott` | same | s | R | session length |
| battery | `/p/bat/soc` | f32 (0–1 or 0–100), or int (0–100 / ×10 / ×100), or u8 | % | R | state of charge |
| charging | `/p/bat/chg/stat` | u8; **≤1 means charging** | — | R | charge status |
| dabs | `/p/app/odom/0/nc` (12 B; fallback `/p/app/info/dtot` 4 B) | f32 or u32 (<5e6) | count | R | lifetime dabs |
| mode | `/p/app/mc` | u8 | 7 start, 8 stop, 9 boost | W | mode command |
| profile | `/p/app/hcs` | u8 | 0–3 | R/W | active profile |
| name | `/u/sys/name` | UTF-8 (≤16 written, 32 read) | — | R/W (truncate) | device name |
| fw | `/p/sys/fw/ver` | u8 → letters (§A.10) | — | R | firmware letter code |
| prflName(N) | `/u/app/hc/N/name` | UTF-8 ≤16 | — | R/W (truncate) | profile name |
| prflTemp(N) | `/u/app/hc/N/temp` | °C f32 or i32/10 | 350–590 °F (app limit) | R/W | profile temperature |
| prflTime(N) | `/u/app/hc/N/time` | learned unit (u32 ×1/×100/×200/×1000, or f32 ×1/×100/×1000) | 15–120 s | R/W | profile duration |
| prflColor(N) | `/u/app/hc/N/colr` | Proxy: CBOR doc (first byte 0xA0–0xBF); legacy 8 bytes otherwise | — | R/W (truncate) | profile LED color |
| prflBoostTemp(N) | `/u/app/hc/N/btmp` | G(·,10, 0–60) → i32/10 or f32 | °C delta | R/W | boost temperature delta |
| prflBoostTime(N) | `/u/app/hc/N/btim` | G(·,200, 0–120) → i32/200 (t5) or f32 | s | R/W | boost duration |
| liveTarget | `/p/app/thc/temp` | °C f32 or i32/10 (format read from the device first) | °C | R/W | running-session target (no flash) |
| liveTime | `/p/app/thc/time` | learned time unit | s (15–120) | R/W | running-session duration |
| lantern | `/p/app/ltrn/cmd` | u8 0/1 | — | R/W | lantern on/off |
| lanternColor | `/p/app/ltrn/colr` | Proxy: CBOR doc; else 8 bytes `[R,G,B,0,mode,0,0,0]` | — | W (truncate) | lantern color/mood |
| lanternTime | `/p/app/ltrn/time` | f32 s, or t5 (u32 ×200) on Proxy | s | R/W | lantern auto-off timer (app sets 7200) |
| lanternBright | `/u/app/ui/lbrt` | 1 byte, or 4 bytes `[v,0,0,0]` | 5–255 | R/W | lantern brightness (see conflict in §B.5) |
| stealth | `/u/app/ui/stlm` | u8 0/1 | — | R/W | LEDs dark while heating |
| previewColor | `/p/app/led/pclr` | CBOR static doc | — | W (truncate) | live color preview (Proxy) |
| inhaleFrac | `/p/app/led/dif` | G(·,4096, −0.5…8) | raw draw | R (watch) | **draw sensor** |
| inhaleAlpha | `/p/app/led/dia` | — | — | declared, unused | — |
| chamber | `/p/htr/chmt` | u8 | 0 none, 1 Peak Pro original, 2 3D XL, 3 3D, 4 Proxy (5 = Proxy variant: INFERRED) | R | chamber type |
| coilOhm / coilBaseOhm | `/p/htr/res`, `/p/htr/bres` | G(·,1e4, 0.05–5) | Ω | R | coil resistance now / baseline |
| heaterW | `/p/htr/pwr` | — | — | declared, unused | — |
| battTemp | `/p/bat/temp` | G(·,10, −20–80) | °C | R | battery temperature |
| battCap / battImp / battVolt | `/p/bat/cap`, `/p/bat/imp`, `/p/bat/volt` | G scale 1e3 (0–20), 1e4 (0–2), 1e3 (2.5–4.5) | cap unit [UNCONFIRMED], Ω, V | R | battery health |
| chargeEta | `/p/bat/chg/etf` | i32 −1 = none, else G(·,200, 0–21600) | s | R | time to full |
| chargeLimit | `/u/bat/msoc` | G(·,100, 50–100) | % | R/W | max state of charge (UI offers 80/90/100) |
| lowBattWarn | `/u/app/lbws` | G(·,100, 1–50) | % | R/W | low-battery warning (UI 10/15/20) |
| dabsPerDay / dabsLeft | `/p/app/info/dpd`, `/p/app/info/drem` | G(·,256) | count | R | device estimates |
| tripDabs / tripTime | `/p/app/odom/1/nc`, `/p/app/odom/1/tm` | u32 | count, s | R/W (reset with 0) | trip odometer |
| totalTime | `/p/app/odom/0/tm` | u32 | s | R | lifetime heat time |
| clock | `/p/sys/time` | u32 epoch s | — | R/W | device clock |
| uptime | `/p/sys/uptm` | u32 | s | R | uptime |
| mfgDate / birthday | `/p/sys/mfgd`, `/u/sys/bday` | u32 epoch s | — | R | made / first-use dates |
| model / hwRev / serial | `/p/sys/hw/mdcd`, `/p/sys/hw/ver`, `/p/sys/hw/ser` | u32, u32, UTF-8 | — | R | identity |
| delBonds | `/p/app/bt/delb` | u8 1 | — | W | forget all pairings |
| fault log | `/p/logv/flt/begn`, `…/end`, `…/sel` (W u32 index), `…/curr`, `…/entr` (64 B: `[epoch u32][code u8]…`) | — | — | R/W | fault history |

### A.4.5 Value-format detection (port these; CONFIRMED: stats L839–1140)
- **G(bytes, scale, plausible):** needs 4 bytes. Compute int = i32/scale and float = f32. If the raw int is 0, return 0 as i32. Prefer whichever single interpretation is plausible; return null if both or neither are. Writes go back in the detected format (`On()`), followed by a read-back tolerance check (`writeScaled`).
- **Temperature (wr):** f32 if finite and −80…520 and not tiny (\|f\|<0.001 rejected); else i32/10 if \|i\| ≤ 6000.
- **Profile temperature (Tr):** f32 in 150…400 → `f32`; i32 in 1500…4000 → `i10`; otherwise null.
- **Time units:** `Zn={u32:1, cs:100, t5:200, ms:1000}` (u32 counters) and `Qn={f32:1, f32c:100, f32m:1000}` (float).
  - `er(bytes)` lists every unit that maps the bytes to 10–180 s. `tr(list)` keeps the intersection across the 4 profiles if exactly one unit remains.
  - Otherwise `calibrate()` times `/p/app/stat/elap`: two samples ≥5 s apart within 15 s. Rate bands: 0.6–1.6 → ×1, 70–140 → ×100, 150–280 → ×200, 700–1400 → ×1000. The result must also be allowed by the profiles.
  - The unit is saved as `mw.tfmt.<deviceId>`. On Proxy, if any profile fits `t5`, `t5` is chosen.
- **Battery (Dr) and dabs (Or):** multi-heuristic decoders (§B.4.5 has the identical puffsn0w versions).

### A.4.6 Step sequences (CONFIRMED: stats L1391–1425, L1649–1722)
1. **Connect and auth**
   - `gatt.connect()`: up to 3 tries, waiting 700·n ms between them.
   - `getPrimaryService(Lorax)`: 2 tries, 600 ms apart.
   - Get the command and reply characteristics. Read the version characteristic, ignoring errors.
   - Subscribe to the reply characteristic, then wait 80 ms.
   - Unlock: SEED, compute the token, UNLOCK.
   - Read state (1 byte). If nothing comes back: wait 700 ms, restart notifications, unlock again if the first unlock failed, read state again. Still nothing → throw a descriptive error.
   - `negotiate()` (LIMITS and pipeline check), then `startPush()` if enabled.
   - Mark connected and start the loop.
   - `readInfo()`: firmware (1 byte), name (32), chamber (1), profile 0 color (8, used for Proxy detection).
   - `readProfileBasics()`: name 32, temp 4, time 4 for each of the 4 slots, plus the active slot.
   - Remember the device. `backupOnce()` copies the raw name/temp/time/color of all 4 slots into `mw.backup.<id>` the first time.
   - `fillIn()`: boost and colors, vitals, extras, passport, then a clock sync if the clock is off by ≥60 s.
2. **Read loop**
   - Each tick reads state (1), temp (4), target (4, every 4th tick), inhale (4), elapsed (4) and total (4).
   - Period: 200 ms while heating with pipelining (250 ms without), 700 ms idle.
   - Vitals every 15 s and extras every 10 min, both only when idle. A session ending triggers an immediate refresh.
3. **Start**
   - Interlocks: not cooldown, error, off or booting; temp already seen; chamber ≤480 °F; battery ≥12 % or charging.
   - Set the UI optimistically to preheat, then write `/p/app/mc` ← `[7]`. If refused, revert.
4. **Stop:** set `stopGuardUntil = now + 2500 ms` so heating states are ignored briefly. Write `[8]` three times, 45 ms apart. If none succeed: "Press the button on the device."
5. **Boost:** only while heating, and only if target + boost delta ≤ the user warn temp. Write `[9]`.
6. **Write a profile**
   - Interlocks: not in a session; chamber ≤480 °F.
   - Temp: needs a known format. Write `Er(°C, fmt)`, read back, accept within 0.6 °C.
   - Time: needs the learned unit. 15–120 s, write, read back, accept within 0.5 s.
   - Name: trim to ≤16, write with truncate, read back, require an exact match.
   - Color (Proxy): CBOR doc with truncate, then a byte-exact read-back.
   - Boost: 0–40 °F, 0–60 s, base + delta ≤ limit, written in the detected formats with verify.
7. **Change lighting:** §A.5.

## A.5 Lighting (CONFIRMED: stats L893–1006, L1891–1951; index L2668–2933)
- **Legacy 8-byte format** (non-Proxy lantern): `[R, G, B, 0, mode, 0, 0, 0]` with mode `static 1, breathing 5, rising 6, circling 7, circlingSlow 21 (0x15)` (stats L1001–1006, `Yn=`).
- **CBOR encoder** (`An`/`jn`): integers only. Byte strings are type 2, arrays type 4, maps type 5 with **integer keys**, and JS `Map` keeps insertion order. Lengths go up to 32 bits.
- **Static or gradient color doc** (`Pn`): `Map{0: Map{0: 0, 1: P}}`. P is a map with these keys:
  - `0: 255` (probably brightness or alpha: INFERRED)
  - `1: round(speed·16)`; optional `8: round(speedDi0·16)` and `9: round(speedDi1·16)`
  - `2: anim`, `3: plNum`, `4: plDenom`
  - `5: offset[12]`
  - `6: bytes(R,G,B…)`
  - `7: colorLen`
  - optional `10: round(diFrac·256)` (react to inhale)
- **Static colors** (`Fn`) take up to 6 colors: speed 64, anim 1, plNum 0, plDenom 1, `colorLen 32`, and offset `Nn[n−1]` from this table:
  - `[0×12]`
  - `[0,0,0,0,65536,4096,4096,4096,4096,4096,65536,0]`
  - `[0,0,65536,4096,4096,4096,65536,8192,8192,8192,65536,0]`
  - `[0,0,0,4096,4096,4096,8192,8192,8192,12288,12288,12288]`
  - `[0,0,4096,4096,8192,8192,12288,12288,12288,16384,16384,0]`
  - `[0,0,4096,4096,8192,8192,12288,12288,16384,16384,20480,20480]`
  - 12 entries per row, likely one per LED (INFERRED).
- **Moods** (`Vn`). Minimum colors: disco 2, fade 2, spin 1, slide 2, split 2, lava 2, confetti 2.
  - Shared values: `o = clamp(tempo)²·480`, gradient length `s = 5·nColors`, `speedDi1 = min(2·speed, 255)`, `speedDi0 = speedDi1/8`.
  - The gradient `Ln(colors, s, hold)` smoothstep-interpolates between neighbouring colors, wrapping around, with an optional hold fraction.
  - **disco:** speed `o>0 ? round(o/3) : 64`, anim 1, plNum 0, plDenom `o>0 ? 0 : 1`, offset `Rn·n` where `Rn=[18773,17067,15360,13653,11947,10240,8533,6827,5120,3413,1707,0]`.
  - **fade:** speed `round(o/3)`, plDenom 0, zero offsets, gradient hold 0.3.
  - **spin:** speed `min(round(o·256/480), 255)`, **anim 7**, plNum 1, plDenom = nColors, zero offsets, hold 0.3.
  - **slide:** like disco, with offset `zn=[5973,10240,14507,18087,20480,18087,14507,10240,5973,2393,0,2393]`.
  - **split:** like disco, with offset `Bn[n]` (n = 2…6):
    - `2:[7680,0,7680,15360,[23040,160,7680,160],0,33280,25600,33280,0,[23040,160,7680,160],15360]`
    - `3:[7680,0,7680,15360,[23040,160,7680,160],0,53760,46080,53760,0,[23040,160,7680,160],15360]`
    - `4:[7680,0,7680,15360,[23040,160,69120,160],61440,53760,46080,53760,61440,[23040,160,69120,160],15360]`
    - `5:[7680,0,7680,15360,[23040,160,7680,160],0,74240,66560,74240,0,[23040,160,7680,160],15360]`
    - `6:[7680,0,7680,15360,[23040,160,89600,160],81920,74240,66560,74240,81920,[23040,160,89600,160],15360]`
    - The nested arrays are probably per-LED keyframes (INFERRED).
- **Particle moods (lava, confetti)** (`Jn`): `Map{0: Map{0: 2, 1: L}}`.
  - L is `{0: Gn(A), 1: Gn(B), 2: Gn(C), 3: colorBytes, 4: inhale ? 256 : 0, 5: −4096, 6: 4096, 7: 1}`. What the three states A/B/C mean is [UNCONFIRMED]; perhaps idle, heat and draw.
  - Each `Gn` is a 16-key physics map. Fixed-point scales: positions ×16384, force-curve pairs `[x·16384, y·512]`, ratios ×256, times ×32768, velocities ×4096.
    - keys 0–3: const and brownian X/Y force curves
    - 4: viscosity
    - 5: spawn map (y range, radius range, period, attack, optional velocity range)
    - 6: two terminal (boundary) maps (elasticity, explode probability, peak radius scale, attack and decay times)
    - 7: background brightness
    - 8: softness
    - 9: toon
    - 10: radius scale
    - 11: repulsion
    - 12: min particle count
    - 13: max particle count
    - 14: decay
    - 15: color-by-Y
  - Density and tempo drive particle counts, radii and periods: lava qty `1+4e`, confetti `2+8e`.
  - **Port `Jn()` from the stats chunk verbatim.** It is the owner's own code.
- **Proxy detection affects lighting:** moods, profile colors and preview are Proxy-only. Lantern color uses `Fn` (CBOR) on Proxy and the 8-byte format elsewhere.
- **Flows**
  - `Z(patch)`: if the lantern is off, write `ltrn/cmd [1]`, then the timer (7200 s), then brightness. Then write a still color or the mood doc to `/p/app/ltrn/colr` with truncate.
  - Brightness: UI 5–100 % → byte = clamp(round(pct/100·255), 5, 255). Read `lbrt` first; if it returned 1 byte, write 1 byte; if 4, write `[v,0,0,0]`; any other length is refused. Then a byte-exact read-back (stats L1945–1950).
  - Sliders are coalesced with a single pending job and ≥100 ms spacing.
- **Effects**
  - **Sunset:** every 30 s, brightness = `start·(1−progress)` (floor 5); at the end, lantern off.
  - **Music:** WebAudio `AnalyserNode` (fftSize 512), at ≤ about 8 Hz. Level = mean(bins)/255 against a slowly decaying peak (×0.995). The spectral centroid times 3 picks a position along the look's colors, and brightness = 0.15 + 0.85 × level. Each frame is one static color write, skipped while the previous write is pending.
- **Looks** (10): Ember `#ff3d00,#ff8a00` · Glacier `#7fd4ff,#e8f7ff` · Amethyst `#7b2cff,#c18cff` · Jade `#00c389,#7dffcf` · Sunset `#ff4e50,#ff9f43,#ffd166` · Rose quartz `#ff7aa8,#ffd1e1` · Golden hour `#ffb000,#ff6a00` · Deep sea `#0033ff,#00b4ff,#00ffd5` · Aurora `#00ff9c,#00c3ff,#8a3dff` · Moonlight `#e8ecff`.
- **Stealth:** `/u/app/ui/stlm` 0/1 with read-back. **Profile colors** are set from the profile Edit screen, with a live preview through `/p/app/led/pclr`.

## A.6 Heat control
- **States** (`or`): 0 idle, 1 off, 2 booting, 3 sleep, 5 idle, 6 select, 7 preheat, 8 active, 9 fade, 10 ready, 11 cooldown, 12 error, 13 idle. Heating means preheat, active, ready or fade (CONFIRMED: stats L1043–1045). State 4 is undefined in both apps.
- **Limits** (`F`): minF 350, maxF 590, cutoffF 600, minTime 15 s, maxTime 120 s, hot-chamber 480 °F, minBattery 12 %, stale 4 s, hold-to-start 700 ms. The user can lower maxF and set a warnF (default 560).
- **Emergency stop** (at most once per 3 s): chamber ≥600 °F, no temperature for >4 s while heating, or device target > min(590, user max) + 5 °F. It stops, vibrates and toasts (CONFIRMED: stats L1663–1667, L1716–1722).
- **Timers:** time left = total − elapsed in the learned unit. Progress = elapsed/total via `kr()`, which needs no unit.
- **Presets** (`gi`, `_i`, `vi`):
  - Base temperatures: rosin 480, resin 500, badder 510, distillate 520 (potency 1.15), shatter 530, diamonds 560 (potency 1.3) °F.
  - Sizes: small 30 s / dose 0.6; medium 45 s / 1.0; large 60 s, +10 °F, dose 1.5.
  - Pearls add 0, 5, 10 or 15 s.
  - A preset loads into profile 4 (index 3) as `"<Type> <S|M|L>"` (≤16 chars) and selects it. Above warnF it asks for confirmation; above max it is refused.
  - Stock/community list (`yr`): Proxy Low 490/30, Medium 510/30, High 525/30, Peak 560/30, Peak Pro High 530/30, Peak Pro Peak 545/30, Flavor 500/45, Clouds 540/40, Cold rosin 450/60, Sauce 530/45, Diamond melt 560/45, Classic Peak 500/30.
- **Ramping** (stats L1952–2177). Helpers: `lerp`, smoothstep `x²(3−2x)`, and `hold(p,h) = p≤h ? 0 : (p−h)/(1−h)`. Offsets in °F against progress p:
  - terp `lerp(−40, +10, smooth(hold(p, .25)))`
  - rise `lerp(−20, +40, p)`
  - banger `−60 + 100·(e^{−3p} − e^{−3})/(1 − e^{−3})`, i.e. +40 down to −60
  - finish `lerp(0, 50, hold(p, .75))`
  - match, by concentrate: rosin `lerp(−30, 0, smooth(hold(p, .3)))`; resin and badder `lerp(−15, 15, p)`; distillate `lerp(0, 20, hold(p, .75))`; shatter `lerp(−10, 25, p)`; diamonds `lerp(15, 40, smooth(p))`
  - custom `lerp(start, end, shape(hold(p, hold%)))`, with start and end within ±60 and hold 0–90 %
  - Target = `clamp(round(base + intensity·offset), 350, min(warnF, maxF, 590))`, intensity 0.5–1.5. Length is 15–120 s plus pearls.
  - Execution (`startRampSession`):
    - Send mode start.
    - Read the `/p/app/thc/temp` format (≤4 tries, 150 ms apart).
    - Write the start temperature and verify within ±1.5 °F.
    - `setLiveTime()` writes `/p/app/thc/time` in the learned unit, only if the current bytes fit that unit; verify ±0.5 s, else restore the original bytes.
    - An effect then rewrites the live target whenever the computed value moves ≥2 °F (`Ni=2`) during active or ready.
    - If a write is refused, ramping stops but the session continues. If Bluetooth drops, ramping stops and the device finishes the session on its own.
  - "Shape from last session" (`zi`): base = round5(target °F); start = curve sample at 35 % − base; end = sample at 95 % − base; both rounded to 5 and clamped ±60.

## A.7 Scoring / gamification (formulas as implemented)

**Inhale normalization** (`$r`, stats L1241–1260). Input: raw draw `/p/app/led/dif` decoded with G(·, 4096).
- Baseline `n`: n = t if n is null or t < n; otherwise n = min(t, n + 0.01·Δt_s), so it drifts up by 0.01 per second.
- `span = max(0.04, P90(peaks)·1.15)`, or 0.25 until 3 peaks are known.
- With `l = t − n`: a pull starts when `l > 0.3·span` and ends when `l < 0.12·span`. Each pull's peak is pushed to a 30-entry history, persisted in `mw.inhalePeaks`.
- Output: `clamp(l/span, 0, 1)`.

**Other stats**

| Stat | Inputs | Formula / logic |
|---|---|---|
| Puff count | normalized inhale | hysteresis counter: count when the value is ≥0.35 after having dropped ≤0.15 (`Pr(.35,.15)`) |
| Too-hard pull | normalized inhale, `pullWarn` ∈ {off, 0.85 easy, 0.75 normal, 0.6 strict} | above threshold for ≥600 ms while heating → warning text, `vibrate([80,60,80])`, hardPulls++ |
| High meter (pet) | session doses | sum of `dose` over the current chain of sessions, each ≤20 min after the previous and the last ≤20 min ago; `level = min(1, Σdose/5)`; dose = type potency × size dose (ramp: potency; default 1); 5 mood strings per pet chosen by `floor(level·5)` |
| Badges | sessions | first (≥1), 25, 100, 500 sessions; 7-day streak; 10 rated; 5 notes |
| Streak | session days | consecutive days with ≥1 session, counting back from today (or from yesterday if today is empty) |
| Temperature suggestion (`zr`) | the last 20 rated sessions for a key (preset type, profile, or strain), ≥3 needed | score = (flavor + clouds)/2; o = mean target °F of sessions scoring ≥ best − 0.5; c = mean flavor − mean clouds over the last 5; lean −10 if c ≤ −1.5, +10 if c ≥ +1.5; suggestion = round5(o + lean), shown only if it differs from the current value by ≥5 |
| Strain plans (`ga`) | terps (top 3), kind, concentrate base | lean = Σ leanF[terp_i]·[0.5, 0.3, 0.2] (leanF: pinene −15, limonene −10, terpinolene −10, ocimene −10, myrcene −5, humulene 0, caryophyllene +5, linalool +5); floor by concentrate: rosin 440, resin 450, badder 460, distillate 490, shatter 480, diamonds 510. Terps = base − 25 + 1.5·lean, time +10 s. High = base + 10 + (indica +10, sativa −5) + 0.75·lean, same time. Clouds = base + 45 + (lean > 0 ? 5 : 0), time −5 s. All round5, clamped [floor, max], kept strictly increasing |
| Battery per dab | batt0 − batt1 over the last 30 sessions (0 < Δ < 30), ≥2 needed | perDab = mean; dabsLeft = floor(battery%/perDab) |
| Cost per dose | stash item | cost/startGrams × gramsPerDose × dose |
| Coil health | `/p/htr/res` vs `/p/htr/bres`, logged daily when the chamber is ≤45 °C and not heating (`mw.health`, 365 days) | drift = ohm/base − 1; >0.12 → "clean, replace if needed"; >0.06 → "watch"; else OK |
| Battery capacity trend | `/p/bat/cap` daily | latest / first × 100 % |
| Heatmap / hours | session timestamps | 12 weeks × 7 days of counts; histogram over 24 hours |
| Leaderboard | server | friends ranked by day, week or month counts; shows lifetime and per-day |

## A.8 Settings, device care, maintenance (CONFIRMED: index L2109–2660)

- **Device section**
  - Rename: reads first and rolls back on mismatch.
  - Firmware letters.
  - Stealth.
  - Charge limit 80/90/100 % ("Stopping at 80–90 % slows battery wear").
  - Battery temperature.
  - Low-battery warning 10/15/20 %.
  - Trip counter with reset.
  - Clock sync on connect.
  - Fast link toggle; Live push toggle (experimental).
  - Lifetime dabs.
  - "Restore original profiles": writes the first-connect raw backup back byte-for-byte with verify.
  - Disconnect.
  - Forget pairings (`/p/app/bt/delb`, then also forget the device in Bluefy).
  - "Advanced: read a device path" (hex dump of any path).
  - Keep screen on; chime when ready (660 then 880 Hz); time-of-day presets; daily limit; tolerance break; cleaning reminder (default every 20 dabs, 0–200); dab coach; too-hard-pull warning.
- **Device info:** serial, model code, made, birthday, up-for, lifetime heat time, chamber, and a known-device switcher.
- **Health:** coil Ω and status, battery capacity %, battery resistance mΩ, voltage.
- **Diagnostics:** fault log (last 20, codes 0–17 with plain-English fixes; stats L830–832 `En=`) and the raw draw sensor reading. Selecting an entry polls `/curr` up to 6×80 ms.
  - Fault codes: 0 low battery capacity, 1 charge temperature stop, 2 battery fault at start, 3 heater current-sense fault, 4 heater short, 5 heater open, 6 temperature erratic, 7 temperature lost, 8 safety thermal limit, 9 low battery voltage, 10 high battery temperature, 11 BT bonding failed, 12 system reset, 13 clock adjustment, 14 crash dump, 15 heater dump, 16 heater driver short, 17 BT UART fault.
- **Link stats:** pipeline window, RTT (exponential moving average with α 0.1), time to ready, and notes such as "Fast link paused: …".

## A.9 Network, backend, storage
- **Worker API** (index L3213–3283, `fetch(\`/api/${e}\``). JSON bodies, `Authorization: Bearer <token>`.

| Route | Method | Body | Response |
|---|---|---|---|
| `/api/register` | POST | `{name, password, adult}` (UI: username 3–20, password ≥8, 21+ checkbox, no email) | `{token, name}` |
| `/api/login` | POST | `{name, password}` | `{token, name}` |
| `/api/logout` | POST | `{}` | — |
| `/api/delete` | POST | `{confirm: <username lowercased>}` | — |
| `/api/friends/{request\|accept\|remove}` | POST | `{name}` | social payload |
| `/api/sync` | POST | `{at: [last ≤500 session timestamps], lifetime}` (debounced 3 s after a session change) | social payload |
| `/api/social` | GET (polled every 60 s while open) | — | `{rows:[{name, me, day, week, month, lifetime, perDay}], incoming:[names], outgoing:[names]}` |

  - A 401 clears the local account. Counts are rolling 24 h / 7 d / 30 d per the UI copy. Server storage (KV, D1 or a Durable Object) is [UNCONFIRMED].
- **localStorage keys** (CONFIRMED: grep `` `mw. ``):
  - App state: `mw.settings`, `mw.themeV2`, `mw.auto`, `mw.lantern2`, `mw.ramp`, `mw.rampLib`, `mw.presetTunes`, `mw.pearls`, `mw.loadedPreset`, `mw.stash`, `mw.sessions` (≤1000; curves kept only for the last 40, photos for the last 20), `mw.health`, `mw.inhalePeaks`
  - Strains: `mw.favStrains`, `mw.customStrains`, `mw.strainTerps`, `mw.strainMine`, `mw.strainType`, `mw.strainGoal`, `mw.loadedStrain`
  - Devices: `mw.devices`, `mw.lastDevice`, `mw.tfmt.<deviceId>`, `mw.backup.<deviceId>`
  - Account: `mw.account` (`{token, name}`)
  - No IndexedDB.

## A.10 Device models and firmware
- **Proxy detection:** name matches `/prox|pivot/i`, or chamber type 4 or 5, or the profile 0 color's first byte is 0xA0–0xBF (a CBOR map header) (CONFIRMED: stats L1568).
- **Peak Pro:** heat, profiles, legacy lantern colors and device care work. Moods, profile colors and preview are Proxy-only ("Animated moods are Proxy-only so far").
- **Firmware:** `/p/sys/fw/ver` is one byte decoded in bijective base-21 over `ABCDEFGHJKMNPRTUVWXYZ` (0 → "X") (stats L1129–1133). No OTA or firmware download code.

## A.11 Reusable implementation notes (pseudocode)
```
send(op, payload, timeout=3000, lane=lo):
  queue in lane; when window allows: seq=next(); pending[seq]=resolve
  write cmdChar [seq LE16, op, payload] (without response; fall back to with response)
  on reply notify: parse seq,status,data → pending[seq](...)
  timeout: drop pending; if window>1 then window=1 ("fast link paused")
read(path,max=240)  = send(0x10, [0,0, max LE16, utf8(path)]) → data if status==0 else empty
write(path,val,trunc)= send(0x11, [0,0, trunc?4:0, utf8(path), 0x00, val], lane=now) → status==0
writeVerified(path, value, fmt, tol): write(encode(value,fmt)); v=decode(read(path)); assert |v-value|<=tol
```
- Treat a write as done only after read-back, and roll back on mismatch.
- Detect formats per value and per device, and cache them per device ID.
- Keep heat-control writes on the highest-priority lane.

## A.12 Bugs, limits, risks
- **Backup file contains the session token.** `Gr()` exports every `mw.*` key, `mw.account` included (CONFIRMED: index L2037–2046 and L3213–3218).
- The lantern brightness write `[v,0,0,0]` on a 4-byte read may zero three zones on Peak Pro if puffsn0w's 4-zone model is right (INFERRED; §B.5).
- Ramp progress depends on the device reporting both elapsed and total. If either read fails, the ramp stops updating. INFERRED (the effect waits on `Nt`).
- Session times can't be edited until a session has taught the timer unit, which is UX friction.
- Like every web app, the safety stops run in the page. Background throttling can delay them. The device's own session timer is the real backstop (INFERRED).
- The social feature stores usernames, passwords and dab counts on the server with no recovery path; this is a privacy and age-gate design question for Terpy.

---

# B. puffsn0w — https://puffsn0w.terpscoops.com/

## B.1 What it is

| Item | Finding | Evidence |
|---|---|---|
| Identity | "puffsn0w — Puffco Jailbreak Controller / Heat Curve Studio", v6.0.0. SEO-heavy page (FAQ JSON-LD). Claims "free, open-source" but has no repo link | CONFIRMED: `index.html` `<title>`, JSON-LD; `/api/health` returns `"version":"6.0.0"`; `curve-governor.js:L227` |
| Maker | meta author "puffsn0w"; subdomain of terpscoops.com; Discord invite in the footer; Bluefy App Store links. Real author [UNCONFIRMED] | CONFIRMED: `index.html` |
| Stack | Vanilla JS, about 20 script tags (no bundler, unminified, `?v=6.0/6.1`). Vercel hosting and serverless `/api`. Supabase REST. GA4 (Consent Mode v2, default denied) plus Vercel Analytics and Speed Insights. Bundled jsQR and the Kazuhiko Arase QR generator (MIT) | CONFIRMED: headers `Server: Vercel`; `index.html` L147–158; `qr-code.js` header |
| PWA | `service-worker.js` cache `puffsn0w-cache-v6.5`, network-first. Manifest `display: standalone`, portrait | CONFIRMED |
| Visual style | Dark "cyber" glass: `--bg-base #08090d`, translucent cards, amber/flame/cyan/purple accents, Outfit, JetBrains Mono and Share Tech Mono fonts, 54 `backdrop-filter` and 35 `@keyframes` rules. iPhone-style lockscreen with slide to unlock. Marquee update banner. 18 app themes (Obsidian, Frost, Solar, Cobalt, Timber, Terracotta, Vapor, Tesla, Horizon, Thunder, Sage, Dune, Lilac, Cyber, Chroma, Prism, Volt, Matcha), 12 canvas "curve themes" (Astral Comet, Cyber Synthwave, Cryo to Pyro, Hydro Percolator, Tesla Arc, Molten Magma, Terp Vine, Star Constellation, Ember & Haze, CAD Blueprint, Neon Prism, plus default) and dial skins | CONFIRMED: `styles.css :root`, `services/theme-engine.js`, `services/curve-theme-engine.js` |

## B.2 Feature inventory

| Feature | How it works | Evidence |
|---|---|---|
| Connect | Cross-tab lock (Web Locks + BroadcastChannel); secure-context check; name-prefix filters, or acceptAllDevices on iOS/Bluefy; auto-connect via `getDevices()` and `puff_last_device_id` (also stored as a cookie) | CONFIRMED: `puffco-ble.js:L670–1027`; `services/cross-tab-lock.js` |
| Device kind | The user picks Peak or Proxy on the lockscreen; the choice is locked while connected and drives format defaults | CONFIRMED: `puffco-ble.js:L776–790, L1861–1897` |
| Heat control | Start [7] / stop [8 ×3] / boost [9]; temperature slider 400–590 °F with presets 450/485/520/550; profile select | CONFIRMED: `puffco-ble.js:L2086–2163`; `app.js:L7240–7305`; `index.html:L1282–1285` |
| Profile writes | Temperature and duration writes with primary/fallback formats, read-back on Proxy, byte-exact "fit" fallback; no name or rename writes | CONFIRMED: `puffco-ble.js:L2169–2323`; no `writePath` to any name path |
| **Curve Studio** | SVG editor: drag nodes, add or delete, keyframe table, ≤10 keyframes, 0–120 s, 350–590 °F, duration 15–120 s; 5 presets; save/delete; share link `?curve=` or `#curve=` (base64 of URI-encoded JSON), QR code, share-card PNG, camera QR scan | CONFIRMED: `curves-data.js`; `app.js:L1738–2160, L2560–4200, L3572–3573` |
| **Curve governor** | Writes slot 4, starts heat, waits for state 8, then follows the interpolated setpoint via live target, verified via `/p/app/htr/tcmd`, falling back to `/p/app/tmpo`; restores the profile afterwards | CONFIRMED: `curve-governor.js:L549–1173` |
| Deep logs | ≤3000 log events, saved every 5 s; JSON diagnostic report via share sheet, download or clipboard; per-device driver memory and crash quirks | CONFIRMED: `curve-governor.js:L77–466` |
| Telemetry analyzer | Pull detection from temperature dips; chamber-health grade from heat-up velocity | CONFIRMED: `services/telemetry-analyzer.js` |
| Lantern | On/off, 8 effects (5 hardware modes plus 3 host-timed), rainbow, 8 swatches plus a picker, brightness, lantern timeout, battery sweep | CONFIRMED: `puffco-ble.js:L2353–2764`; `index.html` `data-effect=` |
| 4-zone brightness | `[base, mid, glass, logo]` on Peak; `[v,0,0,0]` on Proxy | CONFIRMED: `puffco-ble.js:L2922–2967`; `app.js:L6503–6560` |
| Stealth | `/u/app/ui/stlm`, mutually exclusive with the lantern | CONFIRMED: `puffco-ble.js:L2341–2351`; `app.js:L7307–7354` |
| Power | Sleep (mc [1]) and power off (mc [2]) buttons | CONFIRMED in code; device effect [UNCONFIRMED] |
| Safety policy | Hold to fire, dedicated curve slot, hot-chamber guard at 480 °F (UI confirm), tab-unload protection, "flash wear throttling" (toggle with no effect), floating E-stop, critical-disconnect modal | CONFIRMED: `app.js:L377–404, L6781–6860, L7225–7238` |
| Profile vault | Snapshot of all profiles to `puff_profile_vault`; "restore vault" rewrites them | CONFIRMED: `puffco-ble.js:L1534–1542, L2325–2339` |
| BLE diagnostics | 7 stages: Web BLE, HTTPS, single tab, radio on, link, VFS read `/p/app/stat/id`, I/O age ≤10 s; remediation advice from `ble-errors.js` | CONFIRMED: `app.js:L6910–7060` |
| Simulator and demo | `/demo` or `?demo` uses `PuffcoSimulator`, a simple thermal model | CONFIRMED: `simulator.js`; `app.js:L7767–7800` |
| Bug report | Uploads title, category, severity, description, contact, device serial and firmware, environment, curve logs to `/api/bugs` (fallback: Supabase `bug_reports`) | CONFIRMED: `app.js:L4455–4505`; `services/api-client.js:L107–150` |
| Tour, theming, units | Walkthrough tour, theme customizer, °F/°C toggle, dial skins | CONFIRMED: `app.js:L4824–5210, L6128–6633` |

## B.3 Screens and UX flow (CONFIRMED: `app.js` DOM cache comments L43–372, section headers)
1. **Lockscreen:** clock, Bluetooth badge, battery, connect card, Peak/Proxy slider, slide to unlock, and an info modal with iOS/Android/Desktop setup tabs. Disconnecting returns here.
2. **Controller tab**
   - Header status pills: device, chamber, battery.
   - Gauge or dial with skins and a live session trail.
   - State badge and session timer pill.
   - Sesh buttons: start (hold to fire), stop, boost.
   - Temperature slider and preset pills.
   - Profiles matrix (4 cards).
   - Quick controls: stealth, lantern, sleep, power off.
   - Lantern panel: effects, swatches, rainbow, picker, brightness, 4-zone sliders, timeout, battery sweep.
   - Diagnostics readouts.
3. **Curves tab:** curve pills with mini sparklines, SVG graph editor (drag, tap to add, double-tap to delete), keyframe table, New/Save/Delete/Share/Scan QR, Start curve (hold to fire), Stop curve, live progress, and a deep-log export.
4. **Modals:** customize (themes, curve themes, dial skins), safety policy, BLE diagnostics, bug report, app share QR, compatibility guide, critical disconnect.
5. **Floating:** global E-stop.

## B.4 BLE / device protocol

### B.4.1 Scan filters (CONFIRMED: `puffco-ble.js:L710–731`)
- **iOS UA, Bluefy, iPad-as-Mac, or "show all":** `acceptAllDevices`, `optionalServices: [Lorax, Pikachu]`.
- **Otherwise:** namePrefix Peak/PEAK/peak, Puff/PUFF/puff, Proxy/PROXY/proxy, Pivot/PIVOT/pivot, plus `{services:[Lorax]}`, with the same optionalServices.

### B.4.2 UUIDs and constants (CONFIRMED: `puffco-ble.js:L9–22`)
| Name | UUID | Used? |
|---|---|---|
| Lorax service | `e276967f-ea8a-478a-a92e-d78f5dd15dd5` | yes |
| Lorax command | `60133d5c-5727-4f2c-9697-d842c5292a3c` | yes |
| Lorax reply | `8dc5ec05-8f7d-45ad-99db-3fbde65dbd9c` | yes |
| Lorax version | `05434bca-cc7f-4ef6-bbb3-b1c520b9800c` | read once, to trigger bonding |
| "Pikachu" legacy service | `06caf9c0-74d3-454f-9be9-e30cd999c17a` | fallback if Lorax is missing. It then looks for the Lorax characteristics on it, so it likely fails (INFERRED) |
| "PUP" service | `420b9b40-457d-4abe-a3bf-71609d79581b` | declared only |
| SiLabs OTA service | `1d14d6ee-fd63-4fa1-bfa4-8f47b42119f0` | declared only (no OTA code) |
| Manufacturer ID | `3075` (0x0C03) | declared only; useful as a scan hint for Terpy [UNCONFIRMED] |
| Device Information | `0000180a…` with firmware `2a26`, serial `2a25`, model `2a24` | declared only (not in optionalServices) |

### B.4.3 Framing and opcodes (CONFIRMED: `puffco-ble.js:L30–39, L350–391, L1126–1257`)
- **Frames:** identical to MinceWare. Command `[seq u16 LE][op][payload]`; reply `[seq u16 LE][status][data]`. Seq wraps and skips 0. Timeout 3000 ms.
- **Queueing:** commands run one at a time through a promise chain (`_cmdQueue`). There is no pipelining.
- **Write method:** without response first. On `NotSupportedError` it sets `_needResp`; otherwise it falls back to with-response, then to `writeValue`.
- **Opcodes:** 0 GET_ACCESS_SEED, 1 UNLOCK_ACCESS, 16 READ_SHORT, 17 WRITE_SHORT are used. 2 GET_LIMITS, **32 READ, 33 WRITE, 48 WATCH, 49 UNWATCH** are declared but never used (CONFIRMED by grep). These conflict with MinceWare's 0x20 OPEN, 0x23 WATCH, etc.
- **READ_SHORT payload:** `[0 u16][maxLen u16][path]`.
- **WRITE_SHORT payload:** `[0 u16][flags = 0][path][0x00][value]`. The truncate flag is never set.

### B.4.4 Auth (CONFIRMED: `puffco-ble.js:L325–348, L1103–1122`)
- Token = SHA-256(key16 ‖ seed[0:16]), first 16 bytes, via `crypto.subtle`, with a pure-JS SHA-256 fallback for insecure contexts.
- Failure is non-fatal: it logs, then probes reads anyway and re-authenticates on the retry.

### B.4.5 Paths and encodings (differences from MinceWare in **bold**)
| Name | Path | Encoding used by puffsn0w | R/W | Notes |
|---|---|---|---|---|
| mode | `/p/app/mc` | u8: **1 sleep, 2 power off, 5 battery LED sweep**, 7 start, 8 stop, 9 boost | W | 1, 2 and 5 are [UNCONFIRMED] |
| state | `/p/app/stat/id` | u8 (0, 5 and 13 are shown as IDLE) | R | 2.5 s stop guard ignores other states |
| chamber temp | `/p/app/htr/temp` then `/p/htr/temp` | f32 °C or i32/10 (remembers `_tfmt`) | R | |
| **heater command** | **`/p/app/htr/tcmd`** | °C f32 or i32/10 | R | "what the heater is really aiming for" (base + boost); read every 1.5 s while heating |
| **boost override** | **`/p/app/tmpo`** | °C delta in the profile temp format; app clamps ±60 °F | R/W | "capped by firmware (~+15 °F)" per comment [UNCONFIRMED] |
| live target | `/p/app/thc/temp` | primary format from read (f32 150–400 or i10 1500–4000), else profile format, else (Proxy ? i10 : f32); retries with the other format | R/W | |
| **live colors** | **`/p/app/thc/colr`, `/p/app/thc/phcl`, `/p/app/thc/accl`** | raw bytes (copy of the profile color payload) | W | `syncActiveSessionLighting`; meanings of phcl/accl [UNCONFIRMED] |
| profile temp | `/u/app/hc/N/temp` | primary `hctfmt`, else (Proxy ? i10 : f32), fallback the other; read-back ±1.5 °C on Proxy only; then **re-selects `/p/app/hcs`** when idle | R/W | mid-session writes move the live target instead |
| profile time | `/u/app/hc/N/time` | learned unit only, never guessed; read-back ±1 s; `fit` mode copies another slot's raw bytes | R/W | |
| **intensity** | **`/u/app/hc/N/intn`** | f32 ∈ {0 Smooth, 0.5 Bold, 1.0 Intense, 1.5 Extreme}; Extreme requires 3DXL (`chmt == 2`) | R/W | client only, not in the UI |
| boost cfg | `/u/app/hc/N/btmp`, `/btim` | temp: °C delta in the profile format (0–30 °F); **time: always f32 s (0–60)** | R/W | client only; on Proxy MinceWare detects ticks (t5) |
| **profile phcl** | `/u/app/hc/N/phcl` | — | declared only | |
| profile color | `/u/app/hc/N/colr` | read 64 bytes; **writes 8-byte `[R,G,B,0,0,0,0,0]` on every lantern color change** | R/W | on Proxy this likely overwrites the CBOR doc (INFERRED risk) |
| lantern | `/p/app/ltrn/cmd` [0/1]; `/p/app/ltrn/colr` 8-byte `[R,G,B,0,mode,0,0,0]`; `/p/app/ltrn/time` **f32 always** (7200 on enable; UI 10–86400 s) | | W | |
| brightness / zones | `/u/app/ui/lbrt` | **4 bytes `[base, mid, glass, logo]`**. `setLanternBrightness`: Peak `[v,v,v,v]` with fallback `[v,0,0,0]`; Proxy `[v,0,0,0]` with fallback `[v]`. `writeZoneBrightness`: Peak the 4 zones; Proxy `[z0,0,0,0]` | R/W | conflicts with MinceWare's single value |
| stealth | `/u/app/ui/stlm` | u8 0/1 | W | turns the lantern off first |
| charge limit | `/u/bat/msoc` | **f32 %** (rounded to 5, 50–100), fallback u8 | R/W | MinceWare detects i32 ×100 |
| fw API | `/p/sys/fw/api` | — | declared only | |
| identity | `/p/sys/fw/ver` (1 byte → letters, 0 → "X*"), `/p/sys/hw/ser`, `/u/sys/name` | | R | |
| battery, charging, chamber, odometer, profile select | same paths and same decoders as MinceWare (`parseBatteryBytes` ≡ `Dr`, `parseDabsBytes` ≡ `Or`, charging ≤1) | | R | |

Chamber names (`ChamberNames`): 0 None, 1 Standard, 2 3DXL, 3 3D, 4 Proxy, 5 Proxy.

### B.4.6 Sequences
1. **Connect** (`connectDevice`, L760–961). Same ladder as MinceWare: GATT ×3 (700·n ms), service ×2 (600 ms), then the **Pikachu fallback**, characteristics, version read, notifications, 80 ms, authenticate, then `_readInitialTelemetry` (state and temp) up to 2× with a 700 ms notification restart. Then `_initSession`:
   - firmware and serial;
   - fast poll;
   - slow diagnostics: name, battery, charging, chamber, odometer, 4 profiles (sequential: 12+ reads), zone brightness;
   - start the stream.
2. **Stream** (L2025–2082)
   - Fast poll every 280 ms while heating, 450 ms while a curve runs, 600 ms idle. Slow diagnostics every 30 s, idle only.
   - I/O watchdog: if no successful I/O for 15 s, probe state; if that fails, treat the link as dead and disconnect.
3. **Fast poll** (L1899–2023)
   - Reads state, the heater command (every 1.5 s while heating), temperature, and elapsed/total when heating without a curve.
   - Cutoff: ≥600 °F while heating triggers `stopSession` and an `EMERGENCY_OVERHEAT` event.
   - Stale watchdog: no temperature for 15 s while heating triggers a stop and `TELEMETRY_LOSS`.
   - Vibrates when the state becomes READY.
4. **Start:** blocked if ≥600 °F, in a blocked state, or battery <12 %. The 480 °F guard lives in the UI only. Writes `[7]`.
5. **Stop:** 2.5 s guard, `[8]` three times 45 ms apart (identical to MinceWare). **Boost:** `[9]` with no checks.
6. **Write a profile:** see the table above. There is no name write. Each idle write also re-selects the profile.
7. **Change lighting:** §B.5.

### B.4.7 Time-unit learning (CONFIRMED: `puffco-ble.js:L1551–1719`)
- Same unit set as MinceWare: `u32/cs/t5/ms` and `f32/f32c/f32m`, plausibility window 10–180 s.
- `_pickTimeUnit` takes a majority vote across slots, excluding slot 4 unless nothing else answers, and needs strictly more than half. A cached `puff_tcal2_<deviceId>` value wins if the vote allows it.
- `calTime()` reads `/p/app/stat/elap` with samples ≥4 s apart. The rate bands match MinceWare's. **The same unit must come out twice in a row**, and it must also be allowed by the profiles.
- `waitForTimeUnit(12 s)` runs before a curve on Proxy, or whenever the unit is unsure.

## B.5 Lighting (CONFIRMED: `puffco-ble.js:L77–85, L188–200, L2353–2764`)
- **Hardware modes:** PRESERVE 0, STATIC 1, BREATHING 5, RISING 6, CIRCLING 7, CIRCLING_SLOW 0x15. All are sent in the legacy 8-byte format, including to Proxy. There are no CBOR moods: `services/cbor-codec.js` is loaded but never used (CONFIRMED by grep).
- **Effect → mode:** solid 1; pulse 5; orbit 7; cascade 6; shimmer 0x15.
- **Rainbow variants (host-timed):** write a new hue every 200, 350, 260, 400 or 300 ms, stepping 6°, 18°, 14°, 25° or 8°.
- **flicker:** random 55–100 % intensity every 90–310 ms.
- **spectrum/surge:** a 4-beat pattern at scales 1, 0.35, 0.85, 0.15, spaced 180/360 ms, with breathing mode.
- **disco/strobe:** a 4-beat on/off pattern every 140 ms, with circling on beat 3.
- Host-timed effects mean continuous BLE writes (INFERRED: battery cost, and competition with heat-control traffic).
- **Color set:** lantern on if needed, then write the profile color and live session color as 8-byte RGB, then the lantern color with the current effect's mode.
- **Brightness:** % → byte (5–255). Zones `[base, mid, glass, logo]` are debounced in the UI.
- **Swatches:** `#ff5500 #ff0044 #00ff88 #00f2fe #9d4edd #ffc800 #ff0080 #ffffff`, plus rainbow and a custom picker.
- **Stealth and lantern** are mutually exclusive in both the client and the UI.
- **Conflict to resolve on a device:** MinceWare treats `lbrt` as one brightness value (1 or 4 bytes). puffsn0w treats it as four zone bytes.

## B.6 Heat control
- **States:** same as MinceWare. The display names live in `OperatingStateDisplayNames`.
- **Clamps:** temperature 350–590 °F (`validateTemperature`, rounded to 0.1); duration 15–120 s; UI slider 400–590 °F.
- **Curve governor algorithm** (`curve-governor.js:L792–1120`):
  1. Stop any running heat and wait ≤2.5 s.
  2. Back up the slot to be used (slot 4, index 3, by default), both values and raw bytes.
  3. Calibrate the time unit if needed (≤12 s).
  4. `writeDuration(dur, slot, {fit, skipSelect})` and `writeTemperature(first keyframe, …)`, with one retry after 150 ms. Abort with a clear message on failure.
  5. Select the slot, then start the session.
  6. Preheat loop every 250 ms until state 8, HEAT_ACTIVE or READY. Fail if not heating after 6 s; start anyway after 65 s; cut off at ≥600 °F.
  7. Running loop every 300 ms:
     - elapsed = wall clock since preheat completed;
     - target = piecewise-linear interpolation, clamped 350–590;
     - `_driveCurve`;
     - stop at the planned duration, or detect a device-side end (ENDED_EARLY or COMPLETED_BOUNDARY within 1.5 s);
     - then `stopSession`, restore the profile raw bytes (or values), reset any override to 0, and re-select the original slot.
- **Driver modes** (per device, remembered in `puff_curve_drv_<id>` together with firmware):
  - Start in `probe` (or `live` if remembered). Write the setpoint to `/p/app/thc/temp`.
  - Verify via `devT` (from `/p/app/htr/tcmd`). Only writes that asked for a change of >6 °F count. Success means the target moved >3 °F in the right direction or landed within 5 °F of a requested value.
  - 2 verification failures → `boost` mode (write the delta to `/p/app/tmpo`, clamped [tmin −60, tmax +15], learning tighter clamps from read-back). 2 more → `none`.
  - Two refused live writes also switch to `boost`.
  - Pacing: ≥600 ms and ≥2 °F between writes, or 1200 ms and 3 °F in safe mode (enabled after a mid-curve link loss, recorded in `puff_curve_crash_<serial>`).
- **"PID":** the header comment says "adaptive PID", but the code is open-loop setpoint following with verification and fallback (CONFIRMED: no error integration).
- **Draw "pause":** `is_pulling` builds up `pauseAccumulator` (cap 30 s), but the timeline never pauses (CONFIRMED: elapsed is wall clock).
- **Presets:**
  - Built-in curves: Step Down (535/15 s → 485/18–35 s → 430/45–60 s), Decay (535 → 525 @12 s → 475 @30 s → 436 @55 s), Linear (535 → 420 over 60 s), Dwell (490 to 20 s, then 460 from 25–60 s), Temp Burst (480 to 38 s, then 535 from 42–55 s).
  - Temperature pills: 450 Terps, 485 Balanced, 520 Vapor, 550 Heavy.

## B.7 Scoring / telemetry analytics (CONFIRMED: `services/telemetry-analyzer.js`; `curve-governor.js:L193–265`)
| Stat | Inputs | Formula |
|---|---|---|
| Pull detection | live temp history | rolling 2.5 s window (config says 2.0 but isn't passed in); slope = (newest − oldest)/Δt; active only at ≥350 °F; a pull starts when slope ≤ −2.0 °F/s (baseline = window max); dip = baseline − temp (tracked max); ends when slope ≥ +0.5 °F/s or after 30 s; valid if ≥1.0 s **and** dip ≥6 °F |
| Pull stats | valid pulls | count, longest, average duration (not shown in the UI: CONFIRMED by grep) |
| Chamber health | heat-up | velocity = (temp − start)/seconds, taken when within 5 °F of target with ≥30 °F rise; ratio against a baseline (3DXL 14.5, Standard 10.0, Proxy 8.5, default 12 °F/s); A+ ≥0.90, A ≥0.78, B ≥0.65, C ≥0.50, else D. **Bug:** the telemetry value `'STANDARD'` never matches the key `CHAMBER_STANDARD`, so the default 12 applies. Not shown in the UI |
| Curve tracking report | governor TICK logs | mean and max \|live − goal\| °F, time of max deviation, outcome (completed, overheat_cutoff, ble_disconnected, user_stopped, session_ended_early) |
| Leaderboard | `/api/leaderboard?metric=` | server side; currently returns an empty list; not used in the UI |

## B.8 Settings, device care, maintenance
- Safety toggles (`puff_safety_settings`):
  - holdToFire
  - dedicatedCurveSlot (slot 4)
  - hotChamberInterlock (480 °F confirm)
  - tabUnloadProtection
  - flashWearThrottling (**no effect**)
  - toastNotifications
- Vault restore; BLE diagnostics; sleep and power-off buttons; battery LED sweep; lantern timeout; charge limit (client only); °F/°C units; device kind.
- Bug report with logs.
- **No** fault log, coil or battery health, clock sync, rename, forget pairings or trip counter.

## B.9 Network, backend, storage
- **Vercel API** (`services/api-client.js`). Live probe on 2026-11-09:
  - `/api/health` → `{"app":"puffsn0w","version":"6.0.0","backend":"vercel-serverless",…,"supabase_configured":true}`
  - `/api/curves` → 11 curves from Supabase
  - `/api/leaderboard` → empty

| Route | Method | Purpose |
|---|---|---|
| `/api/health` | GET | status |
| `/api/curves` | GET / POST | community curves list / publish |
| `/api/curves/:id` | DELETE | delete |
| `/api/sesh/sync` | POST | "group sesh" (not used in the UI) |
| `/api/leaderboard?metric=` | GET | leaderboard (not used in the UI) |
| `/api/bugs` | POST (plus admin GET/PATCH/DELETE `/api/bugs[/:id]` with a Bearer admin key) | bug reports |

- **Supabase REST** with the publishable key (location in the header note): tables `community_curves` (select ordered by upvotes), `session_telemetry` (insert), `bug_reports` (insert fallback). The "profile" (username, emoji, color) is local only (`puff_profile_*`).
- **localStorage:**
  - Device: `puff_last_device_id`, `puff_last_device_name`, `puff_device_choice`, `puff_devkind_pref`, `puff_devkind_<id>`, `puff_tcal2_<id>`
  - Profiles and curves: `puff_profile_vault`, `puff_studio_curves_v2` (v1 migration), `puff_curve_drv_<id>`, `puff_curve_crash_<serial>`, `puff_last_curve_deep_log`, `puff_last_curve_log_summary`
  - Settings: `puff_safety_settings`, `puff_theme`, `puff_dial_skin`, `puff_temp_unit`, `puffsn0w_analytics_consent`, `puff_cfg_supabase_url`, `puff_cfg_supabase_anon_key`
  - Profile and banner: `puff_profile_id`, `puff_profile_username`, `puff_profile_emoji`, `puff_profile_bg`, banner flags
- **Cookies:** `puff_last_device_id` (1 year) and `puff_custom_curves` (compact custom curves, ≤4 KB).
- **Analytics:** GA4 (Consent Mode default denied) plus Vercel Analytics and Speed Insights. `trackAppEvent` events.

## B.10 Device models and firmware
- **Peak Pro** (Standard, 3D, 3DXL), **Proxy**, **Pivot** (treated as Proxy by name).
- The Proxy choice changes defaults: i10 temperatures, `[v,0,0,0]` brightness, read-backs and time-unit calibration.
- Firmware letters (0 → "X*"); serial from VFS. No OTA, although the OTA service UUID is declared.

## B.11 Reusable implementation notes (pseudocode)
```
curve = [(t0,T0)…(tn,Tn)] (2..10 pts, sorted, 350..590F, dur 15..120s)
target(t) = linear interpolation; clamp
run: backup slot raw → ensure time unit → write dur+T0 to slot (verified) → select → start(7)
     wait state==8 (6s no-heat abort, 65s timeout) → every 300ms: sp=target(elapsed)
     drive: if mode in {probe,live}: write liveTarget(sp) [≥600ms,≥2F apart]
            verify via heaterCmd(/p/app/htr/tcmd) moved toward request → live; 2 fails → boost
            boost: write override(sp-base) clamp[-60,+15], learn caps from readback; 2 fails → none
     end: stop(8×3) → restore raw → reselect original slot
```

## B.12 Bugs, limits, risks
- **CONFIRMED code bugs**
  - `CurveStorage.publishToCloud` calls `this.getById`, which doesn't exist (the method is `get`), so it throws a TypeError (`curves-data.js:L264`).
  - The chamber-health baseline key mismatch (§B.7).
  - The simulator reports COOLDOWN as raw state 9, which is HEAT_FADE on the device (`simulator.js:L183–191`).
  - `_getHardwareModeForEffect` has duplicate unreachable case labels.
  - The analyzer ignores the config.
  - `flashWearThrottling` toggles nothing.
- **Protocol risks (INFERRED)**
  - Float-only encodings for lantern time, boost time, charge limit and intensity are likely wrong where the firmware uses ticks or scaled ints, which MinceWare's detection suggests for Proxy.
  - Legacy 8-byte writes to Proxy profile and live colors can clobber CBOR color docs.
  - No truncate flag means a shorter value may leave trailing bytes.
  - The Pikachu fallback is ineffective.
  - CBOR encode uses string keys, and its decoder's 32-bit length path can go negative.
  - Sleep, power-off and battery-sweep mode codes are unverified.
- **Flash wear:** every curve run writes profile slot 4 twice and restores it twice (CONFIRMED). It also re-selects the profile after each idle temperature write.
- **Privacy:** bug reports send the serial, firmware, logs and optional contact details. Analytics run on a cannabis app.
- **Safety:** the 480 °F hot-chamber guard is UI-only. The 15 s stale watchdog is much looser than MinceWare's 4 s.
- **Code health:** monolithic `app.js` (300 KB), 349 KB CSS, marketing claims ("jailbreak", "PID", "flash memory management") not backed by code.

---

# C. Comparison

## C.1 Side by side
| Area | MinceWare | puffsn0w | Better |
|---|---|---|---|
| Stack | Preact + signals + Vite, 3 small chunks, Cloudflare Worker | Vanilla JS, about 20 files, Vercel + Supabase | MinceWare (lean) |
| Lorax core | Pipelining, priority lanes, push/watch, truncate flag, per-value format detection, read-after-write everywhere | Serialized queue, polling only, fixed encodings in several places, flags always 0 | **MinceWare** |
| Connection resilience | Reconnect with exponential backoff, known devices, resume | Auto-connect, cross-tab lock, I/O watchdog, diagnostics wizard | tie (puffsn0w has better diagnostics) |
| Time-unit learning | Profile consensus plus one-shot clock timing ≥5 s | Majority vote plus **two agreeing** clock readings ≥4 s, cache v2 | **puffsn0w** (more robust) |
| Heat safety | 600 °F cutoff, **4 s** stale, over-limit target stop, start, boost and profile interlocks in the client | 600 °F cutoff, 15 s stale, I/O watchdog, UI-only 480 °F guard | **MinceWare** |
| Temperature ramping | Parametric shapes via **live target + live time (no flash)**, progress = elapsed/total (unit-free), share links | **Free-form keyframes**, QR sharing, adaptive live/override driver with verification via `htr/tcmd`, deep logs; writes slot 4 flash | Both: shapes and no-flash from MinceWare; editor, verification and logs from puffsn0w |
| Presets and profiles | Concentrate × size × pearls, community list, strain plans, rename, boost, colors, queue | 5 curve presets, 4 temperature pills, no rename | **MinceWare** |
| Lighting | **CBOR moods** (7), multi-color looks, preview, profile colors, sunset, music, inhale-reactive | 8 effects (3 host-timed), rainbow, **4-zone brightness**, lantern timeout, battery sweep | MinceWare for Proxy; puffsn0w for Peak zones |
| Telemetry and scoring | Draw sensor `/p/app/led/dif` normalization, puff counting, pull warning, high meter, badges, suggestions, battery per dab, coil and battery health | Temperature-dip pull detection, chamber-health grade, curve-error report (mostly not in the UI) | **MinceWare** |
| Device care | Fault log, coil and battery health, charge limit, low battery, clock, trip, rename, forget pairings, restore originals, raw path reader | Vault restore, sleep, power off, battery sweep, diagnostics | **MinceWare** |
| Social | Accounts, friends, leaderboard | Community curves backend (UI not wired), bug reports | MinceWare (for 1v1 groundwork) |
| Demo and sim | Static seeded demo | Live thermal simulator | **puffsn0w** |
| Theming | 12 themes (including strain and custom), 6 dial styles, night-theme schedule | 18 themes, 12 curve themes, dial skins | puffsn0w (quantity), MinceWare (taste) |
| Debuggability | Link stats, raw path read | Deep logs, JSON report export, diagnostics wizard | **puffsn0w** |

## C.2 Unique ideas worth noting
- **MinceWare**
  - Proxy detection from the CBOR map header byte of profile 0's color.
  - A unit-free progress ratio.
  - An adaptive inhale baseline.
  - "Reclaim pass" after hot dabs.
  - Pearls adding time.
  - Strain and terpene temperature plans.
  - Byte-exact first-connect backup.
  - A sunset fade.
  - Music-reactive lantern.
  - Siri/URL shortcuts that never heat.
- **puffsn0w**
  - Verifying setpoint changes against the heater command path (`/p/app/htr/tcmd`).
  - Falling back to the boost-override path `/p/app/tmpo`.
  - Per-device "driver memory" and safe-mode pacing after link loss.
  - The "fit" strategy that copies a known-good raw time from another slot.
  - A curve share card with QR code.
  - Camera QR import.

## C.3 Lineage and fork evidence
- **No credits, repo links or license files.** puffsn0w credits only its QR libraries. One comment references "puffco_py": `puffco-ble.js:L88`, "aligned 1:1 with puffco_py / Lorax firmware". A web search turned up PyPI `puffcoble` (a Python Peak Pro SDK with unlock key generation) as a possible related upstream [UNCONFIRMED].
- **Shared idiosyncrasies between MinceWare and puffsn0w** (CONFIRMED in both; strong shared-lineage signal, INFERRED):
  1. the time-unit names `u32, cs, t5, ms, f32, f32c, f32m` with ×1, 100, 200, 1000 and the 10–180 s window;
  2. clock-rate bands 0.6–1.6, 70–140, 150–280, 700–1400 per second;
  3. firmware alphabet `ABCDEFGHJKMNPRTUVWXYZ`;
  4. the connect ladder: 3 GATT tries at 700·n ms, 2 service tries at 600 ms, version read, 80 ms wait, 700 ms notification restart and re-read;
  5. stop = 3× `[8]` 45 ms apart with a 2500 ms guard;
  6. the temperature decode window −80…520 or \|i\| ≤ 6000; profile temperature f32 150–400 or i10 1500–4000;
  7. the battery and dabs decoders, including the 5e6 and 1e-6 thresholds;
  8. 12 % battery and 600 °F interlocks;
  9. Proxy regex `/prox|pivot/i` and chamber types 4 and 5;
  10. a lantern timeout of 7200 s on enable;
  11. iOS uses acceptAllDevices.
- **Direction is unknown.** puffsn0w's versions of several heuristics are more refined: two-reading calibration, the `puff_tcal2_` "v2" key, fit fallbacks. That could suggest it evolved from a simpler MinceWare-like core, or that both descend from a common spec or AI-assisted pattern (weak INFERRED).
- **Ask the Emberline and puffco.app researchers to search their bundles for:**
  - `ABCDEFGHJKMNPRTUVWXYZ`, `f32c`, `t5`, `tcal`, `/p/app/tmpo`, `/p/app/htr/tcmd`, `/p/app/led/dif`, `/p/app/led/pclr`, `/p/logv/flt/`, `/p/app/bt/delb`
  - the CBOR offset constants `18773,17067` and `5973,10240,14507`
  - the opcodes 0x20/0x23/0x26/0x03 on characteristic `43312cd1`
  - mode codes 1, 2, 5 on `/p/app/mc`

---

# D. Ideas Terpy should adopt or avoid

## Adopt
1. **Lorax client modeled on MinceWare, translated to CoreBluetooth.**
   - Command queue with priority lanes (heat control = `now`).
   - Optional pipelining after LIMITS, verified by agreeing overlapping reads.
   - Seq/reply matching with 3 s timeouts.
   - Write-without-response when `canSendWriteWithoutResponse`, else with-response.
   - Read the version characteristic to trigger pairing.
   - Per-value dual-format decoders (`G`, `Tr`, `wr`).
   - A truncate flag for variable-length writes.
   - Read-after-write verification with rollback.
2. **Time-unit learning:** puffsn0w's two agreeing clock readings plus MinceWare's profile consensus. Cache per peripheral identifier, and never write a time in an unproven unit.
3. **Ramp engine, two front ends.**
   - Front ends: MinceWare's parametric shapes and puffsn0w's keyframe editor (≤10 points, 15–120 s, 350–590 °F).
   - One no-flash executor: start, read the live format, write `/p/app/thc/temp`, set `/p/app/thc/time`.
   - Progress from the device's elapsed/total ratio, with wall clock as fallback.
   - Verify with `/p/app/htr/tcmd`; fall back to `/p/app/tmpo`.
   - Pace at ≥600 ms and ≥2 °F.
   - Use puffsn0w-style deep logs for field debugging.
   - Write profile slot 4 only when the user explicitly saves a preset.
4. **Lighting**
   - Port MinceWare's CBOR builders (`Pn`, `Fn`, `Vn`, `Jn`, with the offset tables) for Proxy moods, profile colors and preview.
   - Keep the legacy 8-byte path for Peak Pro, and add 4-zone brightness only after a device check.
   - Keep sunset and inhale-reactive.
   - Music-reactive via AVAudioEngine, rate-limited, and never during an active heat cycle unless proven harmless.
5. **Safety floor:** 600 °F cutoff, 4 s stale-temperature stop, target-over-limit stop, a 480 °F hot-chamber interlock *enforced in the client*, 12 % battery interlock, boost ≤ warn limit, hold-to-start (700 ms), 3× stop burst, and a stop guard. On iOS, remember the device timer is the backstop: background BLE time is limited.
6. **Device care:** port MinceWare's set (fault log codes 0–17 with explanations, coil drift thresholds 6 % and 12 %, battery capacity, resistance and voltage trends, charge limit, low-battery warning, clock sync, trip counter, rename, forget pairings, first-connect byte backup and restore), plus cleaning reminders and the reclaim pass.
7. **Faceoff and bots** (new in Terpy)
   - Score live draws from the device draw sensor `/p/app/led/dif` using MinceWare's adaptive normalization and puff counter.
   - Cross-check with puffsn0w's temperature-dip pull detector.
   - Possible metrics: smoothness (variance of the normalized draw while ready), pull count, longest steady pull, peak and recovery, "too hard" penalties.
   - Bots can reuse puffsn0w's simulator thermal model as a starting point:
     - preheat step `max(5.5, 0.22·Δ)` per 200 ms
     - hold `+0.25·Δ ± 0.4`
     - cooldown −4.5 °F per tick, idle −1.5 °F per tick, ambient 78.5 °F
     - boost +10 °F and +15 s
   - Add synthetic draw curves with difficulty-tuned noise.
8. **Lifestyle:** MinceWare's presets (concentrate × size × pearls), strain/terpene plans, rating-driven suggestions, journal, CSV export and share card are all small and proven.
9. **Diagnostics:** puffsn0w's staged BLE diagnostics and a JSON diagnostic export, scrubbed of serials unless the user opts in. MinceWare's raw path reader as a hidden developer tool.

## Avoid
- Fixed float32 encodings for values whose format varies by model.
- Legacy 8-byte color writes over Proxy CBOR docs.
- CBOR with string keys.
- Writes without the truncate flag for strings.
- Host-timed lantern animation loops (BLE congestion while heating).
- Re-selecting the profile after every write unless a device test shows it is required.
- Flash-writing a profile for every ramp.
- Putting auth tokens in backup exports.
- UI-only safety interlocks.
- Shipping unverified mode codes (sleep 1, power off 2, battery sweep 5) without device confirmation.
- Uploading serials in bug reports by default.
- Over-claiming ("jailbreak", "PID").

## Open questions only a real device can answer
1. Does each model advertise the Lorax service UUID or manufacturer ID 0x0C03, so a CoreBluetooth scan filter works, or must Terpy scan for all devices and filter by name?
2. Which event/watch opcode map is right (MinceWare's OPEN 0x20, WATCH 0x23, CLOSE 0x26, ACK 0x03 on `43312cd1`, or puffsn0w's declared 0x20/0x21/0x30/0x31), and what do the WATCH fields 250, 400 and 0 mean?
3. What is the layout of `/u/app/ui/lbrt` on Peak Pro vs Proxy: one value or four zones `[base, mid, glass, logo]`?
4. What is the time encoding per model and firmware for `/u/app/hc/N/time`, `/p/app/stat/elap|tott`, `/p/app/thc/time`, `/p/app/ltrn/time`, `/u/app/hc/N/btim` and `/p/bat/chg/etf`?
5. Are writes to `/p/app/thc/temp` and `/p/app/thc/time` honored mid-session on Peak Pro and Proxy? What are the cap and the sign behavior of `/p/app/tmpo`? Is `/p/app/htr/tcmd` reliable for verification?
6. Do profile edits need `/p/app/hcs` re-selection to take effect?
7. What do mode codes 1, 2 and 5 on `/p/app/mc` do?
8. What do the CBOR particle states 0, 1 and 2, the `phcl`/`accl` paths, the `intn` values and the 3DXL requirement mean?
9. What are the scale and semantics of `/p/app/led/dif` and `/p/app/led/dia`?
10. Is the charge-limit format i32 ×100, f32 or u8?
11. Does the Pikachu (older firmware) service need a different characteristic set?

---

# Evidence index
Pretty-printed MinceWare line numbers refer to `scratchpad\dl\minceware\_pretty\*.js`. The search strings also work on the minified `assets/*.js`.

| Claim | File | Search string / line |
|---|---|---|
| MinceWare identity | `minceware/manifest.webmanifest` | `"Puffco Proxy controller"` |
| Built with Claude | `assets/stats-iOvZ7OCT.js` | `Send this message to Claude` (stats L1414) |
| UUIDs, key location, opcodes, paths | stats | `vn=\`e276967f`, `Sn=Uint8Array.from(`, `Cn={SEED:0`, `wn={start:7`, `U={state:` (L821–826) |
| Frames, CBOR, color docs | stats | `function lr(`, `function An(`, `function Pn(`, `Nn=[[0`, `Rn=[18773`, `Bn={2:[` (L859–1006) |
| Time units | stats | `Zn={u32:1,cs:100,t5:200,ms:1e3}` (L1007–1042) |
| Events, push | stats | `mr=\`43312cd1`, `hr={ACK:3,OPEN:32` (L1063–1078) |
| Unlock | stats | `crypto.subtle.digest(\`SHA-256\`` (L1079–1081) |
| Connect, loop, safety, profile, lighting methods | stats | `async open(){`, `startLoop(){`, `assertCanStart`, `saveProfile(`, `setLanternMood(` (L1313–1951) |
| Ramp, presets, strains, stash, sessions | stats | `ci={terp:`, `gi={rosin:`, `function ga(`, `mw.stash`, `mw.sessions` (L1952–2536) |
| Inhale normalization, puff counter | stats | `function $r(`, `function Pr(` (L1141–1149, L1241–1260) |
| Suggestions, badges, streak, battery per dab | stats | `function zr(`, `function Qr(`, `function Yr(`, `function Br(` (L1151–1240) |
| Tabs, router, URL params | index | `var aa=[\`home\`,`, `ca={home:` (L3498–3547) |
| Lights UI, music, sunset | index | `function ki(){`, `getUserMedia`, `function fi(` (L2668–2933) |
| Backup export | index | `app:\`minceware\`,v:1` (L2037–2080) |
| Social API | index | `fetch(\`/api/${e}\``, `Hi(\`sync\`` (L3213–3283) |
| Coil health | index | `function Yr(){` (L2097–2107) |
| API live and auth-gated | probe | `GET /api/social → 401 {"error":"Sign in first"}` |
| Same handshake key in both | `tools-c\keycmp.py` output | `identical: True` (values not printed) |
| puffsn0w UUIDs, opcodes, paths | `puffsn0w/puffco-ble.js` | L9–86 |
| Auth, framing | `puffco-ble.js` | `calculateLoraxAuthToken`, `packLoraxCmd`, `packLoraxReadShort`, `packLoraxWriteShort` (L325–391) |
| Connect ladder, Pikachu fallback | `puffco-ble.js` | `connectDevice` (L760–961) |
| Time units, calibration | `puffco-ble.js` | `_tdec`, `_pickTimeUnit`, `calTime` (L1601–1719) |
| Live target, tcmd, tmpo | `puffco-ble.js` | `setLiveTarget`, `readHeaterTarget`, `setOverride` (L1810–1851) |
| Watchdogs, cutoff | `puffco-ble.js` | `STALE TELEMETRY WATCHDOG`, `EMERGENCY SAFETY CUTOFF`, `IO watchdog` (L1955–2054) |
| Start, stop, boost, mode codes | `puffco-ble.js` | `startSession`, `stopSession`, `enterSleepMode`, `powerOff`, `triggerBatterySweep` (L2086–2150, L2766–2772, L2888–2891) |
| Lighting | `puffco-ble.js` | `LanternMode`, `packLanternColor`, `startLanternEffect`, `writeZoneBrightness` (L77–85, L188–200, L2353–2967) |
| Intensity, boost, charge limit | `puffco-ble.js` | `writeVaporIntensity`, `writeBoost`, `writeChargeLimit` (L2786–2916) |
| Governor | `puffco-ble.js` / `curve-governor.js` | `_newDriver`, `_driveCurve`, `run(curve)`, `_restoreProfile` (L549–1173) |
| Curves | `curves-data.js` | `DEFAULT_CURVE_PRESETS`, `validateCurveStructure`, `interpolateCurveTarget`, `this.getById` bug (L264) |
| Analyzer | `services/telemetry-analyzer.js` | `derivativeThreshold: -2.0`, `CHAMBER_STANDARD` |
| CBOR codec (unused, string keys) | `services/cbor-codec.js` | `Object.keys(item)` (L142) |
| Backend | `services/api-client.js`, `services/supabase-client.js`; probe `/api/health` | `/api/curves`, `/rest/v1/community_curves`, `bug_reports`, `session_telemetry` |
| Safety settings | `app.js` | `DEFAULT_SAFETY_SETTINGS` (L377), `hotChamberInterlock` (L4208, L6786) |
| Diagnostics wizard | `app.js` | `runBleDiagnosticsSuite` (L6910) |
| Bug report payload | `app.js` | `reporter_contact`, `device_info` (L4467–4492) |
| Simulator model | `simulator.js` | `_tick()` (L151–215) |
| GA consent | `index.html` | `gtag('consent', 'default'` (L147) |
