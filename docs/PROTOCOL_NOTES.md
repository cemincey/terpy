# Terpy — Protocol notes (device-verified)

Record here what the Proxy actually does, with captured BLE frames, as features land. This is where the research's open questions (TERPY_MASTER_PROMPT.md §13) get resolved against real hardware. The research baseline is in `docs/research/` (03 = protocol source; 02 = official-app confirmation).

## Open questions to answer on the Proxy (§13)
- [ ] 1. Does the Proxy advertise the Lorax service UUID or manufacturer ID `0x0C03` (so CoreBluetooth can filter the scan)?
- [ ] 2. Ramp executor: are mid-session `/p/app/thc/temp` and `/thc/time` writes honored? Cap/sign of `/p/app/tmpo`? Is `/p/app/htr/tcmd` reliable for verification?
- [ ] 3. Do profile edits need a `/p/app/hcs` re-select to take effect?
- [ ] 4. Confirm the numeric `/p/app/stat/id` operating-state values.
- [ ] 5. Proxy lighting byte layout (CBOR color/mood fields: particle states, `phcl`/`accl`, `intn`, 3DXL requirement).
- [ ] 6. Scale and meaning of the draw sensor `/p/app/led/dif` (and `dia`) — for faceoff scoring calibration.
- [ ] 7. Default factory profiles (for "restore originals" and first-run presets).

## New device questions from M3 (answer from the M3 diagnostics export, `docs/ON_DEVICE_TESTS.md` step 11)
- [ ] 8. **Firmware encoding:** what bytes does `/p/sys/fw/ver` return (ASCII letters, one byte, or a u32)? `FirmwareInfo.decode` accepts all three; the export header prints `raw=`. And `/p/sys/fw/api` (series/version)?
- [ ] 9. **Advertisement:** does the scan match on the Lorax service UUID, manufacturer ID, or only the name prefix (§13 #1)? Terpy scans broadly and filters in software, so it works either way; record which (add the match kind to the scan log at M4 if the export doesn't show it).
- [ ] 10. **Pairing:** does reading the version characteristic trigger an iOS pairing prompt, and does unlock work before/after pairing?
- [ ] 11. **Operating-state raw values** (§13 #4): the export header shows `Operating state raw:`; capture idle, preheat, active, fade, cooldown, sleep from step 6.
- [ ] 12. **Time unit:** does the slot vote decide (export says `learned`) or does Terpy fall back to float32 seconds (`default`)? Latest firmware should read float32.
- [ ] 13. **Backup window:** any path in the first-connect backup flagged `possiblyTruncated` (value ≥ 128 bytes, e.g. Proxy CBOR colors)? Then backups need offset reads.
- [ ] 14. **Write-without-response:** does the command characteristic accept no-response writes, or does the session fall back to with-response (diagnostics shows no error either way; a slower link suggests fallback)?
- [ ] 15. **Battery / charging encodings** on the Proxy (`/p/bat/soc` size, `/p/bat/chg/stat` values while charging vs not).
- [ ] 16. **Profile select:** does writing `/p/app/hcs` while idle switch the device's active profile immediately (step 7)?

## Confirmed from the official app (report 02) — treated as settled
- Opcode map = MinceWare's (SEED 0x00 … prune 0x27); WATCH params `[handle, period, ackTimeout÷1.25, offset, size]`.
- Brightness `/u/app/ui/lbrt` = uint8 array, value at index [2] (not semantic zones).
- Charge limit `/u/bat/msoc` = float32 %. Times = float32 seconds on current firmware (keyed per firmware api-series).
- Mode codes: 0 power-off, 1 sleep, 2 idle, 5 battery-sweep, 7 start, 8 stop, 9 boost, 10 factory-test (HARD-BLOCK).
- Two generations: Flat (legacy) vs Lorax (modern), gated at firmware ≥ "AB". Proxy = Lorax.
- Hard-block paths: `/p/app/facr`, `/p/htr/tun/*`, `/p/htn/*`, mode 10.

## Owner facts (2026-11-11)
- Device: Puffco Proxy on the **latest firmware** (exact letters unknown until the M3 export). Terpy defaults to the official app's current-firmware encodings (float32 seconds) and keeps runtime detection as the fallback.
- Phone: iPhone 17 Pro Max on the newest iOS (deployment target raised to iOS 26.0).
