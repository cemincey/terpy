---
title: Terpy — Master Build Prompt
version: 1.0
date: 2026-11-09
owner: Christian Mincey
status: ready for Milestone 0
---

# Terpy — Master Build Prompt

> **How to start:** open Claude Code in `C:\Users\cemin\OneDrive\Desktop\Terpy` and say: *"Read TERPY_MASTER_PROMPT.md and the reports in docs/research/, then run the Milestone 0 kickoff."* This file is the spec. The research it rests on lives in `docs/research/` (01 Emberline, 02 official Puffco protocol, 03 minceware + puffsn0w).

---

## 0. Your role and how to work

You are the lead iOS engineer for **Terpy**, a personal, sideloaded iPhone app that controls Puffco devices over Bluetooth LE. The owner (Christian) directs and tests; he is not an iOS specialist, so explain only what he needs to approve or test.

Working rules:

1. **One milestone per session** (§11). At the start of every session re-read this file, `docs/STATUS.md`, `docs/DECISIONS.md` and the research sections the milestone touches. Hand state forward through those files, never chat history.
2. **Windows only on the owner's side.** Give PowerShell (or Git Bash) commands. Every macOS step runs in CI. Never ask the owner to run a Mac command.
3. **Full files, not snippets.** For each file you create or replace, state its type, path and how to test it.
4. **Verify the real thing.** TerpyKit logic is tested locally with `swift test`. UI is verified from CI simulator screenshots that you download and inspect yourself. Device behavior is verified by the owner with the on-device script you write (`docs/ON_DEVICE_TESTS.md`). Compiling is not "done".
5. **Milestone close-out:** what should now work, the 2–3 likeliest mistakes, a short "built so far" list. Update `docs/STATUS.md`.
6. **Budget is $0.** Ask before any paid service, any new external service, or anything public (public repo, hosted IPA, published page).
7. **Secrets never enter git, prompts or notes** (§12.3).
8. **Decisions:** log each in `docs/DECISIONS.md` (date, decision, why, alternatives). Propose significant architecture decisions for the vault's `30 Decisions/` folder; the owner approves vault writes.
9. **When reality disagrees with this spec** (the Proxy behaves differently, an iOS limit blocks a feature), stop, show the evidence, propose the alternative, record the decision. Never silently drop a feature; move it to a later milestone.
10. **Ambiguity:** state which reading you took.
11. **Keep token use low:** no subagent swarms unless the owner asks; small, focused sessions.

---

## 1. What Terpy is

A native SwiftUI app that gives full, local control of a Puffco over BLE, with no account, no cloud and no social feed:

- **Heat:** start/stop/boost heat cycles, live temperature and timers, presets (Max Vapor, Flavor, Balanced and more), app-driven temperature ramping.
- **Profiles:** unlimited saved profiles in the app; rename, organize, and write any of them to the device's profile slots, with backup and read-back verification.
- **Lighting:** deep LED customization within what each device supports, per-phase lighting (idle, preheat, ready, active, cooldown), saved lighting presets.
- **1v1 Faceoffs:** Emberline-style head-to-head skill matches against affectionate parody bots (Snoop Dogg, Willie Nelson, Kid Cudi, Chief Keef and more), scored on **technique** — draw steadiness, timing, consistency and hitting the profile's intended temperature — not on how much anyone consumes.
- **Settings:** every device setting the official app exposes, device care and maintenance tracking, and full control of Terpy's own behavior.
- **Background:** keeps working with the phone locked or Terpy in the background while the device is nearby: sessions log, scores count, Live Activity shows the heat cycle (the capability Emberline floated as a sideload app).
- **Three themes:** Glassware (glass UI), Soft Clay (neumorphism), Tagged (maximalist graffiti, kept tasteful).

Reading taken of the owner's "full control over the puffco itself and the web software": parity with every device control in the official puffco.app, plus full control of Terpy's own software settings.

---

## 2. Locked decisions (owner, 2026-11-09)

| # | Decision | Consequence |
|---|---|---|
| D1 | **Native SwiftUI**, Swift 6, chosen by the owner over Expo/React Native. | Best iOS integration (CoreBluetooth background, Live Activities, Liquid Glass). The app target can only compile on macOS, so all app builds run in cloud CI. Mitigation: everything that isn't UI or CoreBluetooth lives in **TerpyKit**, a pure-Swift package that builds and tests on Windows. |
| D2 | **Windows-only development.** No Mac. | CI on GitHub Actions macOS runners builds, tests, screenshots and packages the IPA. `gh` CLI moves artifacts back to Windows. |
| D3 | **Free Apple ID signing**, sideloaded. | Unsigned IPA from CI, signed on Windows/iPhone by Sideloadly or SideStore. 7-day expiry, 3 active sideloaded apps, 10 App IDs per 7 days, no Push Notifications, no iCloud entitlement. Terpy shows its own signing-expiry countdown. |
| D4 | **Primary hardware: Puffco Proxy** (the only device the owner has). | Proxy is the acceptance target. Peak Pro (and any other BLE model in the protocol research) is implemented from the protocol docs and marked *untested on hardware* in the UI and docs. |
| D5 | **No backend, no accounts, no social.** 1v1 is against local bots. | All data on device; backups to Files. |
| D6 | **Budget $0.** | Free tiers only; owner approves any exception. |
| D7 | **Deployment target iOS 18.0**; Liquid Glass APIs on iOS 26+ with material fallbacks below. | Confirm the owner's iPhone model and iOS version at kickoff; if it runs iOS 26+, offer to raise the target and drop fallbacks. |
| D8 | **Xcode project generated by XcodeGen** from `project.yml` in CI. | No hand-edited `.pbxproj` from Windows. |

---

## 3. Research digest

**Research status.** Four web apps were studied. [Report 03](docs/research/03-minceware-and-puffsn0w.md) (minceware + puffsn0w) is the protocol source. [Report 01](docs/research/01-emberline.md) covers Emberline's product/UX, scoring and 1v1 design. A puffco.app protocol cross-check ([report 02](docs/research/02-puffco-official-protocol.md)) confirms or corrects §6 and §13. Treat all protocol detail as learned from public web clients for interoperability with the owner's own device, and verify it on the Proxy (§13) before relying on it.

**The two apps analyzed.**
- **MinceWare** (`minceware.cemincey23.workers.dev`) is the **owner's own app** — a Preact/Vite PWA on his Cloudflare Worker, manifest "Puffco Proxy controller", built with Claude. It is the more careful of the two implementations: per-value binary-format detection, read-after-write verification everywhere, a command pipeline, optional push notifications, and real CBOR animated lighting for the Proxy. **Terpy's device layer is modeled on it**, and its lighting/scoring code is the owner's own to reuse.
- **puffsn0w** (`puffsn0w.terpscoops.com`) is a public Vercel + Supabase PWA (v6.0.0) on the same protocol core. Its standout pieces are a keyframe heat-curve editor with QR sharing and an adaptive curve "governor" that verifies each setpoint against the heater's own command path and falls back to a boost-offset path. Its protocol code is otherwise looser (fixed float encodings, no truncate flag, flash writes per run); take its *ideas*, not its shortcuts.

**Emberline (report 01) — the faceoff and background-app precedent.** A hand-written single-page app on GitHub Pages with a Supabase backend; its source repo is public (`github.com/Emberlineapp/emberline`) and it uses the same LoRaX protocol. What Terpy borrows:
- **Bots are a real mode** ("Practice vs Ember Bot"), which confirms Terpy's 1v1-vs-bots direction.
- **Duel structure:** realtime rounds where the pre-match countdown *is* the preheat, in timed or survival-clock modes, and the round clock **pauses when the device is too hot** — a safety behavior Terpy adopts (§7.8.2).
- **Native background wrapper:** an iOS `BackgroundTracker` keeps BLE alive while the web page is frozen, with a Live Activity and widgets — exactly the web-vs-native gap Terpy closes natively (§4, §7.11).
- **Session gates and anti-abuse:** a session counts only if it is long and hot enough; a daily points cap with a lockout; server-side validation. Terpy keeps the quality gate (§7.3) and a per-day rating cap (§7.8.5).
- **What Terpy does differently:** Emberline's score rewards consumption (longer "blinker" draws and more draws score higher). Terpy's Rip Score rewards *technique* instead (§7.8.3); the Emberline formula is reference, not a model to copy.

**What the build rests on.**
- Both speak the **Lorax GATT protocol**: one primary service, a write "command" characteristic and a notify "reply" characteristic, a SHA-256 challenge-response unlock, and a virtual filesystem of string paths (e.g. `/p/app/mc`, `/p/app/htr/temp`). Full detail in §6.
- Neither app has a faceoff/bot mode, so §7.8 is new — but the telemetry a faceoff needs is already proven in these apps: adaptive draw-sensor normalization, puff counting, and temperature-dip pull detection.
- The two apps disagreed on several encodings; the **official "Puffco Connect" app (report 02, v3.14.3, Expo/React Native Web) resolved most in MinceWare's favor** — confirmed opcode map, watch params, brightness index, charge-limit format and mode codes (see §6). A few numeric details still need the Proxy (§13).
- Both embed the same 16-byte handshake key; §12.3 covers using it without it ever entering git or chat.
- **Lineage:** neither credits a source; shared idiosyncratic heuristics suggest a common origin (one comment points at a `puffco_py`/Lorax lineage). Not important for the build.

---

## 4. iOS platform constraints and how Terpy handles them

| Constraint | Handling |
|---|---|
| iOS Safari has no Web Bluetooth, which is why the web tools need Bluefy/WebBLE. | Native CoreBluetooth. |
| Background BLE runs only with `UIBackgroundModes: bluetooth-central`; the app is woken per BLE event for a few seconds; no timers in the background; the system may terminate the app; a user force-quit stops background relaunch. | Event-driven design: subscribe to device notifications so each change wakes Terpy. Use state preservation and restoration (`CBCentralManagerOptionRestoreIdentifierKey`). Keep a pending `connect()` to claimed devices so iOS reconnects when they come back in range. Prefer **device-side** lighting and settings that run without the phone; app-driven effects (ramps, streamed lighting) run only while Terpy is foregrounded or being woken by an active cycle's notifications. Tell the owner not to force-quit Terpy. |
| Simulator has no Bluetooth. | `MockPuffco` virtual device in TerpyKit, plus a **Demo mode** in the app (launch argument `-demo` and a Settings toggle) used for screenshots, UI tests and trying features without hardware. |
| Free Apple ID: 7-day certificates, 3 active apps, 10 App IDs/week, no Push, no iCloud entitlement; sideload tools rewrite bundle and App Group IDs. | One app target plus **one** extension target. Read the App Group ID at runtime from an Info.plist key and degrade gracefully if the container is missing. Parse `embedded.mobileprovision` for `ExpirationDate`, show "Signing expires in N days" in Settings → About and notify 24 h before. Backups go to a user-picked Files folder (iCloud Drive works through the document picker without the iCloud entitlement). |
| Live Activities can only be **started** while the app is in the foreground; updates are allowed while the app runs in the background; no push updates without APNs. | Start a Heat Cycle activity when a cycle starts from the app. Offer a long-lived **Session activity** ("Proxy connected") started in the foreground that then reflects cycles started from the device button while Terpy is backgrounded, within the system's duration limits. `[UNCONFIRMED: verify current ActivityKit duration and background-start rules on the owner's iOS version]` |
| Widgets and controls can't hold a BLE connection. | Widgets read a shared JSON snapshot that the app writes. Live Activity buttons use `LiveActivityIntent`, which runs in the app's process, so Stop/Boost can reach the connection. `[UNCONFIRMED: confirm on device]` |
| Developer Mode is required for sideloaded dev-signed apps. | Covered in the sideload guide (§9.4). |

---

## 5. Architecture

### 5.1 Repo layout

```
Terpy/
  TERPY_MASTER_PROMPT.md          this spec
  CLAUDE.md                       short: read this spec + docs/STATUS.md first
  project.yml                     XcodeGen spec (source of truth for the Xcode project)
  Packages/TerpyKit/              pure Swift package, builds on Windows and macOS
    Package.swift
    Sources/TerpyKit/
      Protocol/     framing, opcodes, paths, value codecs, auth, legacy map
      Device/       DeviceSession actor, model + capability table, write queue, limits
      Heat/         cycle state machine, session recorder, draw detector, ramp engine
      Profiles/     models, validation + clamping, slot-sync planner, slot sets
      Lighting/     lighting model, per-device encoders, animation compiler
      Faceoff/      scoring, bot engine, personas loader, rating
      Care/         maintenance rules, reminder scheduler (pure logic)
      Persistence/  repository protocols, backup schema + migrations
      Mock/         MockPuffco virtual device with a thermal model
      Util/         units, seeded RNG, Clock abstraction, LogSink
    Tests/TerpyKitTests/
  App/
    TerpyApp.swift
    BLE/            CoreBluetoothTransport, ConnectionManager, restoration
    Stores/         @Observable stores (Device, Heat, Profiles, Lighting, Faceoff, Stats, Settings, Theme)
    Features/       Home, Heat, Lights, Faceoff, Stats, Settings, Onboarding (one folder each)
    Theme/          Theme tokens, the 3 themes, component styles
    Components/     themed components (Dial, Gauge, Card, Button, Toggle, Slider, Segmented, Sheet, TabBar, Badge)
    Persistence/    SwiftData models + repositories implementing TerpyKit protocols
    Resources/      Assets.xcassets (3 app icons), Fonts/ (+ OFL licenses), Personas.json, Presets.json
  Extensions/TerpyWidgets/        WidgetKit widgets + Live Activity + iOS 18 controls (one target)
  UITests/TerpyScreenshots/       launches Demo mode and captures every key screen per theme
  Config/                         Base.xcconfig, Secrets.example.xcconfig (Secrets.xcconfig is gitignored)
  scripts/                        PowerShell: extract-protocol-constants.ps1, fetch-ci-artifacts.ps1, new-release.ps1
  .github/workflows/              ci.yml (build + tests), screenshots.yml, ipa.yml
  docs/
    research/                     the three research reports (read-only inputs)
    STATUS.md  DECISIONS.md  ON_DEVICE_TESTS.md  PROTOCOL_NOTES.md (what the Proxy actually did)
```

### 5.2 TerpyKit (Windows-testable core)

- Imports Foundation only (plus a hash library if the auth needs one: `swift-crypto`'s `Crypto` module, which uses CryptoKit on Apple platforms; if it won't build on Windows, a small pure-Swift implementation verified against published test vectors).
- **No** UIKit, SwiftUI, CoreBluetooth, SwiftData or ActivityKit imports. Those live in the app.
- Talks to hardware only through `protocol PuffcoTransport` (connect, discover, write, subscribe, MTU, an `AsyncStream` of events). `CoreBluetoothTransport` (app) and `MockTransport` (TerpyKit) implement it.
- Deterministic: inject `Clock` and a seeded RNG everywhere, so draw detection, ramps, scoring and bots are reproducible in tests.
- Owns 100% of protocol, heat, ramp, profile, lighting-encoding, scoring and bot logic.
- `swift build` and `swift test` must pass on Windows before any push.

### 5.3 BLE layer (app target)

- One `CBCentralManager` with a restore identifier; delegate callbacks bridged into the `PuffcoTransport` stream.
- Scan with the service UUID filters from §6. Show only Puffco devices. **Connect only to devices the owner has claimed** in onboarding; never auto-connect to unknown devices (a stranger's Puffco nearby must be invisible to Terpy's controls).
- Auto-reconnect: keep a pending connect to the last claimed device; back off 1 s → 2 s → 5 s → 15 s after failures while foregrounded.
- Use `maximumWriteValueLength(for:)` for chunking; the write type per characteristic follows §6.
- All I/O goes through one serialized request queue in `DeviceSession` (TerpyKit): per-request timeout 2 s, at most 2 retries for idempotent reads, **no automatic retry for heat start**.

### 5.4 App layer

- SwiftUI with Observation (`@Observable` stores, `@MainActor`). One `NavigationStack` per tab. Tabs: **Home · Heat · Lights · 1v1 · Settings**. Stats/History opens from Home.
- Persistence: SwiftData models mapped to TerpyKit's plain `Codable` structs through repository protocols. Telemetry series are stored as compact binary blobs per session.
- Swift Charts for history; Core Haptics for patterned feedback; `UNUserNotificationCenter` for local notifications.

### 5.5 Extension target (`TerpyWidgets`, the only extension)

- Widgets (Home + Lock Screen): device status and battery, last session and Rip Score, faceoff rank. Data comes from the shared snapshot file; reload timelines when the app writes it.
- Live Activity + Dynamic Island: heat cycle (phase, temp, progress ring, profile color, Stop/Boost buttons) and faceoff round status.
- iOS 18 Control Center control "Preheat in Terpy" that opens the app and starts the chosen profile after a confirmation tap (stretch, M9).

### 5.6 Concurrency, errors, logging

- Swift 6 language mode, strict concurrency. `DeviceSession` is an actor; stores are `@MainActor`.
- Typed errors (`TerpyError`: transport, timeout, auth, protocolError(code), outOfRange, notSupported(capability), unsafeWrite). Every user-facing error has plain-language text and a next step.
- `LogSink` in TerpyKit, `os.Logger` in the app, and a ring buffer of the last 5,000 BLE frames (hex, auth bytes redacted), exportable from Settings → Advanced → Diagnostics.

---

## 6. Device protocol: implementation rules

**Framing.** The Puffco exposes an undocumented BLE GATT API. Terpy speaks it only to interoperate with the owner's own device — the same API the official app and the two web clients use. The constants below were read from public web clients (report 03); they are facts about a wire format, not copied code. Implement the behavior in Swift from scratch, verify every value on the Proxy (§13), and keep the device-safety floor (§12.1) above all of it.

**6.1 Transport (CONFIRMED in both apps).**
| Role | UUID | Notes |
|---|---|---|
| Primary service ("Lorax") | `e276967f-ea8a-478a-a92e-d78f5dd15dd5` | — |
| Command (write, no-response preferred) | `60133d5c-5727-4f2c-9697-d842c5292a3c` | fall back to write-with-response on error |
| Reply (notify) | `8dc5ec05-8f7d-45ad-99db-3fbde65dbd9c` | subscribe before unlocking |
| Version (read once) | `05434bca-cc7f-4ef6-bbb3-b1c520b9800c` | read after connect to trigger iOS pairing; ignore errors |
| Event (notify, optional) | `43312cd1-7d34-46ce-a7d3-0a98fd9b4cb8` | push/watch; polling works without it |
| "Pikachu" fallback service | `06caf9c0-74d3-454f-9be9-e30cd999c17a` | the legacy "Flat" generation (firmware < "AB"); out of scope for the Proxy — see Generations below |

Declared but unused: a "PUP" service, a SiLabs OTA service, standard Device Information (`180a`). Manufacturer ID `0x0C03` (3075) is confirmed in the official app as a scan hint (whether the Proxy actually advertises it is device-only — §13).

**Generations.** The device has two protocol generations — **Flat** (legacy) and **Lorax** (modern) — selected by firmware (Lorax at firmware ≥ "AB"). The Proxy is Lorax: build Lorax, and treat Flat as out of scope unless an old Peak Pro needs it. Value encodings are keyed to the firmware api-series, so read firmware first and pick the matching encoding (report 02).

**6.2 Discovery.** CoreBluetooth `scanForPeripherals`. If the Proxy advertises the service UUID, filter on it; else scan broadly and match name prefixes `Puffco`, `Peak`, `PEAK`, `Proxy`, `PROXY`, `Pivot`, `PIVOT`. Show only Puffco devices; connect only to a device the owner has **claimed** (§5.3).

**6.3 Framing (CONFIRMED).** Command `[seq uint16 LE][opcode uint8][payload…]`; `seq` increments, wraps at 16 bits, skips 0. Reply `[seq uint16 LE][status uint8][data…]`; `status == 0` is OK; match by `seq`; 3000 ms timeout. Use `maximumWriteValueLength(for:)` for sizing.

**6.4 Opcodes** (CONFIRMED against the official app — report 02; this is the authoritative map, and puffsn0w's differing watch set is wrong): `0x00` SEED, `0x01` UNLOCK, `0x02` LIMITS, `0x03` ACK, `0x10` readShort, `0x11` writeShort, `0x12` statShort, `0x20` OPEN, `0x21` read, `0x22` write, `0x23` WATCH, `0x24` unwatch, `0x25` stat, `0x26` CLOSE, `0x27` prune. Short read/write carry most values: readShort ← `[offset uint16=0][maxLen uint16 LE][path UTF-8]`; writeShort ← `[offset uint16=0][flags uint8][path UTF-8][0x00][value…]`, flags create=1 / exclude=2 / **truncate=4** (set truncate for every variable-length value). Watched values use OPEN (→ handle) then WATCH `[handle, period, ackTimeout÷1.25, offset, size]` (five u16) on the event characteristic `43312cd1`, with ACK batching and CLOSE/prune to end. **This push path is core in the official app, not experimental** — Terpy can use it as the primary way to get state/temp/draw updates.

**6.5 Unlock (CONFIRMED).** SEED → `token = SHA-256(key16 ‖ seed[0:16])[0:16]` → UNLOCK with the token. CryptoKit `SHA256` in the app; SwiftCrypto with a **fixture** key in TerpyKit tests. The official app carries two 16-byte keys — `lorax` (modern) and `flatX` (legacy Flat generation); the Proxy uses the Lorax key. Key handling: §12.3.

**6.6 Value formats — detect per value, per device (CONFIRMED; port these).** Puffco encodes the same logical value differently across models/firmware, so never assume a fixed encoding:
- `G(bytes, scale, plausibleRange)`: 4 bytes → try int32/scale and float32; return whichever single interpretation is plausible, null if ambiguous; write back in the detected format, then read-back-verify.
- Chamber temp: float32 °C if finite in −80…520 (reject |f|<0.001), else int32/10 if |i|≤6000.
- Profile temp: float32 150…400 ("f32") or int32 1500…4000 ("i10").
- Time: the official current-firmware app uses plain **float32 seconds**. Older firmware varies (integer `{u32, cs, t5, ms}` / float `{f32, f32c, f32m}`), and the encoding is fixed per firmware api-series — so prefer the known encoding for the detected firmware and keep §6.8 learning as a fallback. Never write a time in an unproven unit.
- Cache detected formats per peripheral identifier.

**6.7 Paths.** The full table (40+ paths with types, units, ranges, access) is in report 03 §A.4.4 / §B.4.5 — **port it verbatim into `TerpyKit/Protocol/Paths`.** The essential ones:

| Name | Path | Encoding | R/W | Meaning |
|---|---|---|---|---|
| state | `/p/app/stat/id` | u8 enum (§7.3) | R | operating state |
| temp | `/p/app/htr/temp` | °C f32 or i32/10 | R | chamber temperature |
| target | `/p/app/htr/ttag` | °C f32 or i32/10 | R | session target |
| heaterCmd | `/p/app/htr/tcmd` | °C f32 or i32/10 | R | what the heater is aiming for (ramp verification) |
| liveTarget | `/p/app/thc/temp` | °C, detected | R/W | running-session target (no flash write) |
| liveTime | `/p/app/thc/time` | learned unit | R/W | running-session duration |
| boostOverride | `/p/app/tmpo` | °C delta | R/W | boost offset (ramp fallback; cap/sign device-only — §13) |
| elapsed / total | `/p/app/stat/elap`, `/tott` | u32/f32, learned unit | R | session clock / length |
| battery | `/p/bat/soc` | multi-format | R | state of charge % |
| charging | `/p/bat/chg/stat` | u8 (≤1 = charging) | R | charge status |
| dabs | `/p/app/odom/0/nc` (fallback `/p/app/info/dtot`) | f32/u32 | R | lifetime dabs |
| mode | `/p/app/mc` | u8 | W | 0 power-off, 1 sleep, 2 idle, 5 battery-sweep, 7 start, 8 stop, 9 boost, 10 factory-test (DANGEROUS — §12.1) |
| profile | `/p/app/hcs` | u8 0–3 | R/W | active slot |
| profile fields | `/u/app/hc/N/{name,temp,time,colr,btmp,btim}` | see §7.6 | R/W | per-slot settings |
| drawSensor | `/p/app/led/dif` | `G(·,4096)` | R(watch) | **draw/inhale sensor** (faceoff input) |
| previewColor | `/p/app/led/pclr` | CBOR | W | live color preview (Proxy) |
| lantern | `/p/app/ltrn/{cmd,colr,time}` | see §7.7 | R/W | lantern on/off, color/mood, timer |
| brightness | `/u/app/ui/lbrt` | uint8 array, value at index [2] | R/W | LED brightness (official app reads [2]; not semantic zones) |
| stealth | `/u/app/ui/stlm` | u8 0/1 | R/W | LEDs dark while heating |
| chamber | `/p/htr/chmt` | u8 (0 none,1 standard,2 3DXL,3 3D,4/5 Proxy) | R | chamber type (Proxy detection) |
| coil res / base | `/p/htr/res`, `/bres` | `G(·,1e4)` Ω | R | coil health |
| chargeLimit | `/u/bat/msoc` | float32 % | R/W | max charge % |
| clock | `/p/sys/time` | u32 epoch s | R/W | device clock |
| faults | `/p/logv/flt/*` | entries `[epoch u32][code u8]` | R | fault log (codes 0–17) |
| delBonds | `/p/app/bt/delb` | u8 1 | W | forget all pairings |

**6.8 Time-unit learning.** Combine both apps: majority vote across the 4 slots (exclude the preset slot unless nothing else answers); confirm by timing `/p/app/stat/elap` with two readings ≥4 s apart that agree twice and fall in a rate band (≈1×, ×100, ×200, ×1000 /s). Cache per device. On Proxy prefer `t5` if a profile fits it.

**6.9 Step sequences (CONFIRMED; model on MinceWare).**
- **Connect+auth:** GATT connect (3 tries, 700·n ms) → service (2 tries, 600 ms) → command+reply chars → read version char (ignore errors) → subscribe reply → wait 80 ms → SEED→token→UNLOCK → read state; if silent: wait 700 ms, restart notifications, re-unlock, re-read; then LIMITS (optional pipeline) → read device info (fw, name, chamber, profile-0 color for Proxy detection) → all 4 slots → **first-connect byte-exact backup of all slots**.
- **Read loop:** state(1), temp(4), target(4 every 4th), draw(4), elapsed(4), total(4); 200 ms heating / 700 ms idle; vitals every 15 s idle.
- **Start:** interlocks (state not cooldown/error/off/booting; a temp has been seen; chamber ≤480 °F; battery ≥12% or charging) → write `/p/app/mc` ← [7], optimistic UI, revert if refused. **Explicit user action only.**
- **Stop:** set a 2500 ms guard, write [8] three times 45 ms apart; if all fail, tell the user to press the device button.
- **Boost:** only while heating and only if target+delta ≤ warn limit → [9].
- **Write profile:** interlocks (not in a session; chamber ≤480 °F) → temp (detected format, read-back ±0.6 °C) → time (learned unit, ±0.5 s) → name (≤16, truncate, exact read-back) → Proxy color (CBOR, truncate, byte-exact read-back) → boost temp/time (verified). Re-select the slot afterward only if a device test shows it's needed (§13).
- **Lighting:** §7.7.

**6.10 Pin down on the Proxy first (§13):** whether mid-session `thc/*` writes are honored and how far `/p/app/tmpo` goes (cap/sign); whether profile edits need `hcs` re-selection; the numeric operating-state enum; the Proxy's lighting byte layout; and the default factory profiles. (The opcode map, watch params, brightness index, charge-limit format, mode codes and time encoding are settled from the official app — report 02.)

---

## 7. Feature spec

### 7.1 Onboarding and device claiming

1. Welcome → pick a theme (live preview of all three) → Bluetooth permission (explain why in one sentence).
2. Scan → list nearby Puffco devices with model, name and signal strength → tap to claim → connect + authenticate → read device info → name it in Terpy.
3. **First-connect backup:** read all device profile slots and lighting/settings into an automatic, timestamped backup before Terpy writes anything.
4. Optional thermal calibration (§7.8.3) so draw detection is tuned to this device.
5. Land on Home. Demo mode is offered for anyone without a device nearby.

### 7.2 Home dashboard

Composition (not a grid of identical cards): a hero **heat dial** in the center; a slim status rail (connection, battery and charging, current profile, device name); a primary action (Start heat / Stop); quick-preset chips; a "Today" strip (dabs, best Rip Score, faceoff record) that opens Stats.

The dial shows: target temp, live heater temp, a phase ring (preheat → ready → active → cooldown), time remaining and boost count. Tap the profile chip to switch profiles; long-press the dial to edit the active profile's temp/time with haptic detents.

### 7.3 Heat control and timers

- Start (explicit user tap only), Stop (always reachable: Home, Live Activity, faceoff screen), Boost (if supported: +temp/+time per §6).
- Live telemetry while a cycle runs: temperature graph, phase, elapsed/remaining, draw indicator, Rip Meter.
- Notifications when backgrounded: "Ready" (preheat done), "Cycle done".
- Session recorder: every cycle (started from Terpy or the device button) is logged with profile snapshot, telemetry series, boosts, detected draws and Rip Score. A cycle counts toward stats and faceoffs only if it ran ≥20 s and reached ≥450 °F (Emberline's quality gate); shorter or cooler cycles are logged but flagged "not counted".
- Timers beyond the device cycle: an optional "reload" countdown between dabs, and a session timer for multi-dab sessions.

**From the research (verify on the Proxy):**
- **Operating states** (enum on `/p/app/stat/id`): 0 idle, 1 off, 2 booting, 3 sleep, 5 idle, 6 select, 7 preheat, 8 active, 9 fade, 10 ready, 11 cooldown, 12 error, 13 idle. "Heating" = preheat, active, ready or fade. State 4 is undefined — don't assume it. (The official app confirms a numeric state enum but not the exact values; verify on the Proxy — §13.)
- **Commands** on `/p/app/mc` (CONFIRMED from the official app — report 02): 0 power-off, 1 sleep, 2 idle, 5 battery-LED-sweep, 7 start, 8 stop, 9 boost, and **10 = factory test — never send it** (hard-blocked, §12.1). puffsn0w mislabeled 2 as power-off; power-off is 0.
- **Limits** (both apps agree): 350–590 °F usable, **600 °F hard cutoff**, 15–120 s, 480 °F hot-chamber interlock, 12% battery minimum, ~700 ms hold-to-start, **4 s** stale-temperature stop (use MinceWare's 4 s, not puffsn0w's 15 s).
- **Emergency stop** (≤ once per 3 s): chamber ≥600 °F, no temperature for >4 s while heating, or device target > min(590, user max)+5 °F → stop, vibrate, toast.
- Time-left = total − elapsed in the learned unit; progress = elapsed/total (needs no unit).

### 7.4 Presets

Built-in, editable presets in `Resources/Presets.json`, each with a temp, duration, optional ramp and a suggested lighting preset. Values are starting points and are **clamped to the connected device's limits** (§6); the UI shows when a value was clamped.

| Preset | Target | Time | Ramp (start → end) | Intent |
|---|---|---|---|---|
| **Flavor** ("Terp Sipper") | 455 °F / 235 °C | 50 s | 440 → 470 °F, linear | Taste first; gentle rise keeps terpenes, more vapor at the end. |
| **Balanced** ("Happy Medium") | 510 °F / 266 °C | 40 s | 495 → 525 °F, ease-in | Taste and clouds in one. Default preset. |
| **Max Vapor** ("Cloud Chaser") | 575 °F / 302 °C | 35 s | 555 → 590 °F, plus a boost at 22 s if supported | Biggest clouds; harshest. |
| **Low & Slow** | 430 °F / 221 °C | 75 s | flat | Long, cool sips. |
| **Session** ("Pass It Around") | 500 °F / 260 °C | 90 s | 490 °F, step to 515 °F at 45 s | Several people or several draws. |
| **Rosin** | 470 °F / 243 °C | 45 s | 460 → 485 °F | Rosin and live rosin. |
| **Diamonds** | 545 °F / 285 °C | 40 s | 530 → 560 °F | THCa diamonds need more heat. |
| **Warm Q-tip** (care) | device minimum | 20 s | flat | Warms the chamber for a cotton-swab clean; not counted in stats or faceoffs. |

Users can duplicate a preset into a profile, edit it, and save their own presets.

### 7.5 Temperature ramping

- A `RampCurve` is a list of keyframes (seconds → °F) with interpolation (step, linear, ease-in, ease-out) and an optional boost schedule. The curve editor is a draggable graph with snapping to 5 °F and 1 s.
- TerpyKit's `RampEngine` turns a curve into a schedule of device writes, clamped to device limits and rate-limited (default ≥ 1.5 s between writes, configurable per device).
- Ramps need Terpy connected. If the connection drops mid-cycle, the device simply finishes its base cycle; Terpy logs "ramp interrupted".
- If the owner starts a slot's cycle from the device button and that slot is bound to a Terpy profile with a ramp, Terpy applies the ramp when it sees the cycle start ("ramp follows the slot").

**Two proven approaches (build the no-flash executor; offer both front ends):**
- **MinceWare — no flash writes.** Parametric shapes executed by writing the *running session* target `/p/app/thc/temp` and time `/p/app/thc/time`, never profile memory. Progress from elapsed/total. Shapes (offset °F vs progress p, intensity 0.5–1.5): terp `lerp(−40,+10, smoothstep(hold(p,.25)))`; rise `lerp(−20,+40,p)`; banger exponential +40→−60; finish `lerp(0,50,hold(p,.75))`; plus per-concentrate "match" curves (report 03 §A.6). Target = `clamp(round(base + intensity·offset), 350, min(warn, max, 590))`; only rewrite when the computed value moves ≥2 °F.
- **puffsn0w — adaptive governor.** Writes the setpoint, then **verifies against the heater command path** `/p/app/htr/tcmd` (a change "counts" only if it asked for >6 °F and the target moved >3 °F the right way, or landed within 5 °F). Two failures → fall back to the boost-override path `/p/app/tmpo` (clamped, learning tighter caps from read-back); two more → stop ramping gracefully but let the session continue. Keeps per-device "driver memory" and paces more slowly after a link loss.
- **Terpy:** one `RampEngine` with the no-flash executor plus `htr/tcmd` verification and `tmpo` fallback. Pace ≥600 ms and ≥2 °F between writes. Keep deep logs for field debugging. **Flash-write a profile slot only when the user explicitly saves a preset — never per run** (puffsn0w's per-run flash writes cause avoidable wear).

### 7.6 Profiles: library, rename, write to device

- **Library:** unlimited profiles. Fields: name, temp, time, color, ramp curve, lighting preset per phase, boost settings, tags, notes, favorite, usage count, created/updated.
- Rename, duplicate, reorder, tag, search, delete (with undo), import/export as JSON via the share sheet.
- **Device Slots screen:** shows the device's slots as read from the device. Drag a library profile onto a slot, or tap "Write to slot":
  1. diff preview (old → new for every field the device stores),
  2. confirm,
  3. back up the old slot,
  4. write fields in the protocol's required order,
  5. read back and verify,
  6. success haptic, or a rollback offer on mismatch.
- **Slot Sets:** named sets of profiles (e.g. "Daily", "Friends", "Faceoff") written to the device in one action with one combined diff preview.
- Fields the device can't store (ramps, per-phase lighting beyond device support) stay in Terpy and are applied while connected; such profiles show a small "Terpy-enhanced" badge.
- Name length and allowed characters follow the device limits in §6; the UI counts characters.

**Device facts (CONFIRMED):** 4 profile slots. Per slot: name (write ≤16 chars, read up to 32; truncate flag), temp (detected format), time (learned unit), color (Proxy: CBOR doc whose first byte is 0xA0–0xBF; legacy: 8 bytes), boost temp delta and boost time. Active slot via `/p/app/hcs` (0–3). Name writes are CONFIRMED in MinceWare (puffsn0w has none). A writable profile temp mid-session should move the live target instead of flashing the slot (§13). First-connect byte-exact backup of all 4 slots; "restore originals" writes them back verbatim with verify. Proxy is detected by name (`/prox|pivot/i`), chamber type 4/5, or the CBOR header byte on profile 0's color.

### 7.7 Lighting studio

Deep lighting within what each model supports. The **Proxy** (the owner's device) supports animated CBOR lighting; Peak Pro uses a simpler legacy format.

**What the device accepts (CONFIRMED; port MinceWare's encoders — the owner's own code — into `TerpyKit/Lighting`):**
- **Legacy 8-byte** (Peak Pro lantern, any non-Proxy): `[R,G,B,0,mode,0,0,0]`, mode = static 1, breathing 5, rising 6, circling 7, circling-slow 0x15.
- **Proxy CBOR documents** (integer-keyed maps, insertion-ordered, written with the truncate flag): a static/gradient color doc (up to 6 colors, with speed, animation, a per-LED offset table and an optional inhale-reactive term), and seven animated **moods** — disco, fade, spin, slide, split (gradient) and lava, confetti (particle-physics maps). The exact offset tables, fixed-point scales and the particle builder are in report 03 §A.5 — **port them verbatim.**
- **Lantern:** on/off `/p/app/ltrn/cmd`, color/mood `/p/app/ltrn/colr`, auto-off timer `/p/app/ltrn/time` (app sets 7200 s).
- **Brightness** `/u/app/ui/lbrt`: a `uint8` array; the official app reads brightness from **index [2]** (puffsn0w's `[base, mid, glass, logo]` zone labels were its own invention). Read the array, set index [2], read back; verify on the Proxy.
- **Stealth** `/u/app/ui/stlm` (LEDs dark while heating); mutually exclusive with the lantern.
- **Live preview** `/p/app/led/pclr` (Proxy) for the color editor.

**Terpy's Lighting Studio:**
- Per-phase lighting (idle, preheat, ready, active, cooldown) saved per profile.
- Color/gradient picker with live on-device preview; mood picker (the 7 moods) with tempo and density; brightness (single or zoned per the device); lantern on/off and auto-off; stealth; 10 built-in multi-color "looks" (Ember, Glacier, Amethyst, Jade, Sunset, Rose Quartz, Golden Hour, Deep Sea, Aurora, Moonlight).
- Effects: sunset fade (brightness ramps down over 15/30/60 min, then off) and an optional inhale-reactive glow.
- Saved lighting presets, named and reusable; accent palettes unlocked in faceoffs feed in here.
- **Avoid host-timed animation loops** (writing a new color every 100–400 ms): they congest BLE and fight heat-control traffic. Prefer device-side moods that run without the phone. A music-reactive mode (AVAudioEngine) is allowed but rate-limited and never during an active heat cycle unless a device test proves it harmless.
- Peak Pro: legacy modes only, plus zoned brightness after a device check; Proxy-only moods are hidden for it.

### 7.8 1v1 Faceoffs

Emberline-style head-to-head battles, but against local parody bots instead of other users.

#### 7.8.1 Modes

- **Quick Faceoff:** best of 3 rounds against a chosen bot.
- **Ladder:** beat the roster tier by tier (Appendix A) to unlock the Final Boss.
- **Steady Hand:** one round; the steadiest sustained draw wins — measured by how low the draw's variance stays, not how hard it is. Spikes and over-hard pulls lose points.
- **Precision:** hit a target temp profile and draw pattern; consistency beats volume.
- **Daily Challenge:** one seeded bot and rule set per day, the same for that date every time.
- **Ghost:** race your own best session.
- **Lock-screen Faceoff:** start the match in the app, then take each round whenever you're ready, phone locked; the Live Activity shows the bot's score to beat and your live result; the round resolves when the cycle ends.

Rules toggle per match: **Your Rules** (any profile; a heat-difficulty factor normalizes temps) or **Bot's Rules** (Terpy loads the bot's preferred preset into the active profile before the round, after the owner confirms).

#### 7.8.2 Round flow

Pre-round card (bot intro line, rules, your profile) → 3-2-1 countdown with haptics → the owner starts the heat (device button or app; Terpy never starts heat by itself) → live split screen: bot on top (avatar, simulated draw meter, ghost temperature curve), you below (live curve, Rip Meter from draw detection, timer) → round result with a component breakdown and a trash-talk line → next round → match result with rating change and unlocks.

The countdown is aligned with the preheat (Emberline's pattern): the scored window opens when the chamber reaches the profile's ready temperature, so both sides start fair. If the device pauses for heat or battery safety mid-round, the round clock pauses with it.

#### 7.8.3 Scoring

**Signals the device gives us (CONFIRMED in the research):**
- **Draw sensor** `/p/app/led/dif` → MinceWare's adaptive normalization (`$r`): a drifting baseline, a span from the 90th percentile of recent peaks, output 0–1. A pull starts above ~0.3·span and ends below ~0.12·span.
- **Puff counter:** hysteresis (count when ≥0.35 after dropping ≤0.15).
- **Temperature-dip pull detection** (puffsn0w) as a cross-check: a pull shows as a ≥6 °F drop lasting ≥1 s.

**Rip Score — rewards control, not force.** Each round scores 0–100 from technique, computed in `TerpyKit/Faceoff` (deterministic, unit-tested; tunable weights in `Resources/Scoring.json`):
- **Timing (25):** drawing in the ready window, when the chamber is actually at temperature — not wasting the cycle.
- **Smoothness (25):** low variance *within* a pull — a steady, controlled draw beats a spiky one.
- **Consistency (20):** low variance *across* pulls in the round.
- **Temperature adherence (20):** staying in the profile's intended band — a flavor profile rewards staying low, a cloud profile rewards its higher target. The goal is the *profile's* intent, never "as hot as possible".
- **Efficiency (10):** a clean result without overrunning the cycle.
- **Control penalty:** a pull above the user's pull-warn threshold for ≥600 ms *subtracts* points and fires MinceWare's haptic warning. Drawing harder for its own sake never scores.

**Heat-difficulty normalization:** when players use different profiles, scores are normalized so a gentle flavor profile and a hot cloud profile compete fairly on technique.

This keeps the faceoff a game of finesse — timing, steadiness, hitting the profile's intent — rather than a contest of who consumes the most. It is a better game, and it suits a device the owner already uses day to day.

#### 7.8.4 Bot engine

- Each persona has stats from 0–100, all about technique: **Lungs** (how long they hold one steady, controlled draw), **Stamina** (how well they keep form across rounds), **Heat** (preferred temperature band), **Consistency** (low variance), **Clutch** (final-round lift), **Pace** (how quickly they're ready again), plus a **signature mechanic** (Appendix A).
- Per round the bot's component scores are sampled from distributions derived from the stats (mean from the stat, spread from Consistency), modified by round number (Stamina), match state (Clutch) and the signature mechanic. Seeded per match so a replay is identical.
- Difficulty: Chill / Real / Legendary scale the means. An optional, off-by-default "keep it close" mode nudges the bot toward the player's level.
- The bot's on-screen performance is animated in real time (ghost curve and rip meter) so it feels like a live opponent, but it is generated from the sampled result.

#### 7.8.5 Rating and progression

- **Terp Rating** (Elo, K = 32) starting at 1000. Bots have fixed ratings by tier (T1 900, T2 1200, T3 1500, T4 1800, T5 2200).
- Rank tiers: Kief (< 900), Hash (900–1099), Shatter (1100–1299), Budder (1300–1499), Sauce (1500–1699), Diamonds (1700–1899), Live Rosin (1900–2099), **Lungs of Steel** (2100+).
- Unlocks: each beaten bot unlocks a lighting preset and an accent color in their palette; beating the Final Boss unlocks a special app icon variant.
- Per-bot head-to-head record, best rounds, and a trophy shelf.
- **Anti-grind:** cap net rating change per day, and count only sessions that pass the §7.3 gate (adapted from Emberline's daily cap and lockout).

#### 7.8.6 Persona content rules

- Bots are **affectionate parody** of public figures' well-known cannabis personas. A one-time disclaimer and the About screen say: *"Parody bots for entertainment. Not affiliated with or endorsed by these people or by Puffco."*
- All lines are original banter: no song lyrics, no real quotes, no catchphrases presented as their words. About 12 lines per bot across intro, taunt-when-leading, reaction-when-trailing, win, loss.
- Cannabis-only humor. No references to other drugs, crimes, legal cases, health, deaths or family.
- **Photos (amended by the owner 2026-11-12):** avatars show one freely licensed Wikimedia Commons photo per person (CC BY / CC BY-SA / CC0 only), cropped and bundled locally, each credited in Settings → About → Bot photo credits. A "Bot photos" switch falls back to the original vector monogram emblems in each persona's palette, and turning on "parody aliases" also turns photos off. Never use non-free or unlicensed images.
- Display names are editable in Settings → 1v1 → Roster (also a "parody aliases" switch if the owner ever shares the app).
- Personas live in `Resources/Personas.json` so the roster can grow without code changes.

### 7.9 Stats and history

- Session list and detail (temperature curve with draws marked, profile, boosts, score breakdown, battery used).
- Charts: dabs per day/week/month, average temp, total heat time, profile usage, best Rip Scores, faceoff record per bot, a calendar heat map.
- Device odometer and usage counters read from the device (§6), shown next to Terpy's own counts.
- Export CSV and JSON.
- Optional, off by default: daily pacing totals and a tolerance-break tracker. Neutral wording, no lectures.

### 7.10 Settings

**Device** (only what the connected model supports; unsupported rows hidden, not disabled):

- **Heat & profiles:** active profile select; per-slot name/temp/time/color/boost; presets; ramp curves; warn-above and never-exceed temperature caps (default warn 560 °F); hold-to-start.
- **Lighting:** everything in §7.7.
- **Stealth** (LEDs off while heating).
- **Charge limit** 80/90/100% (`/u/bat/msoc`, float32 %; "stopping at 80–90% slows battery wear").
- **Low-battery warning** 10/15/20% (`/u/app/lbws`).
- **Clock sync** on connect (`/p/sys/time`, when off by ≥60 s).
- **Device name** rename (`/u/sys/name`, ≤16 chars, verified).
- **Trip counter** with reset; lifetime dabs and heat time (read-only odometer).
- **Fault log:** the 18 decoded fault codes 0–17 with plain-English fixes, from `/p/logv/flt/*` (low battery, charge-temp stop, heater faults, thermal limit, BT bonding, clock adjust, crash/heater dumps, etc.).
- **Firmware** letter code (read-only; Terpy never flashes — §12.1).
- **Forget pairings** (`/p/app/bt/delb`) and **restore original profiles** (writes the first-connect backup back, verified).
- **Sleep** (mode 1), **power-off** (mode 0) and **battery-LED-sweep** (mode 5), confirmed from the official app; keep each behind a confirm. (Mode 2 is idle, not power-off.)
- Unsupported rows are hidden per the connected model's capability table.

**Care & maintenance**

- Cleaning reminders by dab count and/or days (owner sets intervals); "Warm Q-tip" assist that runs the care preset and prompts at the right moment.
- Parts tracker: dabs since the last chamber/atomizer swap, glass or attachment cleaning log, a manual maintenance log (cleaned, ISO soak, part replaced).
- Battery care: level history, charging state, plain tips.
- Firmware: shows the installed version. Terpy never flashes firmware; updates go through the official Puffco app.
- Troubleshooting: connection problems, what each device light pattern means (from official docs), how to reset the BLE link.
- Care guidance links to Puffco's official support pages for the owner's model (find and cite them at M8; do not invent care instructions).

**App**

- Theme (3 themes; light/dark for Glassware and Soft Clay; Tagged is dark-only), accent override, matching app icon (iOS shows a system alert on icon change).
- Units (°F/°C), haptics (off / subtle / full), sounds (off by default; original synthesized SFX only), Reduce Motion and Reduce Transparency honored plus in-app overrides.
- Notifications: ready, cycle done, battery low, charging done, cleaning due, signing expiry, daily challenge. Each individually toggled.
- Background: keep connected, auto-reconnect, log sessions in background, Session Live Activity on connect.
- Demo mode toggle.

**Data & privacy**: everything stays on the phone; no analytics. Backup now, auto-backup to a chosen Files folder (daily or weekly), restore with a preview of what will change, export, reset app data (typed confirmation).

**Advanced** (hidden behind a toggle):

- Path browser: every known path/characteristic with type, unit, range and access.
- Read and watch any path; write only allowlisted paths.
- Raw frame console behind an "Unsafe writes" switch that requires typing `TERPY` and re-locks when the app restarts. Hard-blocked paths (§6) can't be written even then.
- Diagnostics: RSSI, MTU, connection events, BLE frame log, export logs.

**About**: version and build, signing expiry countdown, font licenses, disclaimers (not affiliated with Puffco; parody bots).

### 7.11 Background, Live Activities, widgets, notifications, Shortcuts

- Background (Emberline's sideload idea, done natively): with Terpy in the background and the claimed device in range, Terpy reconnects, logs every cycle, computes Rip Scores, keeps daily stats and streaks, applies slot-bound ramps when woken by the cycle's notifications, and sends Ready/Done notifications. (Emberline ships this as a native `BackgroundTracker` wrapper around its web page plus a Live Activity; Terpy is native throughout, so it needs no web bridge.)
- Live Activity: Heat Cycle and Session variants (§4); faceoff variant shows round, scores and the bot's line.
- Widgets: small (battery + status), medium (last session + rank), Lock Screen circular (battery) and rectangular (last Rip Score).
- App Intents / Shortcuts (M9 stretch): "Start Flavor on Terpy", "Stop heat", "Puffco battery", "Start a faceoff against Snoop Dogg". Starting heat from an intent requires a confirmation step.

---

## 8. Themes

### 8.1 System

- `Theme` tokens: palette (background layers, surface, text primary/secondary, accent, heat gradient stops, success/warning/danger), typography roles (display, title, body, caption, numerals), shape (radii, strokes), elevation (glass material, neumorphic shadow pair, graffiti hard offset), motion (spring presets plus reduced-motion variants), haptic style, icon rendering, chart style, app icon name.
- Components read the theme from the environment. Build every screen from themed components (`TDial`, `TGauge`, `TCard`, `TButton`, `TToggle`, `TSlider`, `TSegmented`, `TSheet`, `TTabBar`, `TBadge`, `TChart`). No hard-coded colors or fonts in feature views.
- Switching is instant with a short crossfade. Each theme gets a written spec in `docs/THEMES.md` (palette, shape language, font limit), kept in sync with code.
- Accessibility in every theme: text contrast ≥ 4.5:1 (3:1 for large numerals), 44×44 pt hit targets, Dynamic Type up to accessibility sizes on data screens, VoiceOver labels everywhere (the dial is an adjustable element stepping 5 °F), state never shown by color or shadow alone.
- Avoid generic AI-app styling: no repetitive grids of identical cards, no gratuitous gradients, no stock imagery, no AI-generated art. All decoration is procedural or vector.

### 8.2 Glassware (default)

- Concept: borosilicate glass in low light. Clear layered panels over a slow, smoky backdrop; the heat dial is a glass ring that fills with glowing color.
- Backdrop: `MeshGradient` (3×3) drifting on a 30 s loop. Dark: deep teal `#0F3B3F`, amber `#6B3A12`, violet `#2A1F4D` over `#0B0E12`. Light: `#EEF2F5` base with pale teal, peach and lilac. Static under Reduce Motion.
- Surfaces: iOS 26+ Liquid Glass (`glassEffect`, `GlassEffectContainer`, morphing with `glassEffectID`); iOS 18–25: `.ultraThinMaterial` with a 1 px inner stroke (white 18%) and a top specular highlight. Reduce Transparency: solid surfaces (`#161B22` dark / `#FFFFFF` light).
- Accent: the active profile's color; default Ember `#FF8A3D`, secondary Ice `#7FE3FF`.
- Type: system SF Pro; big numerals in SF Pro Rounded semibold with monospaced digits. No bundled fonts.
- Shape: continuous corners, 24 pt cards, 16 pt controls, capsule buttons, hairline strokes.
- Motion: springs (response 0.35, damping 0.8); faint vapor wisps above the dial while heating (Canvas + TimelineView, ≤ 30 particles, off under Reduce Motion).
- App icon: clear glass droplet with an ember glow.

### 8.3 Soft Clay (neumorphism)

- Concept: tactile ceramic. Controls look extruded; pressed and selected states sink in.
- Light: background `#E6E1DA`; highlight shadow `#FFFFFF` at 70% (−6, −6, blur 12); depth shadow `#A39B90` at 55% (6, 6, blur 12). Dark: background `#26282C`; highlight `#34373C`; depth `#151618`.
- One accent only, Kiln Orange (`#E86A33` light / `#FF7D45` dark), for the primary action, progress and selected state.
- Text: `#2B2724` / `#ECE7E1` primary, `#5E5750` / `#B4ADA5` secondary. Check every pair at ≥ 4.5:1. Never put essential text in mid-grey on clay.
- States: pressed = inset; selected = inset plus accent icon/text plus a 2 pt accent ring. Increase Contrast adds 1 pt borders.
- Type: SF Pro Rounded throughout; rounded semibold tabular numerals.
- Shape: 28 pt cards, 20 pt controls, circular dial and knobs.
- Signature control: the dial is a large extruded knob in an inset track; rotate to set temperature with a haptic tick every 5 °F.
- Motion: slow and physical (response 0.45, damping 0.85).
- App icon: clay disc with an embossed flame.

### 8.4 Tagged (maximalist graffiti, tasteful)

- Concept: a night street-art wall where the data stays gallery-clean.
- Base `#101010` with procedural concrete grain at 3% opacity (no photo textures). Surfaces Asphalt `#1C1C1C`. Text Paper `#F4F1EA`.
- Accents: Acid `#B6FF3B`, Hot Pink `#FF3DA5`, Electric Cyan `#2EE6FF`, Safety Orange `#FF7A1A`. At most two accents per screen.
- Fonts (two families, both SIL OFL 1.1, each bundled with its license file and copyright notice): **Sedgwick Ave Display** (OFL confirmed 2026-11-09) for screen titles, bot names and celebration scores only; **Space Grotesk** for all UI text and numerals (check the OFL file in the download). Don't modify or rename the font files. The display font never appears in body text, settings or data.
- Shapes: sticker cards with a 3 pt Paper outline and a 6 pt hard offset shadow (no blur) in an accent. Slight rotation (±1.5°) only on decorative stickers, never on data cards.
- Decoration lives in headers, empty states, celebrations and the faceoff screen: a soft spray stroke under the active tab, at most one drip divider per screen, a marker underline on headings, a spray burst on wins. Settings and data screens stay aligned and quiet.
- Icons: SF Symbols heavy weight plus a few custom marker-style tab glyphs (vector).
- Motion: snappy (response 0.25, damping 0.7); badges stamp in; results spray-reveal; Reduce Motion falls back to fades.
- Dark only.
- App icon: black tile, acid-green tag "T" with a drip.

---

## 9. Build, CI and sideloading (Windows → iPhone)

### 9.1 One-time setup on Windows (M0, owner runs, all free)

Already installed (checked 2026-11-09): Git 2.53, Python 3.14, Node, winget. Missing: GitHub CLI and Swift.

```powershell
winget install --id GitHub.cli -e
gh auth login
```

Swift toolchain for TerpyKit tests (swift.org/install/windows, checked 2026-11-09; current release 6.4.2). Visual Studio C++ tools and Windows SDK first, then Swift:

```powershell
winget install --id Microsoft.VisualStudio.2022.Community --exact --force --custom "--add Microsoft.VisualStudio.Component.Windows11SDK.22621 --add Microsoft.VisualStudio.Component.VC.Tools.x86.x64 --add Microsoft.VisualStudio.Component.VC.Tools.ARM64" --source winget
```

```powershell
winget install --id Swift.Toolchain -e --source winget
```

Restart the terminal, then check with `swift --version`. Windows (6.4.x) and CI (whatever Xcode ships) may run different Swift versions: set `// swift-tools-version:` in `Package.swift` to the lower of the two and avoid language features newer than that.

### 9.2 Repository

- GitHub repo `terpy`. **Default private.** At M0, give the owner the trade-off and let him choose:
  - private: GitHub Free includes 2,000 minutes a month and macOS minutes count 10×, so about 200 macOS minutes, roughly 10–20 full CI runs a month;
  - public: standard hosted runners (macOS included) are free, but anyone can read the code. No secrets are ever in the repo, so this is safe, but it is publishing and needs his explicit yes.
  (GitHub billing docs, checked 2026-11-09. Re-check if GitHub changes pricing.)
- `.gitignore`: `Config/Secrets.xcconfig`, build output, `*.ipa`, DerivedData, `.swiftpm/`, `.build/`.

### 9.3 CI workflows (GitHub Actions, macOS runner with Xcode 26+)

- `ci.yml` (push to `main`, pull requests; path filters; `concurrency` cancels stale runs; SPM and DerivedData cached): install XcodeGen → `xcodegen generate` → write `Config/Secrets.xcconfig` from the `PUFFCO_ACCESS_KEY` Actions secret → `swift test` for TerpyKit → `xcodebuild build-for-testing` + `test-without-building` for app unit tests on an iPhone simulator.
- `screenshots.yml` (manual `workflow_dispatch`, plus when `App/Theme/**` or `App/Features/**` change on `main`): boot a simulator, override the status bar, run `UITests/TerpyScreenshots` in Demo mode for each theme × light/dark × key screen, export attachments from the `.xcresult` (`xcrun xcresulttool export attachments`), upload as artifact `screenshots-<sha>`.
- `ipa.yml` (manual dispatch and `v*` tags): `xcodebuild archive` for `generic/platform=iOS` with code signing disabled → copy `Terpy.app` into `Payload/` → ad-hoc sign the app and extension with their entitlements files (`codesign -s -`) so sideload tools can read the requested capabilities → zip to `Terpy-<version>-unsigned.ipa` → upload artifact (and attach to a draft GitHub Release on tags). `[UNCONFIRMED: confirm the ad-hoc entitlements step with the chosen sideload tool]`
- Use the newest macOS runner image that ships Xcode 26+ and pick the Xcode version explicitly. `[UNCONFIRMED: check actions/runner-images for current labels]`
- `scripts/fetch-ci-artifacts.ps1`: `gh run list` → `gh run download <id> -n <artifact> -D .ci\<id>` so you (and the owner) can inspect screenshots and IPAs on Windows. After a push, wait for the run with `gh run watch <id> --exit-status` as a background command.
- CI minute discipline: run TerpyKit tests locally first; trigger screenshots only when UI changed; build the IPA only for on-device test rounds.

### 9.4 Sideloading (owner's steps; write them as `docs/SIDELOAD.md` at M0)

1. iPhone: Settings → Privacy & Security → **Developer Mode** → On (restart).
2. **Development installs: Sideloadly** on Windows (needs Apple's iTunes and iCloud installers from apple.com, not the Microsoft Store versions). Plug in the iPhone, drop the IPA, sign in with the Apple ID (the owner types it himself; a secondary Apple ID is fine), install. Then Settings → General → VPN & Device Management → trust the developer.
3. **Daily use after the app is stable: SideStore**, which refreshes the 7-day signature on the phone without a PC. Install it from Windows with **iLoader** (official download only from github.com/nab138/iloader releases or iloader.app; MSI installer; needs iTunes from apple.com). On the phone, SideStore uses the **LocalDevVPN** App Store app, which must be connected whenever SideStore installs or refreshes. Then add the Terpy IPA in SideStore. (Checked 2026-11-09; follow docs.sidestore.io if it differs.)
4. Keep the same bundle ID across installs so data survives updates; Terpy's backups cover tool switches.
5. Free-account limits to plan around: 3 active sideloaded apps (SideStore counts as one), 10 App IDs per 7 days (Terpy plus its extension use 2).

`[UNCONFIRMED: Sideloadly, AltStore and SideStore change often; verify each step against their official docs at M0 and record what worked in docs/SIDELOAD.md]`

---

## 10. Testing and verification

| Layer | What | Where |
|---|---|---|
| TerpyKit unit tests | Frame encode/decode against golden vectors from the research reports; auth digest with a **fixture** key (never the real one); state machine transitions; ramp interpolation, clamping and write scheduling; draw detection on recorded and synthetic curves; scoring; seeded bot simulation; unit conversions; backup schema migrations. | Windows `swift test`, and CI |
| MockPuffco | Virtual device: the full path table, auth, heat cycle with a first-order thermal model (heats to setpoint; dips when a simulated draw pulls heat), battery drain, LED state, error injection (timeouts, disconnects, bad CRC/frames). | TerpyKit; used by tests, Demo mode and screenshots |
| App unit tests | Stores, persistence mapping, provisioning-profile parsing, notification scheduling. | CI simulator |
| Screenshot tests | Every key screen × 3 themes × light/dark in Demo mode. **You must download and look at them** before calling a UI milestone done; check contrast, clipping, Dynamic Type at the largest size, and that Tagged stays readable. | CI → `scripts/fetch-ci-artifacts.ps1` |
| On-device | `docs/ON_DEVICE_TESTS.md`: numbered steps for the owner with expected results (connect/auth, read state, heat start/stop/boost, profile write + read-back, lighting, background reconnect, Live Activity, notifications, faceoff round). The owner reports pass/fail; on failure he exports the diagnostics log. | Owner's iPhone + Proxy |
| Hardware findings | Anything the Proxy does differently from the docs goes into `docs/PROTOCOL_NOTES.md` with the captured frames. | Repo |

---

## 11. Milestones

Each milestone ends with the close-out from §0 and an updated `docs/STATUS.md`. Milestones that touch hardware end with an on-device test round.

| # | Milestone | Done when |
|---|---|---|
| M0 | **Kickoff + pipeline.** Intake (Appendix C), repo, XcodeGen project, empty TerpyKit with one passing test, the three workflows, `SIDELOAD.md`, a "Hello Terpy" build. | `swift test` passes on Windows; CI produces an unsigned IPA; the owner sideloads it and it launches on his iPhone. |
| M1 | **Protocol core + MockPuffco** in TerpyKit. | Golden-vector, auth (fixture key), queue and state-machine tests pass on Windows; MockPuffco runs a full simulated heat cycle in tests. |
| M2 | **Theme system + component kit + app shell** (5 tabs, Demo mode, onboarding UI). | Screenshot run shows all three themes, light and dark, across shell screens; you have inspected them and fixed issues. |
| M3 | **BLE connect, claim, auth, live dashboard** on the Proxy. | Owner claims his Proxy; Home shows live state, battery and temperature; diagnostics log exports. |
| M4 | **Heat control + session recording + notifications.** | Start/stop/boost from Terpy; device-button cycles are logged too; Ready/Done notifications arrive with Terpy backgrounded. |
| M5 | **Profiles, presets, device slots, slot sets, ramping.** | Library CRUD; write to a slot with diff, backup and read-back; presets clamp correctly; the ramp method that works on the Proxy is chosen, recorded and working. |
| M6 | **Lighting studio.** | Every lighting capability the Proxy supports is controllable and saved as presets; unsupported ones are hidden for Proxy. |
| M7 | **1v1 Faceoffs.** | Calibration, draw detection, scoring, all modes, roster, rating, unlocks; a full best-of-3 against a bot works on the Proxy. |
| M8 | **Stats, Settings, Care, Advanced console, Backup/Restore, About.** | Every setting in §7.10 the Proxy supports works; backup → delete app → reinstall → restore round-trips. |
| M9 | **Background, Live Activities, widgets** (Shortcuts and the Control as stretch). | With the phone locked, a device-button cycle is logged and scored, the Live Activity updates, Stop works from the Dynamic Island. |
| M10 | **Hardening + release.** | Full on-device script passes, accessibility pass done, battery impact checked over a day, `v1.0.0` IPA attached to a draft release, docs current. |

---

## 12. Guardrails

### 12.1 Device safety

- Terpy never starts heating without a direct user action (a tap in Terpy, the device button, or a confirmed Shortcut/Control). Bots, schedules, ramps, reconnects and background events never start heat.
- Clamp every temperature and time to the device's limits in TerpyKit, before the write queue. Reject NaN and out-of-range values with a clear message.
- Stop is always one tap away while a cycle runs.
- Verify device writes by reading back; back up before overwriting slots or settings.
- No firmware flashing, DFU, bootloader, factory-reset or heater-tuning writes, ever. **Hard-block these paths and never expose them, even in the Advanced console:** `/p/app/facr` (factory reset), `/p/htr/tun/*` (heater tuning), `/p/htn/*`, and mode code **10** (factory test) on `/p/app/mc`. (Confirmed present in the official app — report 02.)
- Only claimed devices are controllable.

### 12.2 Legal and content

- Terpy is unofficial and not affiliated with Puffco. Don't use Puffco logos, product photos or brand assets; device illustrations are original line art.
- The protocol was learned from public web clients for interoperability with the owner's own device. Don't copy Puffco's (or anyone's) source code; implement from the documented behavior.
- Persona rules in §7.8.6. Fonts only with licenses that allow bundling, license files included.
- **Audience:** Terpy is a personal tool for the owner (21+) and a device he owns, used where it is legal. It gamifies *technique*, not consumption; the optional pacing, daily-total and tolerance-break features (§7.9) stay off by default and are worded neutrally, never as lectures.

### 12.3 Secrets

- The Puffco BLE access keys (§6 — the modern Lorax key, plus the legacy Flat key only if Flat is ever supported) are never committed, pasted into chat, or written into docs. `scripts/extract-protocol-constants.ps1` downloads the official web client at build-prep time, extracts the constant into the gitignored `Config/Secrets.xcconfig`, and prints only its length and a short hash. The owner adds the same value as the `PUFFCO_ACCESS_KEY` Actions secret with `gh secret set PUFFCO_ACCESS_KEY` (it reads stdin, so the value never shows in chat).
- Tests use a fixture key. Logs redact auth bytes.

---

## 13. Open questions (resolve on hardware or with the owner)

The official app (report 02) **resolved most of report 03's open encodings**, now treated as settled in §6: the opcode map and WATCH params (MinceWare's set is correct), brightness (`ui/lbrt` is a `uint8` array read at index [2], not semantic zones), charge limit (`msoc` float32 %), mode codes (0 power-off, 1 sleep, 2 idle, 5 battery-sweep, 10 factory-test), time encoding (float32 seconds on current firmware, keyed per firmware api-series), and the two generations (Flat legacy vs Lorax, firmware ≥ "AB").

What still needs the owner's Proxy — record answers and captured frames in `docs/PROTOCOL_NOTES.md`:
1. **Scan filter:** does the Proxy actually advertise the Lorax service UUID or manufacturer ID `0x0C03`, so CoreBluetooth can filter, or must Terpy scan broadly and match by name?
2. **Ramp executor:** are mid-session `/p/app/thc/temp` and `/thc/time` writes honored while heating, what are the cap and sign of `/p/app/tmpo`, and is `/p/app/htr/tcmd` reliable for verification?
3. **Profile edits:** do they need a `/p/app/hcs` re-select to take effect?
4. **Operating-state enum:** confirm the numeric `/p/app/stat/id` values (report 03's mapping is a best guess).
5. **Lighting byte layout:** the Proxy's RGBT/CBOR color and mood fields (particle states, `phcl`/`accl`, `intn`, the 3DXL requirement).
6. **Draw sensor:** scale and meaning of `/p/app/led/dif` (and `dia`) — needed to calibrate faceoff scoring.
7. **Default factory profiles** — for "restore originals" and sensible first-run presets.

---

## Appendix A — Faceoff roster

Ratings by tier: T1 900 · T2 1200 · T3 1500 · T4 1800 · T5 2200. Stats (all technique, 0–100): **Lungs** (steady-draw duration) / **Stamina** / **Heat** (preferred temperature band) / **Consistency** / **Clutch** / **Pace**. Titles are Terpy's own inventions, not the people's real nicknames, albums or brands. Bots are affectionate parody (§7.8.6) and compete on finesse — timing, steadiness, hitting the profile's intent — never on how much is consumed.

| Tier | Bot | Title | Play style (technique archetype) | L / S / H / C / Cl / P | Preferred preset | Signature mechanic |
|---|---|---|---|---|---|---|
| T1 | Martha Stewart | The Hostess | Immaculate technique, small refined pulls, low temps. | 45 / 70 / 35 / 95 / 60 / 40 | Flavor | **Perfect Presentation:** precision components ×1.15. |
| T1 | Seth Rogen | The Ceramicist | Daily casual, mid temps, laughs mid-rip. | 70 / 78 / 60 / 62 / 60 / 75 | Balanced | **Laugh Fit:** 20% chance per round to lose 25% of one component. |
| T2 | Kid Cudi | The Night Rider | Flavor-first, moody, swingy; strongest late. | 74 / 70 / 58 / 50 / 90 / 62 | Rosin | **After Hours:** +10% after 10 pm local time; Clutch doubled in round 3. |
| T2 | Curren$y | The Smooth Pilot | Laid-back, never rushes, steady mid temps. | 76 / 85 / 62 / 90 / 68 / 55 | Balanced | **Cruise Control:** variance halved. |
| T2 | Berner | The Connoisseur | Quality over volume; balanced heat, clean finishes. | 80 / 84 / 70 / 92 / 78 / 72 | Diamonds | **Quality Control:** Clean Finish ×1.25. |
| T3 | Tommy Chong | The Original | Decades of technique; steady, long sessions. | 78 / 92 / 58 / 90 / 72 / 52 | Low & Slow | **Old School:** immune to fatigue in rounds 1–2. |
| T3 | Mike Tyson | Iron Lungs | Explosive opening rips, fades late. | 95 / 60 / 85 / 68 / 70 / 88 | Max Vapor | **First-Round Knockout:** +15% round 1, −10% rounds 2–3. |
| T3 | B-Real | The Cloud Architect | Consistent high-temp technique; rarely off his mark. | 92 / 84 / 90 / 80 / 78 / 82 | Max Vapor | **Cloud Wall:** his smoothness never drops below 70% of his best. |
| T4 | Wiz Khalifa | The Quick-Draw | Fast pace and high heat; quick, repeatable rounds with clean form. | 90 / 88 / 88 / 80 / 78 / 96 | Max Vapor | **Back Again:** an extra round in Endurance-style rules. |
| T4 | Willie Nelson | The Outlaw OG | Low and slow forever; unmatched endurance; never tilts. | 82 / 99 / 55 / 96 / 82 / 58 | Low & Slow | **Road Dog:** no fatigue, ever; immune to momentum swings. |
| T4 | Snoop Dogg | The Smooth Operator | Smooth, unhurried long pulls; never breaks form. | 93 / 97 / 80 / 95 / 88 / 86 | Balanced (hot) | **Never Coughs:** immune to random negative events; smoothness bonus ×1.1. |
| T4 | Method Man & Redman | The Tag Team | Two styles, alternating rounds. | 88 / 86 / 84 / 82 / 85 / 85 | alternates Balanced / Max Vapor | **Tag Out:** round 3 takes the better of two sampled performances. |
| T5 | **Chief Keef** | **Lungs of Steel** (Final Boss) | The technical ceiling: flawless timing and ice-steady draws at high heat, round after round, without ever losing form. | 99 / 96 / 99 / 85 / 95 / 99 | Hot cloud profile | **Lungs of Steel:** holds a long, perfectly steady draw every round and never breaks form; +8% in a deciding round 3. Unlocks after beating every T4. |

Room to grow: Cheech Marin (pair with Tommy Chong as a T4 tag team), Action Bronson, Ricky Williams, others the owner suggests. Add them in `Personas.json`.

## Appendix B — Preset JSON shape

```json
{
  "id": "balanced",
  "name": "Balanced",
  "nickname": "Happy Medium",
  "targetF": 510,
  "durationS": 40,
  "ramp": { "interpolation": "easeIn", "keyframes": [[0, 495], [40, 525]] },
  "boosts": [],
  "lightingPresetId": "ember-breathe",
  "countsTowardStats": true
}
```

## Appendix C — M0 kickoff intake (ask these, each with the default shown)

1. iPhone model and iOS version? (Default: target iOS 18.0.)
2. GitHub username; private or public repo? (Default: private, with the minute trade-off explained.)
3. Sideload tool for development? (Default: Sideloadly; SideStore later.)
4. Proxy firmware version, as shown in the official Puffco app? (Decides protocol paths; see §6.)
5. Primary Apple ID or a secondary one for signing? (Default: either works; a secondary keeps the main account separate.)
6. Any bots to add or rename? (Default: Appendix A as written.)
