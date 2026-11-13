# Stockham F2 block: CPU stub + the two multipliers (fsk_cpu_side_f2).
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_cpu_side_f2
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fsk_f2_fsk_cpu_side_f2

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../../src/fft_sk)
include $(THIS_DIR)/../../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_cpu_side_f2.sv
export NMC_PIN_ROLE = cpu
# Same block settings as the in-place FFT (4 ns SDC, 40% utilization, block
# PDN, met4 routing limit, SRAM-facing pins).
include $(THIS_DIR)/../../fft_common/block.mk
