# Stockham F0 block: port-0 station (fsk_p0_station), next to the SRAM.
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_p0_station
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fsk_f0_fsk_p0_station

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../../src/fft_sk)
include $(THIS_DIR)/../../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_p0_station.sv
# Pin-limited block: ~280 SRAM pins on the bottom edge and ~420 (engine
# writes, CPU port-0 signals, read return) on the top edge, but only
# ~20k um^2 of cells. Same area, long and flat (the in-place station needed
# 0.25 for half as many pins).
export CORE_ASPECT_RATIO = 0.1
export NMC_PIN_ROLE = near
# Same block settings as the in-place FFT (4 ns SDC, 40% utilization, block
# PDN, met4 routing limit, SRAM-facing pins).
include $(THIS_DIR)/../../fft_common/block.mk
