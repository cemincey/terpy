# Recommendations after R6 (2026-12-02)

| Item | Why | Effort | Risk | Needs |
|---|---|---|---|---|
| Settle Q21 and the pull sensor with a captured cycle | Both owner faults rest on code-reading candidates | S | none | device |
| Tune draw thresholds and grade bands from real captures | Tuned on synthetic data | S | low | device |
| Battery detail (volt, time to full, source) | Puffco app has it; paths unconfirmed | S | low | device read |
| Audit log viewer | Puffco app has it; no decoder | M | low | device capture |
| Mid-cycle temp/time override | Biggest practical gap vs Puffco app | L | **high** (writes during a cycle) | safety review + owner approval |
| In-app camera QR import | Completes ramp share | S | low | camera permission |
| Guided tour | New-user help | S | none | — |
| 4-zone brightness, per-profile vapor level | puffsn0w/Emberline parity | M | low | device, D7 model scope |
| Pass-and-play 1v1, ghost exchange by QR/file | Offline stand-ins for Emberline social | M–L | none | — |
| Camera/music light sync | Emberline | L | BLE traffic during cycles | owner call, Open Q4 |
| Clean up .claude/worktrees (~15 stale copies) | Clutters search | S | none | owner OK |

**Refused:** firmware update, factory reset, heater tuning (§12.1); accounts, cloud, leaderboards, push, referrals, premium, Ember Token lottery (D5/D8).

**Found out of scope:** STATUS R4 section said "not merged" though it was; Group A noted stale SwiftPM binaries after non-SwiftPM edits (run `swift package clean`).
