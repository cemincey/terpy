# R5 — Competitor gap analysis (2026-12-02)

Sources: `04a-competitors-raw.md` (public static evidence, nothing probed), `04b-terpy-inventory.md` (Terpy side, from code with file:line). Limits as in reports 01–03: no accounts, no backend probing, no copied code or wording.

**Competitor finding:** puffsn0w and the official web app show no change since 2026-11-09 (same versions/hashes). Emberline added weekly badges, a server-side "Ember Token" lottery and Premium alerts; those are D5/D8 and gambling-style, so refused. The gap is therefore mostly the same as the 11-09 lead list, plus two Terpy faults the owner reported.

## Owner-reported faults (fix first, ahead of any parity feature)
| # | Fault | Likeliest cause (candidate, not confirmed on device) | Plan |
|---|---|---|---|
| F1 | Heat-up counted as session time (~10 s real heat) | Remaining time = device `tott − elap`; real `elap` may run from button press (PROTOCOL_NOTES Q21). App keeps no hold clock; `reachedTemperature` never anchors a countdown. | Terpy-side hold clock that starts at Ready; dial, strip, Live Activity, multi-dab timer and recap use it. Never writes to the device. |
| F2 | Pull not registering | Four surfaces use four thresholds; normalizer default span 0.25 with peaks recorded only after a pull ends, so weak signal never adapts; codec can silently reject; read errors swallowed. | One shared pull detector with adaptive baseline, one threshold set, visible "no/odd reading" state, raw-sample capture in diagnostics. |

## Matrix
Legend: Terpy has/partial/missing is from code. Device I/O, server, guardrail conflict as marked.

| Feature | Who has it | Terpy | Device I/O | Server | Guardrail | Effort | Decision |
|---|---|---|---|---|---|---|---|
| Hold clock from Ready (F1) | — (own bug) | missing | read only | no | none | S | **Build** |
| Unified adaptive pull detector (F2) | all | partial | read only | no | none | M | **Build** |
| Ramp share: file/link/QR code, validated import | puffsn0w | partial (file only, inside profile) | no | no | must clamp, never auto-arm | M | **Build** (link + QR render + file; camera scan deferred) |
| Telemetry analyzer: pull detection from dips, chamber-health grade | puffsn0w | partial (`TempDipDetector` unused in UI) | no | no | none | M | **Build** |
| Session share card image | Emberline | missing | no | no | no consumption bragging in default copy | S | **Build** |
| Staged BLE diagnostics with advice | puffsn0w | partial | read only | no | none | M | **Build** (advice mapping from existing state, no new traffic) |
| Diagnostics report file | puffsn0w (upload) | has (log export) | no | no | — | — | Extend with the new analyzer output |
| Battery detail (volt, time to full, source) | Puffco app | partial (% only) | new reads, paths unproven | no | none | S | **Defer** — paths unconfirmed; needs a device read to settle |
| Audit log viewer | Puffco app | missing | new reads | no | none | M | **Defer** — no decoder; needs device capture |
| 4-zone brightness (Peak) | puffsn0w | missing | writes | no | D7 model scope | M | **Defer** — Proxy single `lbrt` only |
| Lantern timeout / effects / preheat light | puffsn0w, Emberline | has | — | no | — | — | none |
| Per-profile vapor level | Emberline | missing | write | no | settings write | S | **Defer** |
| Mid-cycle temp/time override | Puffco app | missing | writes during cycle | no | needs safety review + owner approval | L | **Defer** — not approved here |
| Pass-and-play 1v1 | (offline equivalent of Emberline realtime) | missing | no | no | none | L | **Defer** |
| Ghost exchange by QR/file | (offline equivalent) | missing | no | no | none | M | **Defer** |
| Camera/music light sync | Emberline | missing | continuous BLE writes | no | permission strings, traffic in cycle | L | **Defer** — Open Q4 unanswered |
| Guided tour | puffsn0w | partial (onboarding only) | no | no | none | S | **Defer** |
| Firmware update, factory reset, heater tuning | Puffco app | blocked | — | — | §12.1 hard block | — | **Refuse** |
| Accounts, cloud, leaderboards, follows, push, referrals, premium, Ember Token | Emberline | n/a | — | yes | D5/D8, gambling-style | — | **Refuse** |

## Approved build list (owner: "run R5 and R6, merge when complete", 2026-12-02)
F1, F2, ramp share, telemetry analyzer, session share card, staged diagnostics. Everything else is deferred or refused as above. The mid-cycle override and any new device reads were **not** taken as approved by that instruction.

## Honest limits
Competitor "no change" rests on version strings and line counts (a same-version edit would not show). Both fault causes are code-reading candidates until confirmed with a Sensor check capture and a real cycle.
