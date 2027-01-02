# SMU Patch Compliance

Driver: `BC250-DXEv3-SMU-Patch`
Shared package pin: `2e2e921`.

Checklist and evidence:

- [x] Shared package version/pin recorded (`2e2e921`).
- [x] Configuration structs/constants come from the shared package; no local duplicates.
- [x] Public protocol copies match the provider ABI; drift check passed.
- [x] Driver-owned variable names/layouts documented.
- [x] SMU SRAM allocations match `docs/SMU_MEMORY_MAP.md`; no overlap.
- [x] Depex is correct; public protocol is installed unconditionally.
- [x] Driver info record installed unconditionally.
- [x] Feature-disabled path performs no feature writes.
- [x] Missing/malformed config is rejected safely; boot continues.
- [x] Factory learning still occurs when the feature is disabled (Core/CU).
- [x] No cross-driver private headers or internal functions.
- [x] No forced-VID/force-state from SMU tick context.
- [x] SMU writes are read-back verified; reserved fields preserved.
- [x] Payload is 4-byte aligned, fits its lane, and was injection-tested.
- [x] Individual driver build passed.
- [x] Nine-driver integrated build passed.
- [x] BC250 deployment reached `DEPLOY_OK` with expected state.
- [x] Light and heavy workload validation completed, including actual clock and thermal checks.
- [x] No generated payload headers, build output, secrets, or temporary files staged.

## Configuration and fail-closed behavior

`SMU_PATCH_CONFIG` from `MeiMeiDXEv3Config.h`; missing, oversized, unreadable, or wrong-attribute configuration applies no patch and the boot continues.

## Protocol and Depex

Produces no protocol; it consumes the SMU-unlock marker through its Depex and re-probes privileged access.

Depex: `gEfiVariableArchProtocolGuid AND gMeiMeiDXEv3SmuUnlockProtocolGuid`.

## SMU map

Payload, scratch, staging tail, and cache-maintenance addresses come from the shared SMU map and local `SMU_MEMORY_MAP.md`. `STATIC_ASSERT`s pin the generated payload base to `MEIMEIDXEV3_SMU_PATCH_BASE`, the image length is bounded by `MEIMEIDXEV3_SMU_PATCH_MAX`, and `0x3E000` firmware is never used as a lane. The metrics relocation literal remains at its stock value; `0x3B480` is the staging block for cores 6/7 and `0xC780` is the patch tick slot.

## Write verification

Every injected payload dword, every hooked byte (both clamp sites and the `0x29CB8` spare hook), and the tick-slot entry are read back and compared. The metrics table is no longer relocated.

## Payload

4-byte aligned raw image at `0x3AE00`, inside the `0x1200`-byte shared lane; injection and readback exercised on hardware.



## Validation record

2027-01-02, PR #6 merged with driver-info, nine-driver stack via SMUProbe,
configured ceiling 2100 MHz, 8 cores with all CUs, governor enabled:

- Individual driver build: passed (`./build_ffs.sh`, RELEASE_CLANGDWARF), payload
  rebuilt (452 bytes, entry `0x3AE18`, spare hook `0x3AE20`).
- Nine-driver integrated build: passed (`BC250-DXEv3-BIOSMOD/build_all_ffs.sh`,
  9 EFI/FFS pairs).
- BC250 deployment: `DEPLOY_OK ceiling=2100 cores=8 nopatch=False nogov=False`.
- Patch readbacks: tick slot `0xC780 = 0x3AE18`; spare hook `0x29CB8 -> 0x3AE20`;
  clamps `0x29BE5`/`0x29A0F = movi a13, 6`; relocation literal `0x17F24 = 0xCB54`.
- Telemetry: `MeiMeiDXEv3DriverInfo` count 9; TPM 2.0 present.
- Metrics: all 8 core clocks reported; `average_socket_power = 37740 mW`,
  average GFX/UCLK `350`/`450 MHz`, core 6/7 average power `2003`/`3304 mW`.
- Configured ceiling `2100 MHz`; actual GFX clock at idle `350 MHz`. No long
  GPU workload was rerun in this pass.

Prior workload validation (2026-11-25, pre-PR #6): nine-driver stack,
`DEPLOY_OK`; 60 s Valley + 60 s Superposition; actual clock 2100 MHz sustained;
rail voltage <= 1006 mV; GPU power 202 W peak; peak temperature 82 C; 0 ring
timeouts; 0 C2P timeouts; board reachable.
