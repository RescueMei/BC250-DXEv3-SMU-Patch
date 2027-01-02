/*
 * Entry glue for the SMU metrics patch.
 *
 *   smu_patch_entry   SMU tick handler (slot 0xC780): collects cores 6/7 into
 *                     the tail block.
 *   smu_spare_entry   hook at 0x29CB8: puts them in the metrics table right
 *                     before it is transferred.
 */
#include "smu_patch_layout.h"
#include "smu_patch_map.h"

    .section .literal, "a"
    .align 4
.Lsave:  .word SMU_PATCH_SAVE_ADDR
.Lstack: .word SMU_PATCH_STACK_TOP
.La7:    .word SMU_PATCH_A7_RESUME

    .section .text.smu_patch_entry, "ax"
    .literal_position
    .global smu_patch_entry
    .type   smu_patch_entry, @function
    .align 4
smu_patch_entry:
    entry   a1, 32
    call8   smu_patch_main
    retw.n
    .size   smu_patch_entry, . - smu_patch_entry

/* SMU table id-2 copier: program the DMA to copy the fixed tail into the
 * driver-table DRAM buffer (desc at a2).  Invoked from the Q0 msg-6 handler. */
    .section .text.smu_extra_entry, "ax"
    .literal_position
    .global smu_extra_entry
    .type   smu_extra_entry, @function
    .align  4
smu_extra_entry:
    entry   a1, 32
    l32r    a10, .Lextra_desc      /* driver-table descriptor (dst set by msg4/5) */
    l32r    a11, .Lextra_src       /* source = fixed tail */
    movi    a12, 0x40
    call8   0x3a850
    retw.n
    .size   smu_extra_entry, . - smu_extra_entry
    .section .literal, "a"
    .align  4
.Lextra_src:  .word 0x0003B480
.Lextra_desc: .word 0x0000CA38

/*
 * Late hook, installed at 0x29CB8 ("s8i a13, a1, 12") in the Current fill, just
 * before the call that transfers the table.  a2 is the table base.
 *
 * Copies the extra cores from the tail block over SampleStartTime,
 * SampleStopTime and Accnt.  This has to be the last write before the transfer:
 * the firmware writes SampleStopTime at the start of this function and uses
 * Accnt as the sample count of the Average table.  It clears the Average table
 * and all three fields again right after the transfer (0x29804), so its own
 * bookkeeping never sees these values.
 *
 * Runs inside the fill, so it must not make a call and must not move a1: the
 * register window save area sits below a1.  Only a8 and a9 are used; both are
 * dead here because a call8 follows.
 */
    .section .text.smu_spare_entry, "ax"
    .literal_position
    .global smu_spare_entry
    .type   smu_spare_entry, @function
    .align  4
smu_spare_entry:
    l32r    a8, .Ltail_addr
    l32i    a9, a8, SMU_TAIL_FREQ_OFF
    s32i    a9, a2, SMU_EXTRA_OFF
    l32i    a9, a8, SMU_TAIL_POWER_OFF
    s32i    a9, a2, SMU_EXTRA_OFF + 4
    l32i    a9, a8, SMU_TAIL_TEMP_OFF
    s32i    a9, a2, SMU_EXTRA_OFF + 8
    movi    a9, SMU_SPARE_MAGIC
    s16i    a9, a2, SMU_SPARE_OFF
    movi    a9, SMU_EXTRA_VERSION
    s16i    a9, a2, SMU_AVG_SPARE_OFF
    s8i     a13, a1, 12                /* displaced instruction */
    j       0x29CBB
    .size   smu_spare_entry, . - smu_spare_entry
    .section .literal, "a"
    .align  4
.Ltail_addr:   .word SMU_TAIL_BASE
