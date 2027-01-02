# Unified SMU SRAM allocation (BC-250)

Shared by the three DXEv3 SMU drivers. The SMU-local SRAM free region is
`0x3AE00 .. 0x40000`. Lane order is **Patch → CU-Unlock → Governor**; every lane
is disjoint (with headroom), and nothing is placed below `0x3AE00` or in
`0xCC48..` (live SMU firmware data).

```
[1] SMU-Patch (metrics 8-core)              FIRST
    0x3AE00  payload image      (452 B -> 0x3AE1C)    link base 0x3AE00
             entry 0x3AE18, spare hook 0x3AE20, clamps 0x3AE5C/0x3AE6C
    0x3B200  scratch (reserved; a0-a7 + f0-f15 + stack)
    0x3B480  cores 6/7 staging block (0x40 -> 0x3B4C0)
    0x3B500  .. headroom

[2] CU-Unlock (40 CU)                       SECOND
    0x3C000  payload image      (624 B -> 0x3C270)
    0x3C400  save / stack / state (0x180 -> 0x3C580)    state = base + 0x140

[3] SMU-Governor (GFX clock)                THIRD
    0x3D000  payload image      (2992 B -> 0x3DBB0)
    0x3DC00  state              (0xC8 -> 0x3DCC8)       min/max @ +0x14/+0x18

    0x3E000 .. 0x40000  reserved (future telemetry)
```

## SMU-Patch staging block (`0x3B480`)

The SMU metrics table remains at its stock location (`Current @ 0xCB54`,
`Average @ 0xCBC8`) and its stock `0xF4` transfer size. The patch tick handler
(`0xC780` -> `smu_patch_entry`) collects cores 6/7 into the staging block; the
late hook at `0x29CB8` then copies those 12 bytes into the transfer right before
it is sent and writes the Spare markers.

| off | field |
|---|---|
| 0x00 | reserved (not written by current payload) |
| 0x04 | reserved |
| 0x06 | reserved |
| 0x08 | reserved |
| 0x0A | reserved |
| 0x0C | u16 CoreFrequency2[2] (MHz) |
| 0x10 | u16 CorePower2[2] (mW) |
| 0x14 | u16 CoreTemperature2[2] (centi-Celsius) |
| 0x18 | u16 C0Residency2[2] (reserved by current payload) |
| 0x20..0x40 | reserved for future telemetry |

When 8 cores are active, `smu_spare_entry` copies `+0x0C`, `+0x10`, and `+0x14`
into the transfer at `SmuMetrics_t + 0xE8`, sets `Current.Spare` (`+0x72`) to
`0x67`, and sets `Average.Spare` (`+0xE6`) to `1`. The firmware clears
`SampleStartTime`/`SampleStopTime`/`Accnt` right after the transfer, so the
staging values are only present for that transfer.

## Tick slots (SMU tick array @0xC700 + n*4)
| slot | owner |
|---|---|
| 0x1E (0xC778) | CU-Unlock service |
| 0x1F (0xC77C) | Governor |
| 0x20 (0xC780) | SMU-Patch tick handler |
