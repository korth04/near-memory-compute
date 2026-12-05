# Blocks of the in-place FFT on ibex (fft_i0, fft_i2, fft_i3): the in-place
# block settings (fft_common/block.mk) with the 10 ns SDC (one clock for
# everything; ibex needs ~8.7 ns) and NO adder mapping in every block, ibex or
# not. ibex needs the empty ADDER_MAP_FILE (minmax_ibex_common/ibex.mk); the
# Stockham ibex series set it only in the blocks containing ibex, so the same
# engine RTL was mapped differently in I0 and I3 (the adder-mapping confound,
# AGENTS.md). Here all blocks are mapped alike.
# Include after THIS_DIR is set (block config dirs are two levels below sky130hd).
include $(THIS_DIR)/../../fft_common/block.mk
export SDC_FILE = $(abspath $(THIS_DIR)/../../minmax_ibex_common/constraint.sdc)
export ADDER_MAP_FILE :=
