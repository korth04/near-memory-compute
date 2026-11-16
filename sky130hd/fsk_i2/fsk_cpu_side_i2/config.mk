# Stockham-on-ibex block fsk_cpu_side_i2 (i2). Built automatically by the top level.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_cpu_side_i2
export DESIGN_NICKNAME = fsk_i2_fsk_cpu_side_i2

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../../src/fft_sk)
include $(THIS_DIR)/../../fsk_common/fsk_files.mk
include $(THIS_DIR)/../../minmax_ibex_common/ibex.mk

export VERILOG_FILES = $(IBEX_FILES) $(FSK_RTL) $(FSK_SRC)/fsk_rom.sv $(FSK_SRC)/fsk_cpu_ibex.sv $(FSK_SRC)/fsk_cpu_side_i2.sv
export NMC_PIN_ROLE = cpu
include $(THIS_DIR)/../../fsk_common/block_ibex.mk
