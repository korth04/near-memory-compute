# In-place FFT i3: whole engine + port-0 mux next to the SRAM, ibex alone on the CPU side.
# Counterpart of fft_f3 with ibex (src/fft/fft_top_i3.sv), mirrors fsk_i3.
#
#   scan.py (points of version i3), or by hand through sky130hd/scan/run_layout.sh
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_top_i3
export DESIGN_NICKNAME = fft_i3

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../src/fft)
include $(THIS_DIR)/../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_near_f3.sv $(FFT_SRC)/fft_top_i3.sv
export BLOCKS = fft_near_f3 fft_cpu_ibex

# Room north of the SRAM for the CPU-side block (ibex included).
FFT_CPU_ROOM ?= 800
include $(THIS_DIR)/../fft_common/top_ibex.mk
