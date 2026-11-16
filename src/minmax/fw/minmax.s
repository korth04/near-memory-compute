# Firmware for cpu_ibex (see cpu_ibex.sv for the memory map).
# Assembled by asm.py into ../mi_rom.sv (make -C fw). RV32I only, no stack,
# no data memory: everything lives in registers.
#
# Serves host commands forever: poll CMD until a command is pending, then
#   use_engine = 0: reduce in software, loading each 32-bit element from the
#                   SRAM window (two loads per 64-bit word)
#   use_engine = 1: write the command to ENG_CMD, sleep in wfi until the
#                   engine's done flag raises fast interrupt 0 (ibex gates
#                   the core clock meanwhile), check ENG_STAT, read the
#                   engine's result
# and report the 41-bit result through RES_LO / RES_HI (RES_HI completes the
# command; in loop mode the hardware keeps it pending, so it runs again).
#
# The software loops are what a compiler gives at -O2 (no unrolling): per
# word two loads, two compare-and-branch (max) or two 64-bit adds (sum),
# pointer increment, loop branch.

        .org 0x80
start:
        lui   s0, 0x20000          # MMIO base
        lui   s1, 0x10000          # SRAM window base
        lui   t0, 0x10             # mie bit 16 = fast interrupt 0 = engine done
        csrrw zero, mie, t0        # enabled; mstatus.MIE stays 0, so no trap:
                                   # the interrupt only wakes wfi
poll:
        lw    t0, 0(s0)            # CMD
        bge   t0, zero, poll       # bit 31 (pending) clear: keep polling
        andi  a1, t0, 0x1ff        # length in words
        srli  a0, t0, 16
        andi  a0, a0, 0xff         # base word
        srli  t1, t0, 24
        andi  t1, t1, 1            # op: 0 max, 1 sum
        slli  t2, t0, 1
        blt   t2, zero, engine     # bit 30: use the engine
        slli  a0, a0, 3
        add   a0, a0, s1           # pointer to the first element
        slli  a1, a1, 3
        add   a1, a1, a0           # end pointer (wraps through the alias)
        addi  a2, zero, 0          # result low
        addi  a3, zero, 0          # result high
        beq   a0, a1, report       # length 0: result 0
        bne   t1, zero, sum_loop
max_loop:
        lw    t3, 0(a0)
        lw    t4, 4(a0)
        bgeu  a2, t3, max_l1
        addi  a2, t3, 0
max_l1:
        bgeu  a2, t4, max_next
        addi  a2, t4, 0
max_next:
        addi  a0, a0, 8
        bne   a0, a1, max_loop
        jal   zero, report
sum_loop:
        lw    t3, 0(a0)
        lw    t4, 4(a0)
        add   a2, a2, t3
        sltu  t5, a2, t3           # carry out of the low word
        add   a3, a3, t5
        add   a2, a2, t4
        sltu  t5, a2, t4
        add   a3, a3, t5
        addi  a0, a0, 8
        bne   a0, a1, sum_loop
report:
        sw    a2, 4(s0)            # RES_LO
        sw    a3, 8(s0)            # RES_HI: completes the command
        jal   zero, poll
engine:
        sw    t0, 16(s0)           # ENG_CMD (op/base/len in CMD's layout)
eng_wait:
        wfi                        # sleep (core clock gated) until engine done
        lw    t2, 20(s0)           # ENG_STAT
        bge   t2, zero, eng_wait   # bit 31 (done) clear: keep polling
        lw    a2, 24(s0)           # ENG_RES
        andi  a3, t2, 0x1ff
        jal   zero, report
