# Terpy — Decisions

Append-only log of choices, with date and why. The locked decisions D1–D8 live in TERPY_MASTER_PROMPT.md §2; this file records build-time choices made while executing milestones.

## 2026-11-10 — M0 scaffolding defaults
- **Repo `terpy`, visibility = PRIVATE** (owner, 2026-11-10). Local git initialized and the scaffold committed; remote created + pushed once `gh` is installed. _Why:_ keeps the code private; ~200 free macOS CI min/mo is enough at this cadence (§9.2).
- **iOS deployment target 18.0** (D7 default). _Why:_ safe floor — runs on iOS 18–26+; Liquid Glass uses fallbacks below 26. Bump only if the owner's iPhone is confirmed 26+.
- **M0 ships one app target only** (no widget/Live Activity extension yet). _Why:_ smallest verifiable hello-world; the extension is an M9 concern and adds a second App ID against the free-account limit early.
- **TerpyKit tested on a free Linux CI runner** (`swift:6.0` container) plus local Windows `swift test`. _Why:_ verifies the core without spending scarce 10x macOS minutes.
- **`swift-tools-version:6.0`** in Package.swift. _Why:_ lower bound that both Windows (6.4.x) and CI toolchains satisfy; avoid language features newer than 6.0.
- **macOS jobs stay manual until proven.** The CI `app` job is gated to `workflow_dispatch` (a push spends only free Linux minutes); `ipa.yml` is `workflow_dispatch`; `screenshots.yml` is deferred to M2 (no UI/themes to shoot yet). _Why:_ don't auto-burn the ~200 free macOS min/mo; flip `app` to run on push once it builds cleanly.
- **First TerpyKit API:** `Temperature` conversions and `HeatLimits` clamp. _Why:_ real M1 building blocks (the §12.1 safety clamp), so M0's test is meaningful rather than a placeholder.

## 2026-11-10 — No web version
- **Terpy stays a sideloaded native iOS app only** (owner, 2026-11-10). A web/Web-Bluetooth copy (e.g. a Cloudflare Worker like MinceWare) was proposed and dropped by the owner. _Why:_ focus on the app. _Alternatives considered:_ read-only Web BLE twin in TypeScript; TerpyKit compiled to WebAssembly.

## 2026-11-10 — M1 protocol core + MockPuffco
- **SHA-256 is a small pure-Swift implementation** (`Protocol/Auth.swift`), not swift-crypto. _Why:_ TerpyKit stays Foundation-only with zero dependencies; swift-crypto drags BoringSSL into the Windows build. Verified against the NIST FIPS 180-4 vectors (empty, "abc", 448-bit, 1 M × "a") plus .NET-computed vectors for the unlock token. _Alternatives:_ swift-crypto (§5.2's first choice); CryptoKit (Apple-only). The app may swap in CryptoKit later; results are identical.
- **Golden vectors are hand-built from the documented frame layouts** (research 02 §3.5 and 03 §A.4), written field by field in the tests. _Why:_ the research has no captured hex frames. Real Proxy captures go into `PROTOCOL_NOTES.md` at M3 and become extra vectors.
- **Fixture key = bytes 00…0f.** The unlock-token vector's expected value was computed independently with .NET SHA-256. The real key never enters git, chat or docs.
- **Secret name `PUFFCO_ACCESS_KEY`** (per spec §9.3 and §12.3); `Config/Secrets.example.xcconfig` said `PUFFCO_LORAX_KEY` and was corrected. **The key is stored as hex (`PUFFCO_ACCESS_KEY_HEX`), not base64.** _Why:_ base64 can contain `//`, which starts a comment in `.xcconfig`. `scripts/extract-protocol-constants.ps1` is written but not run; the owner runs it before M3.
- **Request timeout 2 s** (§5.3) rather than 3 s (§6.3); ≤ 2 retries for idempotent opcodes only (readShort/statShort/read/stat/limits). Writes, mode commands and heat start never auto-retry.
- **Queue = one request in flight, FIFO, plus a high-priority lane** used by Stop, Start, Boost and Unlock. _Why:_ "keep heat writes on a high-priority lane" (research 02 §9). Stop still waits for the in-flight request (≤ 2 s worst case); bypassing the queue would break the one-in-flight rule.
- **Mode commands are a closed enum** (`ModeCommand`: 0, 1, 2, 5, 7, 8, 9). Factory test 10 and bonding 11 cannot be expressed. Raw `writeShort` to `/p/app/mc` is refused, and start requires a `UserHeatRequest`.
- **Hard-block check normalises the path** (case, duplicate slashes, trailing slash) before matching `/p/app/facr`, `/p/htr/tun/*`, `/p/htn/*`.
- **Write guard decodes the bytes and checks them**: temperatures stay inside the user limits and below 600 °F (0.05 °F margin, because float32 puts 600 °F at 599.9999 °F); times need a proven unit and 15–120 s; boost ≤ +40 °F / 60 s; `/p/app/tmpo` ≤ ±60 °F; charge limit 50–100 %. UI-side values are clamped first (`clampTemperatureF`/`clampTimeS`), and NaN/∞ are rejected.
- **Emergency stop is automatic inside `DeviceSession.ingest`** (stop only, never start): ≥ 600 °F, no temperature > 4 s while heating, or target > min(590, user max) + 5 °F; at most once per 3 s.
- **Time reads fall back to float32 seconds** when the unit isn't learned (current-firmware encoding per report 02). Time writes still require a proven unit.
- **Watch ACKs are sent one per event frame** through the queue (no 30 ms batching yet). Revisit at M3 if the Proxy's push rate makes this chatty.
- **MockPuffco's thermal model is a tuned guess** (heat τ 6 s, cool τ 25 s, draw −18 °C/s at intensity 1, ready band 3 °C, 3 s fade, cooldown ends < 150 °C) and uses the modern float32 encodings. It is not device truth; calibrate it against Proxy captures at M3/M4.
- **Operating-state values are research 03's best guess** (§13 #4); unknown raw values are kept as `.unknown(raw)` and block Start.

## 2026-11-10 — M5/M6/M7 pure-logic cores (built in parallel, merged to `main`)
Full rationale per item lives in `docs/handoff/M5-core.md`, `M6-core.md`, `M7-core.md`; the headline choices:
- **Parallel build.** M5/M6/M7 logic built as TerpyKit-only branches alongside M1, each in its own folder with non-colliding names; merged after a combined `swift test` (241/0). _Why:_ owner asked for speed; logic needs no device. Integration (device adapters + UI) stays sequential after M3/M4.
- **M5:** own `ProfileLimits` (to be built from M1's per-device limits at integration); names limited by UTF-8 bytes; ramp ceiling = min(warn, max, 590) so Max Vapor clamps to 560 at the default warn; within-tolerance fields skipped to save flash; governor counts consecutive failures; ramps have no start action.
- **M6:** brightness writes index [2] only (official app) instead of MinceWare's `[v,0,0,0]`; Proxy = chamber 4/5; inhale-reactive key 10 is a Terpy extension; stealth/lantern mutually exclusive; no host-timed loops. Golden bytes derived by hand (running the MinceWare JS was blocked) — confirm on device.
- **M7:** component formulas defined (spec gave weights only); smoothness uses a baseline frozen at pull start; pull-warn fallback 0.85; heat normalization touches only adherence points; daily cap on net gains +150; only gate-passing matches are rated; ties within 0.5 decided on smoothness. All tuning numbers live in `ScoringConfig` / `BotTuning` [UNCONFIRMED until real Proxy sessions].

## 2026-11-10 — M2 theme/shell choices (merged 2026-11-11; detail in `docs/handoff/M2.md`)
- **`accentText` token** per theme (contrast-checked text accent: `#9E3F16` light clay, `#B04A0C` light glass) because Kiln Orange / Ember fail 4.5:1 as text on light backgrounds.
- **Custom tab bar** instead of `TabView` (needed for clay/sticker/spray styles; costs system re-tap/minimize behaviours).
- **Screenshots by relaunch with launch args**, not taps; `screenshots.yml` also triggers on `.github/screenshots.trigger` changes behind a free Linux gate job.
- **UI test target in Swift 5 mode / minimal concurrency**; the app stays Swift 6 strict.
- Font license files renamed `SedgwickAveDisplay-OFL.txt` / `SpaceGrotesk-OFL.txt` to avoid a bundle collision; font files unmodified.
