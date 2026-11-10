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

## Confirmed from the official app (report 02) — treated as settled
- Opcode map = MinceWare's (SEED 0x00 … prune 0x27); WATCH params `[handle, period, ackTimeout÷1.25, offset, size]`.
- Brightness `/u/app/ui/lbrt` = uint8 array, value at index [2] (not semantic zones).
- Charge limit `/u/bat/msoc` = float32 %. Times = float32 seconds on current firmware (keyed per firmware api-series).
- Mode codes: 0 power-off, 1 sleep, 2 idle, 5 battery-sweep, 7 start, 8 stop, 9 boost, 10 factory-test (HARD-BLOCK).
- Two generations: Flat (legacy) vs Lorax (modern), gated at firmware ≥ "AB". Proxy = Lorax.
- Hard-block paths: `/p/app/facr`, `/p/htr/tun/*`, `/p/htn/*`, mode 10.
