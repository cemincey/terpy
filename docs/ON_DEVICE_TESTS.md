# Terpy — On-device test scripts

Numbered steps the owner runs on the iPhone + Proxy, each with an expected result. Filled in per milestone as device features land (starts at M3 — BLE connect). On any failure, export the diagnostics log (Settings → Advanced → Diagnostics) and paste it back.

## M0 — Hello app
1. Sideload the IPA (see SIDELOAD.md). **Expected:** Terpy launches and shows "Terpy / TerpyKit v0.0.1 / M0 pipeline works."

## M3+ (to be written)
- Connect + authenticate to the Proxy; read live state/temp/battery.
- Start / stop / boost a heat cycle.
- Write a profile and read it back.
- Lighting; background reconnect; Live Activity; notifications; a faceoff round.
