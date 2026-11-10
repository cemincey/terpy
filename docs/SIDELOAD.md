# Sideloading Terpy to your iPhone (Windows, free Apple ID)

Full context in TERPY_MASTER_PROMPT.md §9.3–§9.4. Free Apple ID limits: a signed app lasts **7 days**, max **3 sideloaded apps**, 10 App IDs per 7 days. No Push, no iCloud entitlement.

> Verify each tool's current docs before relying on these steps — sideload tools change often. Record what actually worked here as you go.

## One-time iPhone setup
1. Settings → Privacy & Security → **Developer Mode** → On (the phone restarts).

## First install — Sideloadly (development)
1. Install **iTunes** and **iCloud** from apple.com (the direct downloads, **not** the Microsoft Store versions) — Sideloadly needs their drivers.
2. Install **Sideloadly** (sideloadly.io).
3. Build the IPA in CI: `gh workflow run ipa.yml`, wait, then `./scripts/fetch-ci-artifacts.ps1 -Workflow ipa.yml -Name Terpy-unsigned-ipa` to download it.
4. Plug in the iPhone, trust the computer, drag the IPA into Sideloadly, sign in with the Apple ID (type it yourself; a secondary Apple ID is fine), install.
5. On the iPhone: Settings → General → VPN & Device Management → trust the developer profile.

## Ongoing (once the app is stable) — SideStore (no PC refreshes)
- Install SideStore from Windows with **iLoader** (official: github.com/nab138/iloader releases or iloader.app; MSI installer; needs iTunes). On the phone, SideStore uses the **LocalDevVPN** App Store app, which must be connected whenever SideStore installs or refreshes. Add the Terpy IPA in SideStore. Follow docs.sidestore.io if steps differ.

## Keep data across updates
- Keep the same bundle ID (`com.terpy.app`) so app data survives re-installs. Terpy's own backups (Files export) cover switching tools.

_Status: unverified — fill in the exact working steps on first real sideload._
