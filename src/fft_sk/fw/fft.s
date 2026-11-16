# Firmware for fsk_cpu_ibex (see fsk_cpu_ibex.sv for the memory map).
# Assembled with minmax/fw/asm.py (see Makefile in tb/): RV32I + csrrw + wfi.
#
# The CPU only controls: take a host command (src and dst buffer), start the
# engine, sleep until it is done, report completion. Loop mode is in
# hardware (the command stays pending), so the loop re-issues it.

        .org 0x80
start:
        lui   s0, 0x20000          # MMIO base
        lui   t0, 0x10             # mie bit 16 = fast interrupt 0 = engine done
        csrrw zero, mie, t0        # enabled; mstatus.MIE stays 0 (no trap, it
                                   # only wakes wfi)
poll:
        lw    t0, 0(s0)            # CMD
        bge   t0, zero, poll       # bit 31 (pending) clear: keep polling
        sw    t0, 16(s0)           # ENG_CMD (src, dst in CMD's layout)
eng_wait:
        wfi                        # sleep (core clock gated) until engine done
        lw    t2, 20(s0)           # ENG_STAT
        bge   t2, zero, eng_wait   # bit 31 (done) clear: back to sleep
        sw    zero, 8(s0)          # DONE: completes the command
        jal   zero, poll
