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
