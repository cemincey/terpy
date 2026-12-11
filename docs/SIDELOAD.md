# Sideloading Terpy to your iPhone (Windows, free Apple ID)

Full context in TERPY_MASTER_PROMPT.md §9.3–§9.4. Free Apple ID limits: a signed app lasts **7 days**, max **3 sideloaded apps**, 10 App IDs per 7 days. No Push, no iCloud entitlement.

_Status: ✅ verified 2026-11-10 — Sideloadly installed the unsigned CI IPA and Terpy launched on the owner's iPhone._

## What worked (2026-11-10)
**PC prerequisites** (all apple.com / desktop versions, not Microsoft Store):
- iTunes 12.13 (desktop) + Apple Mobile Device Support — already present.
- iCloud desktop version: `winget install --id Apple.iCloud -e` (winget lists it as "iCloud (Legacy)").
- Sideloadly: winget's `iOSGods.Sideloadly` failed its hash check (stale manifest), so the installer came straight from `https://sideloadly.io/SideloadlySetup64.exe`. It is **not code-signed**; the owner chose to run it (SmartScreen → More info → Run anyway).

**Get the IPA**: `gh workflow run ipa.yml`, wait, then `./scripts/fetch-ci-artifacts.ps1 -Workflow ipa.yml -Name Terpy-unsigned-ipa-encrypted`. The script downloads the encrypted artifact and decrypts it to `.ci\<id>\Terpy-<version>-unsigned.ipa` with the passphrase in `%USERPROFILE%\.terpy\ipa-passphrase.txt` (the same value as the `IPA_PASSPHRASE` Actions secret). The repo is public, so the IPA is never uploaded in the clear: it carries the unlock key.

**Install**
1. iPhone: Settings → Privacy & Security → **Developer Mode** → On → Restart → after reboot tap **Turn On** + passcode. (If the option is missing, it appears after the first sideload attempt.)
2. Plug the iPhone in, unlock, tap **Trust This Computer** + passcode (open iTunes if no prompt appears).
3. Sideloadly: drop the IPA in, type the Apple ID (owner types it; a secondary Apple ID is fine), **Start**, enter password/2FA in Sideloadly, wait for "Done."
4. iPhone: Settings → General → **VPN & Device Management** → Developer App → your Apple ID → **Trust**.
5. Open Terpy.

Errors: "Untrusted Developer" → step 4 not done. "Developer Mode required" → step 1 not done.

## Every 7 days
Re-run step 3 with the same IPA (or a newer one). Same bundle ID (`com.terpy.app`) keeps app data.

## Ongoing (once the app is stable) — SideStore (no PC refreshes)
- Install SideStore from Windows with **iLoader** (official: github.com/nab138/iloader releases or iloader.app; MSI installer; needs iTunes). On the phone, SideStore uses the **LocalDevVPN** App Store app, which must be connected whenever SideStore installs or refreshes. Add the Terpy IPA in SideStore. Follow docs.sidestore.io if steps differ. _Unverified._

## Keep data across updates
- Keep the same bundle ID (`com.terpy.app`) so app data survives re-installs. Terpy's own backups (Files export) cover switching tools.
