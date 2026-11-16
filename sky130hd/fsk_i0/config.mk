# Stockham FFT i0: see sky130hd/fsk_common/run_variant_ibex.sh. Counterpart of fsk_f0 with ibex.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_top_i0
export DESIGN_NICKNAME = fsk_i0

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../src/fft_sk)
include $(THIS_DIR)/../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_p0_station.sv $(FSK_SRC)/fsk_top_i0.sv
export BLOCKS = fsk_cpu_side_i0 fsk_p0_station

# Room north of the SRAM for the CPU-side block (ibex included).
FSK_CPU_ROOM ?= 1300
include $(THIS_DIR)/../fsk_common/top_ibex.mk
