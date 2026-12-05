# Tops of the in-place FFT on ibex (fft_i0, fft_i2, fft_i3): fft_common/top.mk
# with the 10 ns SDC and more room north of the SRAM for the larger CPU-side
# block (FFT_CPU_ROOM, set by each config before this include; top.mk's own
# die height uses 700 um, so DIE_AREA / CORE_AREA are recomputed here).
# Include after THIS_DIR is set.
include $(THIS_DIR)/../fft_common/top.mk
export SDC_FILE = $(abspath $(THIS_DIR)/../minmax_ibex_common/constraint.sdc)
DIE_H := $(shell awk 'BEGIN { h = 403.035 + $(FFT_SEPARATION) + $(FFT_CPU_ROOM); \
                              printf "%.2f", 2.72 * int(h / 2.72 + 0.999) }')
export DIE_AREA  = 0 0 1200.14 $(DIE_H)
export CORE_AREA = 10 10 1190.14 $(shell awk 'BEGIN { print $(DIE_H) - 10 }')
