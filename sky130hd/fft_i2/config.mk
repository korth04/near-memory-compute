# In-place FFT i2: fft_core + port-0 mux next to the SRAM, multiplier with ibex on the CPU side.
# Counterpart of fft_f2 with ibex (src/fft/fft_top_i2.sv), mirrors fsk_i2.
#
#   scan.py (points of version i2), or by hand through sky130hd/scan/run_layout.sh
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_top_i2
export DESIGN_NICKNAME = fft_i2

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../src/fft)
include $(THIS_DIR)/../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_near_f2.sv $(FFT_SRC)/fft_cpu_side_i2.sv $(FFT_SRC)/fft_top_i2.sv
export BLOCKS = fft_near_f2 fft_cpu_side_i2

# Room north of the SRAM for the CPU-side block (ibex included).
FFT_CPU_ROOM ?= 1000
include $(THIS_DIR)/../fft_common/top_ibex.mk
