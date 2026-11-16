# Stockham-on-ibex block fsk_p0_station (i0). Built automatically by the top level.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_p0_station
export DESIGN_NICKNAME = fsk_i0_fsk_p0_station

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../../src/fft_sk)
include $(THIS_DIR)/../../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_p0_station.sv
export CORE_ASPECT_RATIO = 0.1
export NMC_PIN_ROLE = near
include $(THIS_DIR)/../../fsk_common/block_ibex.mk
