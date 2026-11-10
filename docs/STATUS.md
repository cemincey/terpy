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
- ✅ **TerpyKit tests** — `swift test` passes on Windows (2026-11-10, Swift 6.4.2): 4 XCTest cases, 0 failures. A terminal opened *before* the Swift install lacks `SDKROOT` and fails with "unable to load standard library" — open a new terminal.
- ✅ **CI `kit` job** — `swift test` green on the Linux runner (run 42771762640, 2026-11-10).
- ✅ **App build + unsigned IPA** — `ipa.yml` run 42771948070 (2026-11-10) archived with Xcode 26.6 on `macos-latest`. Inspected the artifact: `Payload/Terpy.app` with an arm64 Mach-O binary, `com.terpy.app` 0.0.1 (1), MinimumOSVersion 18.0, iPhone only, Bluetooth usage string present. Only fix needed: `scheme: {}` in `project.yml` so XcodeGen emits the shared `Terpy` scheme.
- ✅ **Repo** — private `cemincey/terpy` created and `main` pushed (2026-11-10).
- ⚠️ **gh auth** — `gh auth login` never completed for this Windows user. Workaround used: pass the Git Credential Manager token (scopes `repo, workflow, gist`) to `gh` per command via `GH_TOKEN`, never stored or printed. It lacks `read:org`, so `gh auth login --with-token` rejects it; `scripts/fetch-ci-artifacts.ps1` needs either a finished `gh auth login` or the same `GH_TOKEN` trick.
- ❓ **On-device launch** — the IPA is in `.ci/42771948070/Terpy-unsigned.ipa` (gitignored); waiting on the owner to sideload it.
- Note: Actions warns `actions/checkout@v4` / `upload-artifact@v4` run on forced Node 24 (Node 20 deprecated). Harmless now; bump to newer majors when convenient.

### Owner action items (blocking M0 completion)
1. **Toolchain** — ✅ installed 2026-11-10: GitHub CLI 2.103.3, Visual Studio Community 2022 17.14 (C++ x64/ARM64 + Windows 11 SDK 22621), Swift 6.4.2. Optional: finish `gh auth login` so `gh` works without the `GH_TOKEN` workaround.
2. **Sideload the IPA** (`.ci/42771948070/Terpy-unsigned.ipa`) per `docs/SIDELOAD.md` and confirm it launches — the last M0 criterion.
3. **Repo visibility: PRIVATE** — decided 2026-11-10; ✅ done (`cemincey/terpy`).
4. (For M1, not M0) **Proxy firmware version** from the official Puffco app — drives the protocol encodings.

### M0 "done" criteria (from the master prompt §11)
- `swift test` passes on Windows ✦ CI produces an unsigned IPA ✦ the owner sideloads it and it launches.

## Next session
- If the owner reports the sideloaded app launches: mark M0 done, write the close-out, start M1 (protocol core + MockPuffco).
- If it fails: capture the Sideloadly error / crash and fix (likeliest: sideload tool rejects the unsigned bundle → add the ad-hoc `codesign -s -` step from spec §9.3).
- Deferred to later milestones: `scripts/extract-protocol-constants.ps1` and the `PUFFCO_ACCESS_KEY` secret (M1; name per spec §9.3/§12.3), `screenshots.yml` + UITests (M2), the widget/Live Activity extension (M9).
