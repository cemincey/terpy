# Terpy — Status

_Updated 2026-11-10. Re-read this at the start of every session (with TERPY_MASTER_PROMPT.md)._

## Milestone: M0 — Kickoff + pipeline ✅ DONE (2026-11-10)

All three M0 criteria verified: `swift test` passes on Windows ✦ CI produces an unsigned IPA ✦ the owner sideloaded it with Sideloadly and it launches on his iPhone (dark screen: "Terpy · TerpyKit v0.0.1 · M0 pipeline works").

### Built so far
- **TerpyKit** (`Packages/TerpyKit`): `Temperature` (°F↔°C), `HeatLimits` (clamp + hard-cutoff guard), `TerpyKit.version`; 4 XCTest cases.
- **Xcode project spec** `project.yml` (XcodeGen): iOS app target `Terpy`, iOS 18.0, bundle `com.terpy.app`, shared `Terpy` scheme, depends on TerpyKit, builds unsigned.
- **Hello app** `App/TerpyApp.swift`: SwiftUI screen that imports TerpyKit.
- **CI**: `ci.yml` — `kit` job (`swift test`, free Linux runner, on push); `app` job (macOS build, manual `workflow_dispatch` only). `ipa.yml` — manual unsigned IPA artifact (Xcode 26.6 on `macos-latest`).
- **Repo**: private `cemincey/terpy`, `main` pushed.
- **Docs**: this file, DECISIONS, SIDELOAD (now with the steps that worked), ON_DEVICE_TESTS, PROTOCOL_NOTES; `scripts/fetch-ci-artifacts.ps1`.

### Verification record
- ✅ `swift test` on Windows (Swift 6.4.2): 4 tests, 0 failures. A terminal opened *before* the Swift install lacks `SDKROOT` ("unable to load standard library") — open a new terminal.
- ✅ CI `kit` job green (run 42771762640).
- ✅ `ipa.yml` run 42771948070: artifact inspected — arm64 Mach-O, `com.terpy.app` 0.0.1 (1), MinimumOSVersion 18.0, iPhone only, Bluetooth usage string present. The unsigned IPA installed via Sideloadly without the ad-hoc `codesign -s -` step.
- ✅ On-device launch confirmed by the owner (2026-11-10).

### Likeliest gotchas going forward
1. **7-day expiry**: the free-Apple-ID signature lapses after 7 days; re-run Sideloadly with the same IPA (data survives with the same bundle ID).
2. **`gh` is not logged in** for this Windows user. Workaround: pass the Git Credential Manager token per command via `GH_TOKEN` (`git credential fill`; scopes `repo, workflow, gist`; never print or store it). It lacks `read:org`, so `gh auth login --with-token` rejects it. `scripts/fetch-ci-artifacts.ps1` needs a finished `gh auth login` or the same trick.
3. **macOS minutes**: keep the `app` job and `ipa.yml` manual; Actions also warns that `checkout@v4` / `upload-artifact@v4` run on forced Node 24 — bump majors when convenient.

### Owner inputs still open
- **Proxy firmware version** (official Puffco app) — needed in M1 for encodings.
- **iPhone model + iOS version** — decides whether to raise the iOS 18.0 target (D7).

## Next session: M1 — Protocol core + MockPuffco (TerpyKit)
- Read TERPY_MASTER_PROMPT.md §5.2, §6, §7.3, §10, §12 and `docs/research/02`, `03`.
- Implement (Foundation-only): framing, opcode map, path table, value codecs with per-value format detection, SHA-256 unlock (fixture key in tests only), `PuffcoTransport`, `DeviceSession` actor with serialized queue, state machine, safety clamps + hard-blocked paths, injected Clock/seeded RNG, `MockPuffco` with a thermal model.
- Done when golden-vector, auth, queue and state-machine tests plus a full MockPuffco heat cycle pass on Windows and the CI `kit` job.
- Also M1: `scripts/extract-protocol-constants.ps1` and the `PUFFCO_ACCESS_KEY` Actions secret (name per spec §9.3/§12.3).
- Later: `screenshots.yml` + UITests (M2), widget/Live Activity extension (M9). No web version (DECISIONS 2026-11-10).
