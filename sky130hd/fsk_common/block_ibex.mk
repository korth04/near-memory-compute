# Stockham FFT blocks with ibex: the in-place/Stockham block settings with the
# 10 ns SDC (ibex needs ~8.7 ns; see minmax_ibex_common/constraint.sdc). Used by
# every block of the fsk_i* variants, ibex or not (one clock for everything).
# Include after THIS_DIR is set (block config dirs are two levels below sky130hd).
include $(THIS_DIR)/../../fft_common/block.mk
export SDC_FILE = $(abspath $(THIS_DIR)/../../minmax_ibex_common/constraint.sdc)
