# M6 core — Lighting (handoff)

Branch `claude/m6-core-e5d287` · 2026-11-10 · `swift test` on Windows (Swift 6.4.2): **37 tests, 0 failures** (33 new lighting tests + 4 existing).

## What was built
All in `Packages/TerpyKit/Sources/TerpyKit/Lighting/`, Foundation only. No other folder or `Package.swift` was touched.

| File | Contents |
|---|---|
| `CBOR.swift` | `CBORValue` (int, bytes, text, array, insertion-ordered `map`, float, bool, null), encoder (shortest heads, byte-identical to MinceWare `An` for 0…2³²−1), decoder (half/single/double floats, 64-bit ints; rejects indefinite lengths, tags, truncation, trailing bytes, >64 nesting) |
| `LightColor.swift` | `LightColor` (hex parse/print), `LightingPaths`, `LightingWrite {path, value, truncate}`, `LightingError`, `LightingMath.jsRound` (JS `Math.round`, half → +∞) |
| `LegacyLighting.swift` | `LegacyLanternMode` (1, 5, 6, 7, 0x15), 8-byte `[R,G,B,0,mode,0,0,0]` encode/decode |
| `ProxyLighting.swift` | `LightingMood` (7), `ProxyColorParams`, `ProxyLightingEncoder` (`colorDocument` = `Pn`, `staticColors` = `Fn`, `gradient` = `Ln`, `mood` = `Vn`), offset tables `Nn`/`Rn`/`zn`/`Bn` verbatim, `ProxyLightingDecoder` (`Mn` colors, doc kind) |
| `ParticleMoods.swift` | lava/confetti builder (`Jn`/`Gn`/`Un`/`Wn`/`Hn`/`qn`), same constants and operation order |
| `LanternControl.swift` | brightness (`lbrt` read/modify index [2]), lantern cmd/timer/color/preview writes, `LanternStealthState` (mutual exclusion planner) |
| `LightingModel.swift` | 10 `LightingLook`s, `LightingEffect`, `MoodSettings`, `LightingCapability` (Proxy CBOR vs legacy 8-byte; moods hidden for legacy), `LightingPhase` ×5, `PhaseLighting` (fallback to idle, dedup of identical writes, `adapted(to:)`), `LightingPreset` (Codable; built-ins from looks) |
| `SunsetFade.swift` | `SunsetFadePlanner`: pure schedule, a step every 30 s, `round(start·(1−p))` with a floor of 5 %, then `lanternOff` |

Tests: `Packages/TerpyKit/Tests/TerpyKitTests/LightingTests.swift`.

## Source and golden vectors
- Report 03 §A.5 gives the tables and scales but **no raw bytes**. To port `Jn` verbatim, as §7.7 asks, I read the owner's own MinceWare bundle, which report 03's researcher had left pretty-printed (`…\a9cfc1406fa1a066\…\scratchpad\dl\minceware\_pretty\stats-iOvZ7OCT.js`, L859–1006 and L1891–1951; sunset is in `index-Df1GfzeM.js` around L2668). I re-implemented it in Swift.
- I tried to produce golden bytes by running the extracted JS functions under node. The auto-mode classifier **blocked** it, because it meant evaluating downloaded code. So the golden vectors were **derived by hand** from the algorithm: CBOR int heads, the 1- and 2-color static docs, the full disco tempo-0 doc (offsets `Rn×2`, smoothstep gradient), the legacy bytes, the lantern timer, and key fixed-point values in lava and confetti (Kn → −4095, radii, counts, curves, terminals, velocities).
- **Cheap follow-up (owner, ~1 min):** if you approve running node on that pure encoder code, generate MinceWare bytes for every mood at tempo 0/0.5/1 and diff them against Swift. That would turn the remaining structural tests into byte goldens.

## Decisions
1. **Brightness writes index [2] only and keeps the other bytes** (official app, report 02 §4). For a 1-byte value it writes [0]. For 0 or 2 bytes it refuses. This departs from MinceWare's `[v,0,0,0]`.
2. **Proxy = chamber type 4 or 5** (§6.7). Any other value, or none, means legacy.
3. A `.legacy(color, mode)` effect on a Proxy falls back to a CBOR still, as MinceWare's `setLanternColor` does.
4. The **static doc with inhale-reactive** sets key 10 = 256. MinceWare's `Fn` never sets it; this is a Terpy extension.
5. Lantern-on order: stealth off → `cmd [1]` → timer (7200 s, float32 by default) → color. Stealth-on order: lantern `cmd [0]` → `stlm [1]`. An impossible "both on" state normalizes to stealth.
6. Phase writes skip the write when the encoded bytes equal the previous phase's, to save BLE traffic. No host-timed loops anywhere; the sunset planner only returns a schedule.
7. Every numeric input is checked: NaN/∞ throws, and tempo, density, brightness, timer (≤ 86400 s) and sunset minutes are clamped. No lighting write targets `/p/app/mc` or `/p/htr*` (tested).

## [UNCONFIRMED] — needs the Proxy
- Report 02 says the official app writes **RGBT `rgbtApi2`** to `ltrn/colr` and `hc/N/colr`, not CBOR. MinceWare's CBOR docs work on the owner's Proxy by report, but whether the bytes are accepted and how they render is device-only.
- What P key 0 (=255) means, the per-LED meaning of the offset tables, split's nested keyframes, and particle states A/B/C (idle/heat/draw?).
- The lantern timer encoding on the Proxy: float32 vs `t5` (u32 ×200). The planner supports both, and the caller picks after reading 4 bytes.
- Whether the other bytes of the `lbrt` array matter, and its length on the Proxy.
- The chamber codes for Proxy detection (4/5).
- Byte-exact parity with MinceWare for the moods where only structure was asserted (fade/spin/slide/split gradients at hold 0.3, full particle docs). Possible ±1 differences: `pow()` across libms, at exact .5 boundaries only.

## Likeliest mistakes to check first
1. Map key **order** in `Pn`: 0, 1, [8], [9], 2, 3, 4, 5, 6, 7, [10]. It is not sorted, and moods always include 8, 9 and 10.
2. JS rounding of negative halves (`jsRound(-2.5) == -2`).
3. Particle curve y-scale is ×512 and x is ×16384. Velocities are ×4096, times ×32768.
4. Lava density 0…10 (default 2) vs confetti 2…12 (default 6).
5. Brightness index [2] vs MinceWare's [0].

## For M6 integration (app/device side)
- Route `LightingWrite` through the M1 write queue: `truncate` → writeShort flag 4; read back byte-exact for colr/lbrt/stlm.
- Pick the capability from `LightingCapability.from(chamberType:)` once per connect, and hide moods, preview and profile color when it is `.legacy8Byte`.
- Run the sunset schedule on a 30 s timer and cancel it on disconnect or any manual brightness change.
- Profile colors: `LightingPaths.profileColor(slot:)` + `staticColors`, with interlocks (not in a session) and byte-exact read-back.
- I did not edit `docs/STATUS.md` or `docs/DECISIONS.md`. Fold decisions 1–7 into them when merging.

## Close-out
Done: the M6 pure-logic core, tests passing locally, branch pushed. Not done: device verification, app wiring and UI (later M6 integration), and byte goldens from executing MinceWare (blocked, see above).
