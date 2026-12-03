# fft_f3's CPU-side block (fft_cpu_stub alone), unchanged; the scan copies it
# from fft_f3.
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_cpu_stub
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_f3st_fft_cpu_stub

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL)

# Pin-limited block: with the pin rule (minmax_common/block_pins.tcl) one edge
# carries ~160 pins, but a square block at 40% utilization is only ~132 um
# wide (140 pin slots, PPL-0111). Same area, wide and flat instead (height /
# width = 0.5: ~187 x 93 um, ~198 slots), long edge facing the SRAM.
export CORE_ASPECT_RATIO = 0.5
export NMC_PIN_ROLE = cpu
include $(THIS_DIR)/../../fft_common/block.mk
