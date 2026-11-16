# Stockham-on-ibex block fsk_near_f3 (i3). Built automatically by the top level.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_near_f3
export DESIGN_NICKNAME = fsk_i3_fsk_near_f3

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../../src/fft_sk)
include $(THIS_DIR)/../../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_near_f3.sv
export NMC_PIN_ROLE = near
include $(THIS_DIR)/../../fsk_common/block_ibex.mk
