# BC250-DXEv3-SMU-Patch

DXE driver that patches the BC-250 SMU firmware so its metrics table reports all
eight CPU cores correctly when the core unlock is active. It requires the SMU to
be unlocked first; the Depex enforces that.

> **Firmware warning:** this driver rewrites live SMU code and installs a tick
> hook. A bad write can leave the SMU unresponsive and require a cold power
> cycle.

## At a glance

| Item | Value |
| --- | --- |
| Package / module | `BC250DXEv3SMUPatchPkg` -> `MeiMeiDXEv3_SMU_Patch.efi` |
| Depex | `gEfiVariableArchProtocolGuid AND gMeiMeiDXEv3SmuUnlockProtocolGuid` |
| Produces | no protocol |
| Consumes | SMU-unlock protocol, `MeiMeiDXEv3SmuPatchVar` |
| Configuration | `MeiMeiDXEv3SmuPatchVar`, 1 byte |
| SMU SRAM | payload at `0x3AE00`, shared lane `0x1200` bytes |
| Compliance | [COMPLIANCE.md](COMPLIANCE.md) |

## Dependencies

`BC250-DXEv3-SMU-Unlock` must have opened the Q3 cluster. This driver also
re-probes privileged access before patching and skips the work if the gate is
closed. No other DXE driver is required.

## How it works

### Problem

The stock metrics fill loops are count-bounded and write fixed six-entry arrays
(`CoreFrequency[6]`, `CorePower[6]`, `CoreTemperature[6]`, `C0Residency[6]`).
With the eight-core unlock the SMU core-count byte (`0x7AD8 + 0x1A`) is 8, so
each loop runs eight iterations and the last two overrun the following fields.
`C0Residency[6]` lands exactly on `Current.GfxclkFrequency`
(`Current + 0x38 + 6*2 = Current + 0x44`), which the amdgpu driver reports as
the GPU clock.

### Fix

The driver keeps the stock struct and its size (`0xF4`) unchanged. Cores 0-5 stay
where they are, `Current.Spare` gets a magic value, and cores 6/7 take the place
of the last three fields, which the amdgpu driver does not use. Three hooks and
one tick handler do the work:

```
0x29A0F  movi a13, 6            cap the Average fill at 6
0x29BE5  movi a13, 6            cap the Current fill at 6
0x29CB8  j smu_spare_entry      add cores 6/7 and the magic value
0xC780   smu_patch_entry        tick handler: collect cores 6/7 at 0x3B480
```

`SampleStartTime`, `SampleStopTime` and `Accnt` are live in the firmware: it
writes the stop time at the start of every transfer and uses `Accnt` as the
sample count of the Average table. Writing cores 6/7 there from the tick handler
loses their power and freezes the averages at 0. So the tick handler only fills
a block in free SRAM, and `smu_spare_entry` copies that into the table as the
last step before the transfer. The firmware clears these fields right after the
transfer, so its own bookkeeping is not affected.

### Metrics layout

```
SmuMetricsTable_t (0x74):   Current @ 0xCB54,   Average @ 0xCBC8
  0x00 CoreFrequency[6]   0x30 L3Frequency[2]    0x44 GfxclkFrequency
  0x0C CorePower[6]       0x34 L3Temperature[2]  0x46 GfxTemperature
  0x24 CoreTemperature[6] 0x38 C0Residency[6]    ...
  0x72 Spare
```

The transferred copy, when `Current.Spare` (`+0x72`) is `0x67`:

```
  0xE6 Average.Spare       u16, 1 = power and averages valid (0 in older builds)
  0xE8 CoreFrequency2[2]   u16, MHz              (stock: SampleStartTime)
  0xEC CorePower2[2]       u16, mW               (stock: SampleStopTime)
  0xF0 CoreTemperature2[2] u16, centi-Celsius    (stock: Accnt)
```

## Configuration

- Header: `BC250-DXEv3-Shared/MeiMeiDXEv3SharedPkg/Include/Config/MeiMeiDXEv3Config.h`
- Variable: `MEIMEIDXEV3_SMU_PATCH_VAR_NAME` (`MeiMeiDXEv3SmuPatchVar`)
- Field: `SmuReportingPatch` at offset 0

A missing, oversized, unreadable, or wrong-attribute variable means no patch and
a normal boot.

## Protocols

Also publishes `gMeiMeiDXEv3DriverInfoProtocolGuid` with its name, version, module GUID, config schema, and payload version for the `BC250-DXEv3-Driver-Info` telemetry driver.

Produces no functional protocol. It consumes `gMeiMeiDXEv3SmuUnlockProtocolGuid`
through its Depex and re-probes privileged access before patching.

## SMU SRAM placement

Payload and scratch live in the SMU Patch lane of the canonical map:
`0x3AE00`..`0x3C000` (`0x1200` bytes). The build pins the generated payload
base to `MEIMEIDXEV3_SMU_PATCH_BASE` with a `STATIC_ASSERT`, bounds the image
length by `MEIMEIDXEV3_SMU_PATCH_MAX`, and keeps the image 4-byte aligned. The
cache-maintenance registers come from the same map. See
[SMU_MEMORY_MAP.md](https://github.com/RescueMei/BC250-DXEv3-Shared/blob/main/docs/SMU_MEMORY_MAP.md).

## Verification

Every injected dword, every hooked byte, and the tick-slot entry are read back
and compared. The payload region is verified
all-zero before injection.

## Build

```bash
git submodule update --init --recursive
./build_ffs.sh        # prebuild payload (Xtensa) + DXE .efi/.ffs
```

Output:

- `Build/Output/MeiMeiDXEv3_SMU_Patch.efi`
- `Build/Output/MeiMeiDXEv3_SMU_Patch.ffs`

## Validation

2027-01-02, nine-driver stack via SMUProbe, configured ceiling 2100 MHz, 8 cores
with all CUs, governor enabled:

- Individual build `./build_ffs.sh`: passed; nine-driver integrated build
  `build_all_ffs.sh`: passed.
- `DEPLOY_OK`; patch tick `0xC780 = 0x0003AE18`; spare hook `0x29CB8 -> 0x3AE20`;
  clamps at `0x29BE5`/`0x29A0F` hold `movi a13, 6`; relocation literal
  `0x17F24 = 0x0000CB54` (stock table retained).
- `MeiMeiDXEv3DriverInfo` count 9, including `SMU-Patch`; TPM 2.0 remains present.
- `gpu_metrics` reports all 8 core clocks, nonzero average socket power
  (`37740 mW`), average GFX/UCLK (`350`/`450 MHz`), and core 6/7 average power
  `2003`/`3304 mW` (not timestamps).
- No long GPU workload was rerun in this pass; actual GFX clock at idle was
  `350 MHz` against the configured `2100 MHz` ceiling.

Prior workload validation (2026-11-25, pre-PR #6): `DEPLOY_OK`, actual clock
2100 MHz sustained, 82 C peak, 0 ring timeouts, 0 C2P timeouts, and
`pp_dpm_sclk` / `gpu_metrics.current_gfxclk` reporting the real clock. See
[COMPLIANCE.md](COMPLIANCE.md).
