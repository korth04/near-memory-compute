# Stockham FFT tops with ibex (fsk_i0, fsk_i2, fsk_i3): fsk_common/top.mk with the
# 10 ns SDC. Include after THIS_DIR is set.
include $(THIS_DIR)/../fsk_common/top.mk
export SDC_FILE = $(abspath $(THIS_DIR)/../minmax_ibex_common/constraint.sdc)
