# Terpy — Status

_Updated 2026-11-10. Re-read this at the start of every session (with TERPY_MASTER_PROMPT.md)._

## Milestone: M0 — Kickoff + pipeline (in progress)

### Prepared this session (local files; see "Verified vs pending")
- **TerpyKit** package (`Packages/TerpyKit`): `Temperature` (°F↔°C), `HeatLimits` (clamp + hard-cutoff guard), `TerpyKit.version`, with real unit tests (`TerpyKitTests`).
- **Xcode project spec** `project.yml` (XcodeGen): one iOS app target `Terpy`, deployment target iOS 18.0, depends on TerpyKit, builds unsigned.
- **Hello app** `App/TerpyApp.swift`: minimal SwiftUI screen that imports TerpyKit (proves the package links).
- **CI** `.github/workflows/ci.yml`: `kit` job runs `swift test` on a free Linux runner; `app` job builds the app on macOS (gated to manual `workflow_dispatch` for now, so a push spends only free Linux minutes). `.github/workflows/ipa.yml`: manual, produces an unsigned IPA artifact.
- **Repo hygiene**: `.gitignore`, `CLAUDE.md`, `Config/Secrets.example.xcconfig`, `docs/` (this file, DECISIONS, SIDELOAD, ON_DEVICE_TESTS, PROTOCOL_NOTES), `scripts/fetch-ci-artifacts.ps1`.

### Verified vs pending
- ❓ **TerpyKit tests** — written, **not yet run** (Swift toolchain not installed on Windows). Verify with `cd Packages/TerpyKit; swift test` once Swift is installed, or via the CI `kit` job once the repo exists.
- ❓ **Xcode project / app build / IPA** — prepared, **unverified**. These only prove out in CI. `project.yml` (XcodeGen schema) and the workflow YAML are the most likely to need a first-run fix. Expect one debugging pass on the first CI run.
- ✅ Local git repo initialized and the scaffold committed on `main` (2026-11-10). ⛔ No GitHub remote yet (pending `gh` install); nothing pushed or published.

### Owner action items (blocking M0 completion)
1. **Install the toolchain** (one-time, free) — see TERPY_MASTER_PROMPT.md §9.1:
   - `winget install --id GitHub.cli -e` then `gh auth login`
   - Visual Studio C++ tools + Windows SDK, then `winget install --id Swift.Toolchain -e` (commands in §9.1). Restart the terminal; check `swift --version`.
2. **Repo visibility: PRIVATE** — decided 2026-11-10. The remote (`terpy`, private) gets created and pushed as soon as `gh` is installed and `gh auth login` is done.
3. (For M1, not M0) **Proxy firmware version** from the official Puffco app — drives the protocol encodings.

### M0 "done" criteria (from the master prompt §11)
- `swift test` passes on Windows ✦ CI produces an unsigned IPA ✦ the owner sideloads it and it launches.

## Next session
- Run `swift test` locally; fix anything red (should be green).
- Create the GitHub repo at the chosen visibility; push; watch the first CI run; fix project.yml / workflow issues.
- Then `gh workflow run ipa.yml`, download the artifact (`scripts/fetch-ci-artifacts.ps1`), and sideload per `docs/SIDELOAD.md`.
- Deferred to later milestones: `scripts/extract-protocol-constants.ps1` and the `PUFFCO_LORAX_KEY` secret (M1), `screenshots.yml` + UITests (M2), the widget/Live Activity extension (M9).
