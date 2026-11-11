# Terpy — Status

_Updated 2026-11-10. Re-read this at the start of every session (with TERPY_MASTER_PROMPT.md)._

## Milestone: M1 — Protocol core + MockPuffco ✅ DONE (2026-11-10)

Done criteria met: golden-vector, auth (fixture key), queue and state-machine tests, plus a full simulated MockPuffco heat cycle, pass on Windows (`swift test`, Swift 6.4.2) and on the CI `kit` job (Linux, Swift 6.0).

### Built so far
- **M0:** XcodeGen `project.yml` (iOS 18.0, `com.terpy.app`), hello app `App/TerpyApp.swift`, CI `ci.yml` (`kit` on push; `app` manual) and `ipa.yml` (manual unsigned IPA), private repo `cemincey/terpy`, sideload verified on the owner's iPhone.
- **TerpyKit 0.1.0** (`Packages/TerpyKit/Sources/TerpyKit`, Foundation-only, no dependencies):
  - `Protocol/`: `Framing` (UUIDs, opcodes, `SequenceCounter`, Command/Reply/Event frames, payload builders, `DeviceLimits`, redacted `FrameLog`), `Paths` (full path table + slot/live helpers), `ValueCodecs` (dual `G`, chamber/profile temps f32|i10, `TimeUnit` + `TimeUnitLearner`, battery, dabs, firmware letters, api series, names, `FormatCache`), `Auth` (pure-Swift SHA-256, `AccessKey` (redacted), `PuffcoAuth.token`), `Errors` (`DeviceStatus` errno table, `TerpyError` with user text).
  - `Device/`: `PuffcoTransport` protocol; `DeviceSession` actor (connect ladder, unlock, serialized queue with a high lane, 2 s timeouts, read-only retries, write-with-response fallback, watch/ACK, typed reads, poll → state machine, start/stop/boost, verified temp/time writes); `Safety` (`ModeCommand` allowlist, `SafetyPolicy`: hard blocks, clamps, write guard).
  - `Heat/HeatStateMachine`: `OperatingState`, `HeatPhase`, events, `CycleSummary` (≥ 20 s and ≥ 450 °F to count), `Interlocks`, emergency stop.
  - `Util/`: `TerpyClock` (`SystemClock`, `ManualClock`), `SeededRNG`, `LogSink` (+ ring buffer), `Temperature`/`HeatLimits`.
  - `Mock/MockPuffco`: Lorax protocol incl. auth, path store, watches, first-order thermal model, draw dip, battery drain, device button, faults (dropped/corrupt/failed replies, silent temperature, runaway heater) + `MockTransport` (connect failures, link drop, no-response write rejection).
- **M5 core** (`Profiles/`, `Heat/Ramp*`): profile model + validation/clamp report, 8 built-in presets, slot-sync planner/executor with diff, backup, read-back rules and rollback offer, slot sets, `RampCurve`, MinceWare parametric shapes, pacer, adaptive governor, `RampEngine` (`RampSink`/`SlotIO` adapters wired at M5 integration). Handoff: `docs/handoff/M5-core.md`.
- **M6 core** (`Lighting/`): CBOR codec, legacy 8-byte encoder, Proxy color/gradient docs + 7 moods incl. lava/confetti particles, brightness/lantern/stealth planners, per-phase lighting, 10 looks, presets, sunset-fade planner. Handoff: `docs/handoff/M6-core.md`.
- **M7 core** (`Faceoff/`): draw normalizer, puff counter, temp-dip detector, quality gate, Rip Score + `ScoringConfig`, round engine, bot engine + 13 personas (156 original lines), match modes, Daily Challenge, Elo/ranks/daily cap, ladder/unlocks. Handoff: `docs/handoff/M7-core.md`.
- **Tests:** 241 total after the M5/M6/M7 merge (Windows, 0 failures). M1's set (67): `GoldenVectorTests` 18, `AuthTests` 9, `QueueTests` 11, `SafetyTests` 9, `StateMachineTests` 10, `HeatCycleTests` 6, `TerpyKitTests` 4.
- **Scripts:** `scripts/extract-protocol-constants.ps1` (written, **not yet run**); `Config/Secrets.example.xcconfig` now uses `PUFFCO_ACCESS_KEY_HEX` / secret `PUFFCO_ACCESS_KEY`.

### Verification record
- ✅ Windows `swift test`: 67 tests, 0 failures, three consecutive runs (no flakes). Run it in a terminal opened after the Swift install so `SDKROOT` is set.
- ✅ CI `kit` job green on `8d6fb48` (run 42920452244): Linux Swift 6.0, 67 tests, 0 failures.
- Not on hardware yet. Everything protocol-shaped is tested against the documented format and the mock; the Proxy confirms it at M3.

### Likeliest gotchas going forward
1. **Mock ≠ Proxy.** MockPuffco uses modern float32 encodings and a tuned-guess thermal model. Operating-state numbers (§13 #4), time units and the 3-byte watch event layout must be checked against real frames at M3; record them in `PROTOCOL_NOTES.md` and add them as golden vectors.
2. **Key setup before M3:** run `.\scripts\extract-protocol-constants.ps1 -SetActionsSecret` once `gh` is authenticated (or without the switch, then `gh secret set PUFFCO_ACCESS_KEY` with the hex on stdin). It prints only length and fingerprint. If the site layout changes the script throws with a clear message; update the regex.
3. **Stop waits behind an in-flight request** (≤ 2 s worst case) because the queue is strictly one-in-flight. If that feels slow on the device, revisit at M4 (e.g. a shorter timeout while heating).

4. **Windows Swift 6.4 is more permissive than CI's Swift 6.0.** The M6 merge passed locally but failed CI on literal-key type inference (fixed in `CBORValue.intMap`). Treat the CI `kit` job as the real gate before calling TerpyKit work done.

### Owner inputs still open
- **Proxy firmware version** (official Puffco app → device → About). Asked at M1 start; not answered yet [UNCONFIRMED]. Needed at M3 to pick the api-series encoding table.
- **iPhone model + iOS version**: decides whether to raise the iOS 18.0 target (D7).

### M2 — Theme system + component kit + app shell ✅ DONE (merged 2026-11-11)
- Three themes (Glassware default w/ Liquid Glass + material fallback, Soft Clay, Tagged dark-only with bundled OFL fonts), 10 themed components, custom 5-tab shell, Home per §7.2, onboarding UI (no CoreBluetooth yet), Demo mode via app-side `DemoDeviceSource` (not yet `MockPuffco`), `UITests/TerpyScreenshots` + `screenshots.yml`, `docs/THEMES.md`. Full record: `docs/handoff/M2.md`.
- Verified: screenshot run 2 (42922428757) — 49 shots inspected by the M2 session; CI app build green (42923745037). Open: Tagged at AX XXXL dial/tab fix was not re-shot; the app no longer imports TerpyKit (Demo → MockPuffco wiring is M3 work); iOS 18–25 fallback unshot (simulator is iOS 26).
- Screenshot cost ≈ 11–12 macOS min/run (×10 billed). On `main`, App/Theme/Features changes run it automatically.

### Parallel work (2026-11-10)
- M5/M6/M7 cores merged to `main` (owner-approved). M2 merged 2026-11-11.
- Next after M2: **M3** (BLE on the Proxy), **M4** (heat control), then M5/M6/M7 *integration* (adapters + UI) — sequential, each with an on-device round.

## Next session: M2 — Theme system + component kit + app shell
- Read §5.4, §7 (shell parts), §8 and Appendix A/B as needed.
- Build the 3 themes × light/dark, the component kit, the 5-tab shell, Demo mode (backed by `MockPuffco` + `MockTransport`), and the onboarding UI.
- Add `screenshots.yml` + UITests; download and inspect every screenshot before calling it done.
- Before M3: the owner runs the key script and answers the firmware question.
