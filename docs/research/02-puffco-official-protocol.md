# 02 — Puffco Connect (official app) protocol reference

Researcher 2 of 3 · 2026-11-09 · Scope: https://www.puffco.app/ (official "Puffco Connect" web app)

Purpose: confirm or correct the reverse-engineered reference in `03-minceware-and-puffsn0w.md` ("report 03") against the official app, and resolve the conflicts it left open. This is an interoperability reference for Terpy, a personal app controlling the owner's own Puffco over BLE.

## How this was done
- `puffco.app` 301-redirects to `www.puffco.app`. I downloaded `index.html`, the three Expo/Metro JS bundles, `manifest.json` and `fonts.css` with curl (normal browser User-Agent). Nothing downloaded was executed: no node/python/npm was run on any downloaded file, I connected to no device, logged in nowhere, submitted no forms, and downloaded no firmware. Analysis is pure static text search (grep/sed) over the minified bundle.
- Downloads: `C:\Users\cemin\AppData\Local\Temp\claude\a9cfc1406fa1a066\46b158e4-0065-4be0-92c4-2f078f7e2f70\scratchpad\dl\puffco-app`.
- **Source maps are not available.** `index-459069e37ad39086ee0b6528c22ab051.js.map` (and the other two `.map` URLs) all return the 2366-byte SPA shell `index.html`, so there is no `sourcesContent`. All evidence is from the minified bundle `index-459069e37ad39086ee0b6528c22ab051.js` (referred to below as **`index-app.js`**, ~10.3 MB, 7591 lines). Metro preserves string literals (UUIDs, VFS paths, enum member names, log strings), so the protocol is highly legible; local variable names are single letters.
- Labels: **CONFIRMED** = seen in code (file + search string given). **INFERRED** = reasoned from code but not proven. **[UNCONFIRMED — needs a device]** = requires a real Peak Pro/Proxy to verify.
- **Secrets are not reproduced.** The two 16-byte unlock keys are recorded by location, length and usage only (§3.4). No key, token or API-key value appears in this file.

---

## 1. What it is

| Item | Finding | Evidence |
|---|---|---|
| Identity | "Puffco Connect" — the official Puffco app. `<title>Puffco Connect</title>`, description "Puffco Connect gives you unparalleled control over your Peak Pro experience…" | CONFIRMED: `index.html` |
| Version / build | **Puffco 3.14.3** (Sentry release `SENTRY_RELEASE={name:"Puffco",version:"3.14.3"}`) | CONFIRMED: `common.js` `version: "3.14.3"` |
| Stack | **Expo / React Native Web**, Metro bundler (`/_expo/static/js/web/…`, module wrapper `__d(function(g,_r,_i,a,m,_e,d){…})`). RxJS observables (`ReplaySubject`, `BehaviorSubject`). Bundles js-sha256 (emn178) | CONFIRMED: `index.html` script tags; `index-app.js` `__d(function`; `[js-sha256]` |
| Bundles | `index-459069e37ad39086ee0b6528c22ab051.js` (app, 10.3 MB), `__common-ab3175cc7cbebceb42d356f57a868c66.js` (Sentry shim + 1 module, 2.4 KB), `__expo-metro-runtime-0c48b0beee2d3ce6030b475fcc5b1846.js` (runtime, 4.3 KB) | CONFIRMED |
| Hosting | Cloudflare (`Server: cloudflare`, `CF-RAY`), HSTS preload. Static SPA, no server rendering | CONFIRMED: response headers |
| Web Bluetooth | `<meta name="path-bluetooth" content="true">`. On iOS it directs users to the **"Path" browser** (a WebBLE browser like Bluefy) | CONFIRMED: `index.html`; `index-app.js` `puffco.com/pages/path-browser-ios-instructions` |
| Backend | `https://api.puffco.app` (`/v1/device-token`, `/v1/users`); assets on `assets.puffco.app` | CONFIRMED (static strings; not probed) |
| Analytics | Sentry (175 refs), Amplitude (96), Segment (18), Firebase (28), gtag (20). No Braze/Mixpanel/Datadog | CONFIRMED: string counts |

**Headline result for Terpy:** the official app is the authoritative implementation of exactly the protocol report 03 reconstructed. It resolves every open conflict, and it does so almost entirely in MinceWare's favour (opcode map, truncate flag, watch semantics, handshake). It also reveals three things neither MinceWare nor puffsn0w documented: (a) the app supports **two protocol generations** (legacy "Flat" and modern "Lorax"); (b) encodings are **hard-coded per firmware API-series** rather than detected at runtime; (c) a much larger VFS path surface, including a structured RGBT/animation lighting model and dangerous heater-tuning and factory-reset paths.

---

## 2. Feature inventory

| Feature | How it works | Evidence |
|---|---|---|
| Two device generations | `FirmwareType.Flat` → `PeakFlatDevice`; `FirmwareType.Lorax` → `LoraxDevice`. Chosen by whether the Lorax service is present and by firmware version | CONFIRMED: `index-app.js` `FirmwareType.Flat`, `PeakFlatDevice`, `LoraxDevice` |
| Connect / unlock | GATT connect → read version char (triggers bonding) → subscribe reply char → GetAccessSeed → SHA-256 handshake → UnlockAccess → read api-series/version → open+watch telemetry | CONFIRMED: §3.9 |
| Live telemetry | **OPEN + WATCH** on handles (push on event char `43312cd1`), per-param update `freq`; ACK batching | CONFIRMED: `this.watchFile=await this.provider.conn.loraxOpen`, `async watch(t,n,i,s=500)`, `ackEvents=async` |
| Heat start/stop/boost | `modeCmd` (`/p/app/mc`) ← 7 / 8 / 9 (`heatCycleStart`/`heatCycleAbort`/`heatCycleBoost`) | CONFIRMED: `MODE_COMMAND:{…heatCycleStart:7,heatCycleAbort:8,heatCycleBoost:9…}` |
| Sleep / power-off / battery sweep | `modeCmd` ← 1 (`sleep`), 0 (`masterOff`), 5 (`showBatteryLevel`) | CONFIRMED: `MODE_COMMAND` enum; `writeCommand('modeCmd',…MODE_COMMAND.masterOff)` |
| Heat profiles (4 slots) | per-slot VFS fields `temp/time/name/colr/btmp/btim/intn/accl/phcl/scpd` under `/u/app/hc/{0..3}/…`; select via `selectedHeatCycle` (`/p/app/hcs`) | CONFIRMED: path inventory; `writeCommand('selectedHeatCycle')` |
| Live-session overrides | `/p/app/thc/*` mirrors every profile field for the running session; `tempOverride` (`/p/app/tmpo`), `timeOverride` (`/p/app/timo`), live boost deltas (`/p/app/thc/btmp`,`/btim`) | CONFIRMED: path inventory; `writeCommand('tempOverride'|'timeOverride'|'tempHeatCycleBoost…Delta')` |
| Lighting (lantern/mood/profile color) | `RgbtColor` model, `rgbtApi1`/`rgbtApi2` encodings; `writeLantern`/`writeColorLight`/`writePreview`/`startLantern`; animation via color/anim/offset arrays `/u/app/led/ca|aa|oa/*` | CONFIRMED: `writeColorLight`, `rgbtApi2`, `userColorArray0`, `userAnimArray0` |
| Brightness / stealth | `ledBrightness` (uint8Array) / `ledBrightnessSingle` on `/u/app/ui/lbrt`; `stealthMode` on `/u/app/ui/stlm` | CONFIRMED: param specs; `writeCommand('stealthMode')` |
| Battery / charge | soc, charging, voltage, current, temp, capacity, impedance, charge source, time-to-full; charge limit `maxBattSoc` (`/u/bat/msoc`), low-batt warning (`/u/app/lbws`) | CONFIRMED: `/p/bat/*` inventory; param specs |
| Device care / diagnostics | fault log + **audit log** (`/p/logv/flt/*`, `/p/logv/aud/*`), coil res/baseline, heater duty/power/current, magnet sensor, clock sync (`utcTime`), rename (`deviceName`), forget bonds (`/p/app/bt/*`) | CONFIRMED: `/p/logv/*`, `/p/htr/*`, `/p/mags/on`, `writeCommand('deviceName'|'utcTime')` |
| Heater tuning (service) | large writable `/p/htr/tun/*` and `/p/htn/*` calibration namespaces | CONFIRMED: path inventory. DANGEROUS (§10) |
| Factory reset | `writeCommand('factoryReset')` → `/p/app/facr`; `MODE_COMMAND.factoryTest:10` | CONFIRMED. DANGEROUS (§10) |
| Firmware update (OTA) | SiLabs OTA service UUID + PUP/Pikachu bootloader states declared; account `device-token` | CONFIRMED (declared); OTA transfer not traced (note only, §8) |
| Accounts | `api.puffco.app` `/v1/device-token`, `/v1/users` | CONFIRMED (strings). Not probed |

---

## 3. BLE protocol

### 3.1 Protocol generations (resolves Priority 1: one or two?)
**Two.** CONFIRMED.
- Enum `FirmwareType = { Flat:"Flat", Lorax:"Lorax" }` (`t.Flat="Flat",t.Lorax="Lorax"`).
- Device factory: `case FirmwareType.Flat: return new PeakFlatDevice(…); case FirmwareType.Lorax: return new LoraxDevice(…)`.
- Selection: `unlock(){ this.conn.isLoraxConnected ? await this.unlockLorax() : await this.unlockFlat() }`. `isLoraxConnected` is true when the Lorax GATT service/characteristics are found.
- **Firmware gating:** `get isLorax(){ return (this.appVersionNumber ?? 0) >= revisionStringToNumber('AB') }`. Firmware whose revision ≥ "AB" speaks Lorax; older firmware speaks Flat. CONFIRMED.
- Two parameter tables: `this.conn.isLoraxConnected ? this.params.lorax[apiSeries] : this.params.flat`. Lorax has **multiple API series** (`apiSeries`), each with its own encoding table (§3.6). Flat is a single legacy table keyed by byte **offsets** (not paths).
- Bootloader/app states seen: `pupApp`, `pupLoader`, `siApp`, `pikachoid` (PUP = Peak Update Protocol; SI = Silicon Labs). Flat/legacy characteristic UUIDs are generated from a base + 16-bit suffix: `pikachuCharacteristicBase + ('0000'+e.toString(16)).slice(-4)` — i.e. the classic "one characteristic per value" API.

Terpy only needs **Lorax** for the owner's current hardware (Peak Pro on modern firmware, Proxy, Pivot all ship Lorax). Flat is documented here for completeness and in case of very old Peak Pro firmware.

### 3.2 Discovery / scan
- Core characteristics live on the Lorax service `e276967f-ea8a-478a-a92e-d78f5dd15dd5`. On iOS the app uses `acceptAllDevices` with `optionalServices`; elsewhere it builds `requestDevice` filters from `namePrefix`, `services`, and **`manufacturerData` with `companyIdentifier`** plus `dataPrefix`.
- **Manufacturer company ID `3075` (0x0C03) is present** (`3075` literal). A native CoreBluetooth scan can therefore filter on manufacturer ID 0x0C03 and/or service `e276967f…`. CONFIRMED (corrects report 03, which had 0x0C03 as an [UNCONFIRMED] hint).

### 3.3 Service / characteristic UUIDs (CONFIRMED: `index-app.js`, UUID string constants)
| Role | UUID | Notes |
|---|---|---|
| Lorax primary service | `e276967f-ea8a-478a-a92e-d78f5dd15dd5` | — |
| Command (write) | `60133d5c-5727-4f2c-9697-d842c5292a3c` | const `c`/`m` |
| Reply (notify) | `8dc5ec05-8f7d-45ad-99db-3fbde65dbd9c` | const `E` |
| **Event (notify)** | `43312cd1-7d34-46ce-a7d3-0a98fd9b4cb8` | const `s` — **core, not optional**; carries watch events |
| Version (read) | `05434bca-cc7f-4ef6-bbb3-b1c520b9800c` | read once to trigger OS bonding |
| "Pikachu" legacy service | `06caf9c0-74d3-454f-9be9-e30cd999c17a` | Flat/legacy protocol family base |
| "PUP" service | `420b9b40-457d-4abe-a3bf-71609d79581b` | const `F` (bootloader) |
| SiLabs OTA service | `1d14d6ee-fd63-4fa1-bfa4-8f47b42119f0` | OTA (no transfer code traced) |

Also present: ~13 further UUIDs (`0d77cc11…`, `0d7ec9f3…`, `258eacf1…`, `2dab0217…`, `4cc07bcf…`, `4daad5ae…`, `58b0a7aa…`, `5c03d675…`, `984227f3…`, `a5fa5a5d…`, `baeb965b…`, `c364cf1d…`, `c830ee3e…`, `f5c84459…`, `f7bf3564…`) used for the Flat/legacy and bootloader characteristics, plus the standard `uuid`-library namespace constants (`6ba7b81x…`). Mapping each to a value is only needed if Terpy ever targets pre-Lorax firmware.

### 3.4 Unlock handshake (resolves Priority 3)
**CONFIRMED: token = SHA-256(key16 ‖ seed[0:16])[0:16].** Exactly as report 03 claimed.

Flow (`w=async(i,t)=>{ const s=await t.getLoraxAccessSeed(); … const o=p(atob(i.lorax), s); await t.loraxUnlockAccess(o) }`):
1. `GetAccessSeed` (opcode 0x00) → device returns a ≥16-byte seed.
2. Build a 32-byte buffer `n`: `n[0..15]=key bytes`, `n[16..31]=seed[0..15]`.
3. `sha256.create().update(n).arrayBuffer().slice(0,16)` → 16-byte token.
4. `UnlockAccess` (opcode 0x01) with the token.

Token code (≤5 lines, verbatim, no secret): `for(…i<16…){ n[i]=t.charCodeAt(i); n[i+16]=o[i]; } return i.sha256.create().update(n).arrayBuffer().slice(0,16)` where `t` = key string, `o` = seed. Uses bundled **js-sha256** (not WebCrypto). A WebCrypto `SHA-256` hasher (`xe`) also exists but is used only to make hex strings elsewhere.

**Key location (value NOT recorded):**
- File: `index-app.js` (the bundle at `/_expo/static/js/web/index-459069e37ad39086ee0b6528c22ab051.js`).
- Object: `const u = { flatA:<int>, flatX:'<base64>', lorax:'<base64>' }`. Search string: `flatX:'` (or `lorax:'`, or `{flatA:`).
- **Lorax key** = property `lorax`: base64, 24 chars incl. `==` padding → **16 bytes** decoded (via `atob`, then `charCodeAt`). Used for Lorax `UnlockAccess`.
- **Flat key** = property `flatX`: base64, 24 chars incl. `==` → **16 bytes**. Used for the Flat unlock (`t.set(o,true)`).
- `flatA` is an integer (a Flat API constant), not a key.
- A build script can extract the Lorax key by reading this file and matching `/lorax:'([A-Za-z0-9+/=]+)'/`, then base64-decoding to 16 bytes. The same 16-byte Lorax key is shared with MinceWare and puffsn0w per report 03, and PuffcoBLE (`puffcoble`) implements the identical "unlock key generation" (§12).

### 3.5 Framing and opcodes (resolves Priority 2 — the central conflict)

**Command frame** (write to `60133d5c…`): `[seq u16 LE][opcode u8][payload…]`. Built by `runCommand=(e=op,t=payload,i=name,o=replyLen,l=flag,u=lateHandler)=>`: `setUint16(0,seq,true); setUint8(2,op); [seq_lo,seq_hi,op,…payload]`. `this.sequence=(this.sequence+1)&65535`. CONFIRMED.

**Reply frame** (notify on `8dc5ec05…`): `[seq u16 LE][status u8][data…]`. Parser `reply=e=>{ i=getUint16(0,true); o=getUint8(2); data=e.slice(3); if(o) onError(new D(o)); … }`. **Status 0 = OK; non-zero = an errno-style error code (§3.7).** Matched to the pending request by seq; 3000 ms default timeout; a timed-out seq is tracked as a "late reply". CONFIRMED.

**Event frame** (notify on `43312cd1…`): `[seq u16 LE][opcode u8][body…]`. Parser pushes `{sequence, opcode}` to `unackedEvents` for later ACK. For a watch event the body is `[handle u16 LE][len u8][value[len]]` (`s=getUint16(0,true); o=getUint8(2); c=slice(3,3+o); if(c.byteLength!==o) warn('Truncated Lorax watch event')`). CONFIRMED — exactly report 03's description.

**Frame/log type names:** `['command','replyOk','replyData','replyError','event','ackEvent']`.

#### The authoritative Lorax opcode table (CONFIRMED: `V=0,F=1,N=2,q=3,B=16,I=17,M=18,G=32,H=33,K=34,z=35,_=36,X=37,Y=38,Z=39`)

| Opcode | Name (from log strings) | Payload | Reply |
|---|---|---|---|
| 0x00 | GetAccessSeed (SEED) | — | ≥16-byte seed |
| 0x01 | UnlockAccess (UNLOCK) | 16-byte token | — |
| 0x02 | GetLimits | — | limits struct (maxPayload etc.) |
| 0x03 | AckEvents (ACK) | repeated `[seq u16 LE][opcode u8]` (3 B each, ≤ maxPayload/3) | — |
| 0x10 | ReadShort | `[offset u16 LE][maxLen u16 LE][path UTF-8]` | value bytes |
| 0x11 | WriteShort | `[offset u16 LE][flags u8][path UTF-8][0x00][value…]` | — |
| 0x12 | StatShort | `[path UTF-8]` | `u32 LE` size |
| 0x20 | Open | `[flags u8][path UTF-8]` | `[handle u16 LE]` |
| 0x21 | Read (handle) | `[handle u16 LE][offset u16 LE][maxLen u8]` | value bytes |
| 0x22 | Write (handle) | `[handle u16 LE][offset u16 LE][value…]` | — |
| 0x23 | Watch (handle) | `[handle u16][period u16][ackTimeout÷1.25 u16][offset u16][size u16]` (all LE, 10 B) | — |
| 0x24 | Unwatch (handle) | `[handle u16 LE]` | — |
| 0x25 | Stat (handle) | `[handle u16 LE]` | `u32 LE` size |
| 0x26 | Close (handle) | `[handle u16 LE]` | — |
| 0x27 | PruneFileHandles | `[sticky u8][round(timeout/1.25) u16 LE]` | — |

This **confirms MinceWare's map** (OPEN 0x20, WATCH 0x23, CLOSE 0x26, ACK 0x03, READ_SHORT 0x10, WRITE_SHORT 0x11) and **refutes puffsn0w's declared 0x20=READ / 0x21=WRITE / 0x30=WATCH / 0x31=UNWATCH** (those were never-used, incorrect declarations). It also adds StatShort 0x12, the handle-based Read/Write/Stat (0x21/0x22/0x25), and PruneFileHandles 0x27, which report 03 did not have.

**WATCH parameters (resolves report 03's open question):** from `async watch(t=period, n=offset, i=size, s=ackTimeout=500)`:
```
[0] u16  handle
[2] u16  period            (notification period; MinceWare used 250)
[4] u16  round(ackTimeout/1.25)  (ackTimeout ms in 1.25 ms ticks; 500 ms → 400)
[6] u16  offset
[8] u16  size (bytes watched)
```
So report 03's observed `[handle, 250, 400, 0, size]` decodes as **period=250, ackTimeout=500 ms (=400×1.25), offset=0, size**. Its guess that "400 = 500 ms/1.25" is CONFIRMED. The `size` must be ≤255 and `offset` ≤65535 (`if(n>65535||i>255) throw`).

**WriteShort / Open flags:** `LoraxOpenFlags` includes `truncate`; writes that grow a file use Open+Write with `t>byteLength ? LoraxOpenFlags.truncate : 0` and handle `EMSGSIZE`. So the official app **uses the truncate flag** (like MinceWare, unlike puffsn0w). The exact numeric flag values (report 03: create=1, exclude=2, truncate=4) are consistent with its use but I did not isolate the numeric enum; treat create/exclude/truncate = 1/2/4 as INFERRED.

### 3.6 Encoding model (per firmware API series — a key architectural finding)
The app does **not** detect value formats at runtime the way MinceWare/puffsn0w do. It holds declarative parameter tables keyed by firmware API series, each entry: `{ attrs:{freq,…}, dataType, path (Lorax) | offset (Flat), encodings, minApi }`. `minApi:'K'`, `'N'`, `'AV'`, `'AB'`, `'AG'` gate a param to firmware ≥ that revision (compared via `revisionStringToNumber`). This is why report 03's apps needed heuristics: different firmware series genuinely use different encodings, and the official app simply knows the mapping.

`dataType` vocabulary (by frequency): `float32` (≈190), `uint32` (55), `rgbtApi2` (36), `string` (28), `uint8` (27), `raw` (21), `uint8Array` (19), `rgbtApi1` (17), `uint32Array` (16), `rgbArray` (16), `anim` (12), `led3ColorPtr` (2), `int8` (2), `versionString` (1), `int32` (1), `decimalString` (1).

For the **modern Lorax series**, scalar values are overwhelmingly **`float32`** — including all temperatures (°C), all times (seconds), charge limit, boost override, low-battery warning. This is the single biggest correction to report 03's tick/scaled-int heuristics (§6, §11).

### 3.7 Error / status codes (CONFIRMED: `u=1,d=2,w=9,…` then `{[u]:'Permission denied',…}`)
The reply `status` byte is an **errno-style** code; 0 = OK. Known values:

| Code | Meaning |
|---|---|
| 0 | OK |
| 1 | Permission denied |
| 2 | Path not found |
| 9 | Bad file handle |
| 17 | File exists |
| 22 | Invalid value |
| 23 | Too many open files |
| 27 | File too large (EMSGSIZE on Open/Write-grow) |
| 32 | Target is disconnected |
| 71 | Protocol error |
| 88 | (reserved) |
| 116 | (reserved) |
| 122 | (reserved) |
| 128 | (reserved) |
| 134 | Operation not supported |
| 65537 / 65538 | File handle pruned / reused (client-side synthetic, not wire codes) |

### 3.8 Full path table (selected; CONFIRMED paths from the bundle, encodings from the modern-series param table)
Legend: `W`=write, `R`=read, `N`=notify/watch. °C unless noted. Encoding is the modern Lorax series unless stated; other series may differ.

| Name (app) | Path | dataType | Unit / range | R/W/N | Meaning |
|---|---|---|---|---|---|
| state | `/p/app/stat/id` | uint8 | §5 | R/N | operating state |
| chamber temp | `/p/app/htr/temp` | float32 | °C | R/N (freq 1.414) | live chamber temperature |
| heater command | `/p/app/htr/tcmd` | float32 | °C | R | what the heater is aiming for (base+boost) — verification path |
| target/elapsed/total | `/p/app/stat/elap`, `/stat/tott` | float32 | **seconds** | R/N | session clock / length |
| mode command | `/p/app/mc` | uint8 (`encodings`) | §5 | W | heat/sleep/power/sweep commands |
| selected profile | `/p/app/hcs` | uint8 | 0–3 | R/W | active heat-cycle slot |
| profile temp | `/u/app/hc/{0..3}/temp` | float32 | °C | R/W | profile temperature |
| profile time | `/u/app/hc/{0..3}/time` | float32 | **seconds** | R/W | profile duration |
| profile name | `/u/app/hc/{0..3}/name` | string | ≤? | R/W | profile name |
| profile color | `/u/app/hc/{0..3}/colr` | rgbtApi2 / rgbtApi1 | — | R/W | profile LED color (RGBT) |
| profile boost temp/time | `/u/app/hc/{0..3}/btmp`, `/btim` | float32 | °C / s | R/W | boost deltas |
| profile intensity | `/u/app/hc/{0..3}/intn` | float32 | {0,0.5,1,1.5} | R/W | vapor intensity (Extreme → 3DXL only, per report 03) |
| profile accent/preheat color | `/u/app/hc/{0..3}/accl`, `/phcl` | rgbt / raw | — | R/W | accent / preheat colors |
| live session mirror | `/p/app/thc/temp`,`/time`,`/colr`,`/accl`,`/phcl`,`/btmp`,`/btim`,`/intn`,`/name`,`/scpd` | as profile | — | R/W | running-session values (no flash) |
| temp override (boost) | `/p/app/tmpo` | float32 | °C delta | R/W (freq 1) | live temperature override |
| time override | `/p/app/timo` | float32 | s | W | live time override |
| lantern cmd / time | `/p/app/ltrn/cmd`, `/ltrn/time`, `/ltrn/remt`, `/ltrn/scpd` | uint8 / float32 | on/off, seconds | R/W | lantern on, timeout (7200 default, 86400 max), remaining, speed |
| lantern color | `/p/app/ltrn/colr` | rgbtApi2 (`minApi 'AG'`) / rgbtApi1 | — | W | lantern color/mood |
| LED color array | `/u/app/led/ca/{0..7}` | rgbArray | — | R/W | palette/gradient colors (8) |
| LED anim array | `/u/app/led/aa/{0..5}` | anim | — | R/W | animation definitions (6) |
| LED offset array | `/u/app/led/oa/{0..7}` | uint32Array | — | R/W | per-LED offsets (8) — cf. MinceWare offset tables |
| draw sensor | `/p/app/led/dif`, `/dia`, `/difo`, `/diao`, `/aclr` | raw/float32 | — | R/N | inhale/draw sensor + related |
| preview color | `/p/app/led/pclr` | rgbt | — | W | live color preview |
| brightness | `/u/app/ui/lbrt` | **uint8Array** (+ single variant) | 5–255 | R/W | LED brightness (array; app reads index [2] — §4) |
| stealth | `/u/app/ui/stlm` | uint8 | 0/1 | W | LEDs dark while heating |
| charge limit | `/u/bat/msoc` | **float32** | % (50–100) | R/W | max state of charge |
| low-batt warning | `/u/app/lbws` | float32 (`minApi 'AV'`) | % | R/W | low-battery warning |
| battery | `/p/bat/soc`,`/volt`,`/curr`,`/temp`,`/cap`,`/imp`,`/impt`,`/chg/stat`,`/chg/etf`,`/chg/elap`,`/chg/iout`,`/chg/src` | float32/uint8 | — | R/N | battery + charger telemetry |
| chamber type | `/p/htr/chmt` | uint8 | §8 | R | installed chamber |
| coil resistance | `/p/htr/res`, `/bres` | float32 | Ω | R | coil now / baseline |
| heater telemetry | `/p/htr/pwr`,`/duty`,`/iavg`,`/vavg`,`/stet`,`/tcrt`,`/chdt`,`/dsd` | float32 | — | R | heater power/duty/etc. |
| **heater tuning** | `/p/htr/tun/*` (bcc,bct,dco,dft,ico,ilbc,imbc,mbc,msf,pco,phd,pht,plc,pmbt,pmrn,pmsl,pmst,stdt,sthc,tcc,tcr,tct) | mixed | — | R/W | factory heater calibration — **DANGEROUS** |
| heater normal params | `/p/htn/*` (atr,bcd,bcm,dco,dfb,ffp,gbo,ghb,hcp,ico,mbct,msf,pco,pht,pmrn,pmst,pmt,ptr,rhcp,tt,udt) | mixed | — | R/W | heater model params — **DANGEROUS** |
| magnet sensor | `/p/magm/bfld`, `/p/mags/on` | float32/uint8 | — | R | carb-cap / magnet field (Proxy) |
| odometer | `/p/app/odom/0/nc`,`/0/tm`,`/1/nc`,`/1/tm` | uint32 | count / s | R/W | lifetime & trip dabs/time |
| fault / audit log | `/p/logv/flt/{begn,end,sel,curr,entr}`, `/p/logv/aud/{…}` | raw | — | R/W | fault & audit history |
| device name | `/u/sys/name` | string | — | R/W | device name |
| clock / uptime / mfg | `/p/sys/time`, `/uptm`, `/mfgd`, `/u/sys/bday`, `/bdk` | uint32 | epoch s | R/W | clock & dates |
| identity | `/p/sys/hw/mdcd`, `/hw/ver`, `/hw/ser`, `/bt/mac` | uint32/string | — | R | model code, hw rev, serial, MAC |
| firmware | `/p/sys/fw/ver`, `/fw/api`, `/fw/bver`, `/fw/gith`, `/fw/bgit` | uint8/uint32/string | — | R | fw rev, api series, bootloader, git |
| **factory reset** | `/p/app/facr` | — | — | W | factory reset — **DANGEROUS** |
| bonds / BT | `/p/app/bt/delb`, `/bt/tba`, `/bt/ufca`, `/bt/ufcc` | uint8 | — | W | forget bonds / BT admin |
| misc | `/p/app/nhc`, `/p/app/timo`, `/u/app/rdym/hc`, `/u/g`, `/p/i` | — | — | R/W | profile count, time-out, ready-mode cycle, globals |

### 3.9 Step sequences
**Connect + auth** (CONFIRMED from the Lorax/AccessUnlocker methods):
1. GATT connect; get Lorax primary service; get command + reply chars.
2. Read the version characteristic `05434bca…` once (triggers OS bonding; errors ignored).
3. Subscribe to the reply characteristic.
4. `GetAccessSeed` (0x00) → `token = sha256(key‖seed[0:16])[0:16]` → `UnlockAccess` (0x01). Retried (`runWithRetries`, up to 10).
5. Read api-series/version word → `apiSeries = word>>16`, `apiVersion = word & 0xFFFF`; select the matching param table.
6. `setupStickyPrune` / `pruneFileHandles` (0x27) to reclaim stale handles; `GetLimits` (0x02) for `maxPayload`.
7. Open+watch telemetry handles (state, temp, elapsed, …) with per-param `freq`; subscribe to the event char `43312cd1…`; batch-ACK (0x03).

**Read state / telemetry:** primary mechanism is **watch (push)**, not polling. Each param opens a handle (`loraxOpen`) and watches it (`watch(period, offset, size, ackTimeout)`); the device pushes `[handle,len,value]` events on `43312cd1…`, which the client ACKs in batches. One-shot values use `ReadShort` (0x10) / `StatShort` (0x12). (This is more push-oriented than MinceWare, whose live push is experimental/off by default, and than puffsn0w, which polls.)

**Start / stop / boost:**
- Start: `writeCommand('modeCmd', MODE_COMMAND.heatCycleStart)` → WriteShort `/p/app/mc` ← `[7]`.
- Stop: `MODE_COMMAND.heatCycleAbort` → `[8]`. (A 3× burst is MinceWare/puffsn0w behaviour; I did not confirm a burst in the official app — treat the single abort as the official primitive; INFERRED the device accepts a single abort.)
- Boost: `MODE_COMMAND.heatCycleBoost` → `[9]`.
- Power off: `MODE_COMMAND.masterOff` → `[0]`. Sleep: `[1]`. Battery sweep: `showBatteryLevel` → `[5]`.

**Write a profile:** write `/u/app/hc/{n}/temp` (float32 °C), `/time` (float32 s), `/name` (string), `/colr` (rgbtApi2), boost `/btmp`,`/btim`; select with `writeCommand('selectedHeatCycle')` (`/p/app/hcs`). Larger values use Open+Write with the truncate flag. Mid-session edits target the `/p/app/thc/*` live mirror instead of flashing the profile.

**Change lighting:** `writeLantern`/`writeColorLight` build an `RgbtColor` and write `/p/app/ltrn/colr` (+ `startLantern` → `/p/app/ltrn/cmd [1]`, `lanternTime` → `/p/app/ltrn/time`); animations populate `/u/app/led/ca|aa|oa/*`; brightness via `ledBrightness`/`ledBrightnessSingle` (`/u/app/ui/lbrt`); stealth via `stealthMode` (`/u/app/ui/stlm`). Live preview via `/p/app/led/pclr`.

---

## 4. Lighting
- **Color model:** `RgbtColor` (RGB + a fourth "T" channel), encoded as **`rgbtApi2`** (modern) or **`rgbtApi1`** (older series) for `/u/app/hc/{n}/colr` and `/p/app/ltrn/colr`. This is the official equivalent of MinceWare's Proxy CBOR color docs and puffsn0w's legacy 8-byte colors — the real on-wire form is a versioned RGBT structure, not raw RGB and not CBOR. (Exact byte layout of rgbtApi1/2 not fully decoded; [UNCONFIRMED — needs the encoder traced or a device].)
- **Animation/mood system:** three parallel user arrays — `/u/app/led/ca/{0..7}` (`rgbArray`, colors), `/u/app/led/aa/{0..5}` (`anim`, animation descriptors), `/u/app/led/oa/{0..7}` (`uint32Array`, per-LED offsets). MinceWare's offset constants (e.g. 18773, 17067 …) correspond to the `oa` offset array. There is also a `led3ColorPtr` type.
- **Brightness (resolves Priority 4 conflict):** `/u/app/ui/lbrt` is a **`uint8Array`** (multi-byte). The read mapper is `ledBrightness:(t,e)=>{ t.brightness = e[2] }`, and `readDeviceBrightness()` does `const [,,t] = await read('ledBrightness'); return t` — i.e. the app treats **index [2]** of the array as the device brightness. A single-value accessor `ledBrightnessSingle` on the same path also exists (used by `writeDeviceBrightness`). So: it is an **array**, and the significant byte is index **2**. puffsn0w's "4 zones" is right that it is a byte array; its specific labels `[base, mid, glass, logo]` are **not** found in the official app (`BaseZone` in the bundle is an unrelated drag-and-drop UI component). MinceWare writing `[v,0,0,0]` puts the value at index 0, which the official app would **not** read back as brightness (it reads index 2) — a concrete interop correction. Range 5–255.
- **Lantern timeout:** default `7200` s on enable, max `86400` s. Matches report 03.
- **Stealth / lantern** mutually exclusive (consistent with report 03).

---

## 5. Heat control
- **Mode commands `/p/app/mc` (authoritative, resolves Priority 4):** `MODE_COMMAND = { masterOff:0, sleep:1, idle:2, tempSelectBegin:3, tempSelectStop:4, showBatteryLevel:5, showVersion:6, heatCycleStart:7, heatCycleAbort:8, heatCycleBoost:9, factoryTest:10, bonding:11 }`.
  - **sleep = 1** (confirms puffsn0w). **Battery LED sweep = 5** (`showBatteryLevel`, confirms puffsn0w). **Power off = 0** (`masterOff`) — **mode 2 is `idle`, not power-off** (corrects puffsn0w's "2 = power off"). Start/stop/boost = 7/8/9 (confirms both). `factoryTest:10` and `bonding:11` are new and sensitive.
- **Operating states `/p/app/stat/id`:** uint8 enum. `HeatCycleActive` observed; the app renders display names from an operating-state enum. (Report 03's numeric state list — preheat 7, active 8, fade 9, ready 10, cooldown 11, etc. — is consistent with the device state machine; I did not fully isolate the numeric operating-state enum in the official bundle, so treat specific numbers as per report 03 / INFERRED. The enum I did capture — `Preserve/AllOn/AllOff/Breathing/Rising/Circling/HeatCycleActive/TempSelect/ChargeStart/Charging/…` — is the **LED pattern** enum, not the operating state.)
- **Temperature unit:** device values are **Celsius** (`TemperatureUnit.Celsius`; writes convert `{from, to:Celsius}`). Frequent °C constants 176 / 204 / 232 / 260 / 288 / 315 (≈ 349 / 400 / 450 / 500 / 550 / 599 °F) imply a working range of roughly **176–315 °C (≈350–600 °F)**, matching report 03's 350–600 °F. (Exact min/max clamps not isolated as single constants; INFERRED from the constant set.)
- **Times:** float32 **seconds** on the modern series (`/p/app/stat/elap`, `/stat/tott`, `/p/app/thc/time`, `/u/app/hc/{n}/time`). No tick/centisecond scaling on this series.
- **Boost / override:** `tempOverride` (`/p/app/tmpo`) is a **float32 °C delta** (converted from °F input). I did not find a hard app-side numeric clamp on tmpo in the bundle; puffsn0w's "~+15 °F firmware cap" and sign behaviour remain **[UNCONFIRMED — needs a device]**. `htr/tcmd` (heater command) exists as the read-back/verification path (confirms puffsn0w's verification approach).
- **Ramping / curves:** the official app drives multi-step heat through the `/p/app/thc/*` live-session mirror and `tempOverride`/`timeOverride` (no per-step profile flashing), which matches report 03's recommended no-flash executor. Default factory heat profiles were not isolated as a literal table in the bundle; the welcome/cleaning assets confirm per-model content but not default temps ([UNCONFIRMED] exact factory profile values).

---

## 6. Settings, device care, maintenance
- **Device care writes:** `deviceName` (rename, `/u/sys/name`), `utcTime` (clock, `/p/sys/time`), `maxBattSoc` (charge limit, **float32 %**, `/u/bat/msoc`), low-batt warning (`/u/app/lbws`, float32, minApi 'AV'), `stealthMode`, forget bonds (`/p/app/bt/delb`).
- **Diagnostics reads:** fault log `/p/logv/flt/*` **and an audit log `/p/logv/aud/*`** (second log stream, new vs report 03), coil `/p/htr/res`+`/bres`, heater `/p/htr/pwr|duty|iavg|vavg|stet|tcrt|chdt|dsd`, battery health `/p/bat/cap|imp|impt|volt|curr|temp`, charger `/p/bat/chg/stat|etf|elap|iout|src`, magnet `/p/mags/on`+`/p/magm/bfld`, identity `/p/sys/hw/mdcd|ver|ser` + `/p/sys/bt/mac`.
- **Service/factory (not for normal use):** `/p/htr/tun/*` and `/p/htn/*` writable heater calibration; `/p/app/facr` factory reset; `MODE_COMMAND.factoryTest:10`.

---

## 7. Network / backend (note only — not probed)
- API base `https://api.puffco.app`; endpoints seen as strings: `/v1/device-token`, `/v1/users` (account + per-device token). Static media on `https://assets.puffco.app` (cleaning videos `/cleaning/PeakPro`, `/cleaning/proxy`; welcome videos for colorways daybreak, desert, flourish, glacier, guardian, indiglow, plasma, storm; `opal` on an S3 bucket).
- Links to `puffco.com` storefront and `puffco.com/pages/path-browser-ios-instructions` (the iOS WebBLE "Path" browser).
- Analytics/telemetry: Sentry (error tracking, release "Puffco@3.14.3"), Amplitude, Segment, Firebase, Google tag. A cannabis app shipping 5 analytics SDKs is a privacy consideration for Terpy to avoid.

---

## 8. Device models and firmware

| Dimension | Values (CONFIRMED) | Notes |
|---|---|---|
| Internal series/type codenames | `og`, `xl`, `3d`, `toad` (map `{1:'og',2:'xl',3:'3d',4:'toad'}`); Peak Pro variants `pikachu`, `raichu`, `peach`; Proxy = `toad` | `series==='toad'` ⇒ Proxy |
| Commercial names | "Peak Pro" (default product name `'OG'`), "Proxy", "Pivot" | `getCommercialProductName({series,type,product})` |
| Proxy editions (marketingName) | Onyx, Onyx Core, Haze, Pine, Pine Core (+ colorways: desert, plasma, guardian, indiglow, flourish, glacier, storm, daybreak, opal from assets) | productCode→marketingName map |
| Chamber type `/p/htr/chmt` | 1 = OG / Classic, 2 = XL (3DXL), 3 = 3D, 4 = Proxy (toad) | also detected by coil resistance ranges (Performance 2–6521, XL 6522–13043, …) |
| Model code | `/p/sys/hw/mdcd` (uint32) → product catalog `{type, productCode, modelCodes[]}` | |
| LED API tiers | `toad → log-2`, `peach/pikachu/raichu → log-1`, plus `led-api-3` | drives rgbtApi1 vs rgbtApi2 |
| Firmware revision | `/p/sys/fw/ver`; compared via `revisionStringToNumber` over an alphabet. Report 03's alphabet `ABCDEFGHJKMNPRTUVWXYZ` is present (one of several variants) | api-series word = `/p/sys/fw/api`, split `>>16` / `&0xFFFF` |
| Protocol gating | firmware rev ≥ `'AB'` ⇒ **Lorax**; older ⇒ **Flat** | `isLorax = appVersionNumber >= revisionStringToNumber('AB')` |
| OTA | SiLabs OTA service `1d14d6ee…` + PUP/Pikachu bootloader states declared; account `device-token` | transfer path not traced; **never download firmware** |

---

## 9. Reusable implementation notes (pseudocode)
```
# Framing
cmd   = [seq_lo, seq_hi, opcode, ...payload]           # write to 60133d5c; seq = (seq+1)&0xFFFF
reply = [seq_lo, seq_hi, status, ...data]              # notify 8dc5ec05; status 0 == OK else errno
event = [seq_lo, seq_hi, opcode, handle_lo, handle_hi, len, ...value]   # notify 43312cd1; ACK via 0x03

# Auth
seed  = cmd(0x00)                                      # GetAccessSeed -> >=16 bytes
token = sha256( key16 ++ seed[0:16] )[0:16]            # key16 = base64-decoded 'lorax' key (16 B)
cmd(0x01, token)                                       # UnlockAccess
apiWord = readShort('/p/sys/fw/api'); series=apiWord>>16; version=apiWord&0xFFFF

# Path I/O
readShort(path, off=0, max)  = cmd(0x10, [off16, max16, utf8(path)])         -> data
writeShort(path, off=0, flags, val) = cmd(0x11, [off16, flags8, utf8(path), 0x00, val])
statShort(path)              = cmd(0x12, utf8(path)) -> u32 size
# Large/growing writes: open(0x20, [flags, path]) -> handle; write(0x22,[h,off,val]); close(0x26,[h])
#   use flags.truncate (bit 2) when new length may exceed old

# Live telemetry (push)
h = open(0x20, [0, path]); watch(0x23, [h, period, round(ackMs/1.25), offset, size])
# device pushes events on 43312cd1 -> queue {seq,opcode} -> cmd(0x03, [ [seq16,op8] ... ]) to ACK

# Encodings: pick by firmware api-series. Modern series: temps float32 °C, times float32 s,
#   charge-limit float32 %, boost float32 °C-delta, brightness uint8Array (use index 2).
```
Notes: the official app knows encodings per api-series instead of detecting them — Terpy can do the same once it reads `apiSeries`, falling back to MinceWare's dual-format detectors (`G`,`Tr`,`wr`) for unknown series. Use watch for live values; keep heat writes on a high-priority lane. Treat status != 0 as a typed error (errno table §3.7).

---

## 10. Risks and dangerous writes (hard-block in Terpy)
- **`/p/app/facr` (factory reset)** and **`MODE_COMMAND.factoryTest:10`** — DANGEROUS. Never expose; ideally refuse to write these paths/values.
- **`/p/htr/tun/*` and `/p/htn/*` (heater calibration/model params)** — DANGEROUS. Writing these can mis-tune the heater (overheat / damage). Treat as read-only; hard-block writes.
- **`MODE_COMMAND.bonding:11`** and **`/p/app/bt/delb|tba|ufca|ufcc`** — change pairing/bonding state; confirm before use.
- **`/u/bat/msoc` charge limit** and **heater commands** — writing out-of-range values is a safety matter; clamp in °C and validate.
- **Unlock key** is embedded in the bundle (§3.4). It is required for interoperability with the owner's own device; keep it out of logs, reports and any network payload.
- Safety: like all these web apps, the official app's cutoffs run in the page; the device's own session timer is the real backstop. Terpy on iOS should enforce client-side interlocks (600 °F cutoff, stale-temp stop, hot-chamber and battery interlocks) and never rely on background BLE timing.

---

## 11. Confirm / correct report 03

| Claim | Report 03 said | Official app (Puffco Connect 3.14.3) says | Verdict |
|---|---|---|---|
| Number of protocol generations | Only Lorax documented (both apps implement Lorax only) | **Two: Flat (legacy per-characteristic) + Lorax (path VFS)**, selected by service presence, gated at firmware ≥ "AB" | corrected / extended |
| Event-char opcode map | MinceWare: OPEN 0x20 / WATCH 0x23 / CLOSE 0x26 / ACK 0x03 vs puffsn0w: 0x20=READ/0x21=WRITE/0x30=WATCH/0x31=UNWATCH; "treat both as unconfirmed" | **MinceWare is correct.** Full set: 0x00 seed,0x01 unlock,0x02 limits,0x03 ack,0x10 readShort,0x11 writeShort,0x12 statShort,0x20 open,0x21 read,0x22 write,0x23 watch,0x24 unwatch,0x25 stat,0x26 close,0x27 prune. puffsn0w's 0x20/0x21/0x30/0x31 refuted | **confirmed (MinceWare) / corrected (puffsn0w)** |
| WATCH parameters | `[handle,250,400,0,size]`, fields unknown; guessed 400=500 ms/1.25 | `[handle, period, round(ackTimeout/1.25), offset, size]` (10 B). period=250, ackTimeout=500 ms (400×1.25), offset=0, size | **confirmed + clarified** |
| Unlock handshake | SHA-256(key16 ‖ seed[0:16])[0:16] | Exactly that, via js-sha256; `GetAccessSeed`→token→`UnlockAccess` | **confirmed** |
| Unlock key | Both apps embed same 16-byte key | Official app embeds **two** 16-byte keys: `lorax` (Lorax) and `flatX` (Flat), base64 in object `u` | **confirmed + extended** |
| Command/reply framing | cmd `[seq16,op,payload]`; reply `[seq16,status,data]`, status 0 OK | Identical; status is errno-style (§3.7) | **confirmed** |
| Event framing | event `[seq16,op,body]`; watch body `[handle16,len8,value]`; ACK ≤60/30 ms | Identical (`[seq16,op]`, body `[handle16,len8,value]`, batch ACK sized to maxPayload/3) | **confirmed** |
| Truncate flag | MinceWare sets it; puffsn0w never does | Official app **uses truncate** (Open+Write grow) | **confirmed (MinceWare)** |
| `/u/app/ui/lbrt` brightness | MinceWare: 1 or 4 bytes `[v,0,0,0]`; puffsn0w: 4 zones `[base,mid,glass,logo]` | **uint8Array; app reads index [2]** as brightness; single-value variant exists. Zone *labels* not in official app; writing to index 0 is read back wrong | **corrected** |
| Time encodings | f32/f32c/f32m or tick/cs/t5/ms, detected per device | Modern Lorax series: **plain float32 seconds** for elap/tott/thc-time/hc-time. Different series differ (why detection was needed) | **corrected / clarified** |
| Mode codes 1/2/5 | puffsn0w: 1 sleep, 2 power off, 5 battery sweep ([UNCONFIRMED]) | `sleep:1` ✓, `showBatteryLevel:5` ✓, but `2 = idle`; **power off = masterOff 0** | **confirmed (1,5) / corrected (2)** |
| Charge limit `/u/bat/msoc` | MinceWare i32×100; puffsn0w float32 % | **float32 %** | **confirmed (puffsn0w) / corrected (MinceWare)** |
| Boost override `/p/app/tmpo` | puffsn0w: °C delta, firmware cap ~+15 °F | **float32 °C delta** (confirmed); numeric cap/sign still device-only | **confirmed (type) / still unknown (cap)** |
| Verification path `/p/app/htr/tcmd` | puffsn0w verifies live writes against it | Present as heater-command read; app's verification path | **confirmed** |
| Profile re-select `/p/app/hcs` | puffsn0w re-selects after idle temp write | `selectedHeatCycle` write exists; mid-session edits go to `/p/app/thc/*` instead | **confirmed (mechanism) / re-select-necessity still device-only** |
| Profile color encoding | MinceWare CBOR (Proxy) vs puffsn0w 8-byte | **RGBT (`rgbtApi1`/`rgbtApi2`) per api-series**; plus ca/aa/oa arrays for animation | **corrected (both approximate the same RGBT form)** |
| Firmware alphabet | `ABCDEFGHJKMNPRTUVWXYZ` | Present (among several variants) for `revisionStringToNumber` | **confirmed** |
| Manufacturer ID 0x0C03 | [UNCONFIRMED] scan hint | `3075` present in scan-filter code → native scan can filter on it | **confirmed** |
| Chamber types | 0 none,1 Peak orig,2 3DXL,3 3D,4 Proxy | `{1:og,2:xl,3:3d,4:toad}` + resistance-range detection | **confirmed** |
| Pikachu fallback / OTA UUID | declared only | Flat/Pikachu is a real second protocol (per-char base+suffix); OTA declared | **confirmed / extended** |

---

## 12. Community cross-check
- **PuffcoBLE** — PyPI `puffcoble` (repo `github.com/Fr0st3h/PuffcoBLE`), a Python Lorax SDK on `bleak`. Its docs describe typed reads (e.g. `/p/app/thc/temp`), raw reads, and **`write_short(path, num, num, bytes)`** — matching the official `writeShort(path, offset, flags, value)` signature exactly — with example paths `/p/sys/fw/ver`, `/p/app/thc/colr`, `/u/app/ui/lbrt`, plus "unlock key generation / Lorax access unlock". Independent confirmation of the opcodes, path set, writeShort layout and handshake. https://pypi.org/project/puffcoble/ · https://github.com/Fr0st3h/PuffcoBLE
- **puffsn0w's own comment** cited "aligned 1:1 with puffco_py / Lorax firmware" (report 03 §C.3) — `puffco_py`/PuffcoBLE is that upstream.
- **melt-linux** (`github.com/Jen88uk/melt-linux`) — a Linux tool for the Puffco Proxy; its advice to "forget the Proxy in the OS Bluetooth menu, the app manages the connection" corroborates the bonding model (version-char read triggers bonding; the app owns the link). https://github.com/Jen88uk/melt-linux
- Colorway names in the bundle (desert, plasma, guardian, indiglow, flourish, glacier, storm, opal, daybreak) match Puffco's public Proxy/Peak Pro editions (press coverage of the Proxy Desert collection, Plasma launch, etc.).
- General web searches for the raw UUID `e276967f…` and a public opcode table returned no third-party page listing them; the four known clients (official, MinceWare, puffsn0w, PuffcoBLE) all use the same UUIDs and handshake. Agreement across all four is strong; no source contradicts the opcode map derived here.

---

## Evidence index (all strings are in `index-app.js` unless noted)
| Claim | Search string |
|---|---|
| Identity / version | `Puffco Connect` (`index.html`); `version: "3.14.3"` (`common.js`) |
| Two generations | `t.Flat="Flat",t.Lorax="Lorax"`; `PeakFlatDevice`; `LoraxDevice`; `isLorax(){return(this.appVersionNumber` |
| Opcode constants | `V=0,F=1,N=2,q=3,B=16,I=17,M=18,G=32,H=33,K=34,z=35,_=36,X=37,Y=38,Z=39` |
| Command frame builder | `runCommand=(e,t,i,o,l,u)=>` |
| readShort / writeShort / statShort | `readShort=async(e,t,i)=>`; `writeShort=async(e,t,i,s)=>`; `statShort=async e=>` |
| open / handle read/write/stat/close | `open=async(e,t)=>`; `read(e,t){`; `async write(e,t){`; `async stat(){`; `J=async(e,t,n)=>` (close) |
| watch params | `async watch(t,n,i,s=500){` |
| ack events / prune | `ackEvents=async()=>`; `pruneFileHandles=async` |
| reply parse | `reply=e=>{...getUint16(0,!0)...getUint8(2)...e.slice(3)` |
| event parse | `unackedEvents.push({sequence:i,opcode:s})`; `Truncated Lorax watch event` |
| handshake | `w=async(i,t)=>`; `n[i]=t.charCodeAt(i),n[i+16]=o[i]`; `i.sha256.create().update(n).arrayBuffer().slice(0,16)` |
| keys (value not recorded) | `{flatA:`; `flatX:'`; `lorax:'` |
| error codes | `u=1,d=2,w=9,b=17,p=22,f=23,y=27,v=32,x=71`; `{[u]:'Permission denied'` |
| MODE_COMMAND | `MODE_COMMAND:{masterOff:0,sleep:1,idle:2,` |
| mc write | `writeCommand('modeCmd',c.Constants.MODE_COMMAND.masterOff)` |
| temp/time/charge/boost specs | `dataType:'float32',path:'/p/app/htr/temp'`; `path:'/u/app/hc/0/time'`; `dataType:'float32',path:'/u/bat/msoc'`; `path:'/p/app/tmpo'` |
| brightness array + index 2 | `ledBrightness:Object.assign({attrs:n,dataType:'uint8Array',path:'/u/app/ui/lbrt'`; `ledBrightness:(t,e)=>{t.brightness=e[2]}`; `const[,,t]=await this.client.read('ledBrightness')` |
| lighting RGBT / arrays | `rgbtApi2`; `lanternColorApi2`; `userColorArray0`...`dataType:'rgbArray',path:'/u/app/led/ca/0'`; `userAnimArray0`...`'anim',path:'/u/app/led/aa/0'`; `'uint32Array',path:'/u/app/led/oa/0'` |
| write-command set | `writeCommand('factoryReset'`, `'selectedHeatCycle'`, `'deviceName'`, `'utcTime'`, `'stealthMode'`, `'lanternStart'`, `'tempOverride'`, `'timeOverride'`, `'tempHeatCycleBoostTempDelta'` |
| product model | `{1:'og',2:'xl',3:'3d',4:'toad'}`; `series==='toad'`; `marketingName:'Pine'`; `getCommercialProductName` |
| chamber by resistance | `ChamberType.Performance]:{minValue:2,maxValue:6521`; `ChamberType.XL]:{minValue:6522` |
| firmware alphabet / api split | `ABCDEFGHJKMNPRTUVWXYZ`; `apiSeries:t,apiVersion:s` (`i>>16`, `65535&i`) |
| manufacturer id | `3075`; `companyIdentifier:t.manufacturerCompanyId` |
| truncate flag | `LoraxOpenFlags.truncate` |
| backend / analytics | `https://api.puffco.app`; `/v1/device-token`; `/v1/users`; `SENTRY_RELEASE` (`common.js`); `amplitude`; `path-browser-ios-instructions` |
