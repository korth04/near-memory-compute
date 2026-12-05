# In-place FFT i0: ibex + whole engine on the CPU side; port-0 station next to the SRAM.
# Counterpart of fft_f0 with ibex (src/fft/fft_top_i0.sv), mirrors fsk_i0.
#
#   scan.py (points of version i0), or by hand through sky130hd/scan/run_layout.sh
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_top_i0
export DESIGN_NICKNAME = fft_i0

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../src/fft)
include $(THIS_DIR)/../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_p0_station.sv $(FFT_SRC)/fft_cpu_side_i0.sv $(FFT_SRC)/fft_top_i0.sv
export BLOCKS = fft_cpu_side_i0 fft_p0_station

# Room north of the SRAM for the CPU-side block (ibex included).
FFT_CPU_ROOM ?= 1100
include $(THIS_DIR)/../fft_common/top_ibex.mk
