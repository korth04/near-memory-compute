# Stockham FFT i2: see sky130hd/fsk_common/run_variant_ibex.sh. Counterpart of fsk_f2 with ibex.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_top_i2
export DESIGN_NICKNAME = fsk_i2

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../src/fft_sk)
include $(THIS_DIR)/../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_near_f2.sv $(FSK_SRC)/fsk_top_i2.sv
export BLOCKS = fsk_near_f2 fsk_cpu_side_i2

# Room north of the SRAM for the CPU-side block (ibex included).
FSK_CPU_ROOM ?= 1100
include $(THIS_DIR)/../fsk_common/top_ibex.mk
