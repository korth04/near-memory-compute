# Stockham F3 block: whole engine + port-0 mux (fsk_near_f3), next to the SRAM.
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_near_f3
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fsk_f3_fsk_near_f3

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../../src/fft_sk)
include $(THIS_DIR)/../../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_near_f3.sv
export NMC_PIN_ROLE = near
# Same block settings as the in-place FFT (4 ns SDC, 40% utilization, block
# PDN, met4 routing limit, SRAM-facing pins).
include $(THIS_DIR)/../../fft_common/block.mk
