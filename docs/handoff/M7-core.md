# M7 core — 1v1 Faceoffs (pure logic) — handoff

Branch `claude/m7-core-59ae34` · 2026-11-10 · Sources read: `TERPY_MASTER_PROMPT.md` §5.2, §7.3, §7.8, §12.2, Appendix A; `docs/research/01-emberline.md` §3–5, §9; `docs/research/03-minceware-and-puffsn0w.md` §A.7, §B.7.

## Status

**Done, and only the pure-logic core.** `cd Packages/TerpyKit && swift test` → 67 tests pass, 0 failures (Swift 6.4.2, Windows). No warnings in the new files. The UI, device-stream adapter, Live Activity and persistence are M7 integration and are not built.

Files (all new, nothing outside these was touched — no `Package.swift`, `Protocol/`, `Device/`, `Mock/`, `Util/` or `docs/STATUS.md` edits):

| File | What it holds |
|---|---|
| `Sources/TerpyKit/Faceoff/FaceoffRandom.swift` | `FaceoffRandom`: SplitMix64 `RandomNumberGenerator`, FNV-1a string seeds, `derive(seed, salt)` sub-seeds, Box–Muller normal |
| `Faceoff/FaceoffSignals.swift` | `FaceoffSample` (time s, °F, draw raw, `FaceoffHeatState`), `DrawNormalizer` (MinceWare `$r`), `PuffCounter` (≥0.35 after ≤0.15), `TempDipDetector` (puffsn0w: ≥6 °F for ≥1 s), `SessionQualityGate` (≥20 s and ≥450 °F), `FaceoffStats` |
| `Faceoff/ScoringConfig.swift` | `ScoringConfig` (the `Scoring.json` shape, defaults embedded), `ScoringWeights` 25/25/20/20/10, `ControlPenaltyConfig`, `HeatDifficultyConfig` |
| `Faceoff/RipScore.swift` | `FaceoffProfileIntent`, `ComponentFractions`, `RipBreakdown` (+ `modeScore` per mode), `RipScorer` → `RipReport` (pulls, hard pulls, puffs, dips, dip agreement, gate) |
| `Faceoff/FaceoffRound.swift` | `FaceoffRoundEngine`: waitingForHeat → preheating → live ⇄ paused → cycleEnded (5 s tail) → finished |
| `Faceoff/BotEngine.swift` | `BotDifficulty`, `BotTuning`, `BotRoundContext`, `BotEngine` (stats → distributions, all 13 signatures, keep-it-close), `BotPerformanceScript` (ghost curve + meter) |
| `Faceoff/Personas.swift` | `BotPersona` and friends + `PersonaRoster.embeddedJSON` (shape of the future `Resources/Personas.json`), 13 bots × 12 original lines |
| `Faceoff/FaceoffMatch.swift` | `FaceoffMode`, `FaceoffMatchConfig`, `FaceoffMatch` (best-of-3 / single round / endurance bo5, ties, Back Again retake, banter picks), Ghost, `DailyChallenge` |
| `Faceoff/FaceoffRating.swift` | `FaceoffElo` (K 32, start 1000), `BotTier` ratings, `TerpRank`, `TerpRating` (daily cap) |
| `Faceoff/FaceoffProgress.swift` | `FaceoffProgress`: ladder gating, unlock table, head-to-head, trophies |
| `Tests/TerpyKitTests/FaceoffCoreTests.swift`, `FaceoffGameTests.swift` | Signals, scoring, round engine, personas (Appendix A table check + banned-word scan), bots, matches incl. a full seeded best-of-3 replayed twice and compared field-for-field and as JSON, rating, progress |

## How to use it (integration sketch)

1. Adapt the device stream to `FaceoffSample` (state via `FaceoffHeatState(deviceStateID:)`; map the safety pause to `.safetyPause`).
2. Per match: `var m = try FaceoffMatch(config:)`. Per round: `let opp = try m.prepareRound()` (bot score to beat, preset ID, animation script) → feed samples to a `FaceoffRoundEngine` → when `phase == .finished`, `let r = engine.report(priorPeaks:, normalizeHeat: m.normalizeHeat)` → `try m.submitPlayerRound(r.breakdown, counted: r.gate.counted)`.
3. At match end: `rating.apply(match: m, dayKey: "YYYY-MM-DD")`, `progress.record(m)`.
4. Persist `RipReport.drawPeaks` between sessions and pass them back as `priorPeaks`, as MinceWare does with 30 peaks.

## Decisions made here (worth recording in `docs/DECISIONS.md` by the session that owns it)

- **Component formulas** (spec gives names and weights only):
  Timing = share of pull-time inside the ready window while heating × a latency factor (full credit if the first pull starts ≤8 s after the window opens, falling to 0.5 at 45 s).
  Smoothness = duration-weighted 1 − CV/0.5 of the raw draw above the baseline *frozen at pull start* (15% edges trimmed).
  Consistency = 1 − mean(CV of durations, CV of mean lifts)/0.6; a single pull counts as fully consistent.
  Temperature adherence = time share within ±15 °F of the *profile's* target while heating in the window.
  Efficiency = share of pull-time inside the cycle (drawing into cooldown costs) × share of pulls that were not <0.5 s blips.
  Control penalty = 5 points per ≥600 ms run above pull-warn, max 20. No pulls → 0 overall (heating alone never scores).
- **Frozen baseline for smoothness.** MinceWare's live baseline drifts up 0.01/s, so a perfectly steady 5 s pull reads as fading (smoothness ≈0.80). The meter still uses the drifting level; scoring uses the frozen one.
- **Heat-difficulty normalization** scales only Temperature-adherence points (factor 0.95–1.06, +0.06 per 100 °F above 500 °F, capped at the weight), applied only in Your Rules. Bots use `450 + 1.3·Heat` °F as their target for the factor. Effect is ≤ ~1 point; it never makes heat score for its own sake.
- **Pull-warn fallback 0.85 (MinceWare "easy"), not 0.75.** The adaptive span is 1.15× the P90 peak, so a user's typical strong pull reads ≈0.87; 0.75 would penalize normal technique. The app should pass the user's setting.
- **Mode scores:** Quick/Ladder/Daily/Ghost = Rip Score. Steady Hand = smoothness×100 − 2× penalty. Precision = (timing + adherence + consistency) rescaled to 100 − penalty. Precision has no "target draw pattern" yet beyond these components.
- **Bots:** component skill from stats (timing 0.6·Pace+0.4·Cons; smoothness 0.6·Lungs+0.4·Cons; consistency Cons; adherence 0.7·Cons+0.3·Stamina; efficiency 0.5·Stamina+0.5·Pace); mean = 0.10 + 0.90·skill^1.5 × difficulty (Chill 0.82, Real 1.0, Legendary 1.12) × round modifiers; sd = 0.03 + 0.17·(1−Cons). Modifiers: fatigue 6%/round × (1−Stamina), momentum ±2%, Clutch +8%×Clutch in the final round, fumble and hard-pull chances scaled by (1−Cons). Each round is seeded with `derive(matchSeed, round)`, so replays don't depend on call order.
- **Signature interpretations:** After Hours = 22:00–04:00 local and Clutch ×2 in the final round; Cruise Control = sd × √0.5; Old School = no fatigue through round 2; Lungs of Steel = smoothness floor 0.9, no fatigue, immune to negatives, +8% in a level final round; Cloud Wall floor uses his best smoothness earlier in the match; **Back Again** = in Endurance rules (best of 5, `enduranceRules: true`) Wiz retakes one round he lost, keeping the better sample. There is no separate Endurance mode in §7.8.1, so this is a config flag.
- **Ties:** scores within 0.5 are decided on smoothness, then drawn. A best-of-3 that ends level after 3 rounds is a drawn match (Elo 0.5).
- **Rating:** daily cap on net *gains* of +150 per local day (Emberline's duel cap); losses always apply, so a capped day can be won back. Only matches where every player round passed the quality gate are rated or grant unlocks. Ghost races are unrated.
- **Ladder:** Tier 1 is open; tier N opens when every tier N−1 bot has been beaten; the Final Boss opens after all of Tier 4. Each first win unlocks the persona's lighting preset ID and accent color; Chief Keef also unlocks app icon `lungs-of-steel`.
- **Daily Challenge** = FNV-1a of `terpy-daily-YYYY-MM-DD` → bot (never the Final Boss), difficulty, rules, variant (bo3 ×2 weight, Steady Hand, Precision) and match seed. The caller passes the local date as y/m/d ints.
- **Persona JSON** adds `parodyAlias` (for the §7.8.6 "parody aliases" switch), `palette`, `monogram`, `unlock`, and `preferredPresets` (array; the Tag Team alternates). Preset IDs (`flavor`, `balanced`, `rosin`, `diamonds`, `low-and-slow`, `max-vapor`, `balanced-hot`, `hot-cloud`) are placeholders the app must map to M5's real presets.

## Likeliest mistakes (check these first)

1. **Draw-signal scale is unverified.** `DrawNormalizer` assumes `/p/app/led/dif` is already decoded (MinceWare's `G(·, 4096)`) to roughly 0–1. If M1 hands over the raw integer, divide first, or the 0.01/s drift and 0.04/0.25 spans are wrong by orders of magnitude.
2. **Scoring and bot tuning is a first pass** [UNCONFIRMED]. Tested: steady synthetic sessions score >80, and Chief Keef averages >85 at Real. Estimated from the formulas, not measured: T1 bots average ~60–70 at Real. Compare against real Proxy sessions before trusting the balance. Every number lives in `ScoringConfig` / `BotTuning`.
3. **Temperature-dip detector** came from puffsn0w's design; on the Proxy the ≥6 °F dip may not show at all temps. It is only a cross-check (`dipAgreement`); nothing scores from it.
4. **Device state IDs** in `FaceoffHeatState(deviceStateID:)` are the research enum, not confirmed on the Proxy (§13). A wrong "heating" mapping would stop the ready window from ever opening (the 90 s preheat cap is the fallback).
5. **Cross-platform replay:** `FaceoffRandom` and the logic are bit-identical everywhere, but bot sampling calls `log`/`cos`/`pow` from the platform libm. Replays are identical on the same platform; an iPhone and a Windows run could in theory differ in the last bit and flip a near-tie. Don't compare match logs across platforms byte-for-byte.
6. `ScoringConfig.load` needs the **full** JSON shape (synthesized Codable). Generate `Resources/Scoring.json` from `ScoringConfig.default.encodedJSON()`; don't hand-write a partial file.
7. The round engine only *observes*. It has no command API on purpose (§12.1: bots and Faceoffs never start heat). Keep it that way in integration: the "Bot's Rules" preset load must still go through the owner's confirmation.

## Content check (§7.8.6)

All 156 banter lines are original, cannabis/technique-only, and a test scans them for other drugs, alcohol, crime/legal, health/death and family words, plus known catchphrases and brand names. A human should still read them once before shipping (`PersonaRoster.embeddedJSON`). Disclaimer string matches §7.8.6 exactly. No photos or likenesses, just monogram + two palette colors.

## Next actions for M7 integration

- Adapter: M1 telemetry stream → `FaceoffSample` (after M1 merges).
- Move `PersonaRoster.embeddedJSON` and `ScoringConfig.default` into `Resources/Personas.json` / `Resources/Scoring.json` (needs a `Package.swift` resources entry or an app-side load).
- Map preset IDs to M5 presets; implement the Bot's Rules confirm-then-load.
- UI: pre-round card, 3-2-1, split screen driven by `BotPerformanceScript`, result breakdown, haptic on `RipReport.hardPulls`.
- Persist `TerpRating`, `FaceoffProgress`, normalizer peaks and a Ghost best-session `GhostRecord` (all `Codable`).

## Close-out

`swift test`: 67/67 pass locally. No CI minutes used. Committed and pushed to `claude/m7-core-59ae34`; not merged, no PR.
