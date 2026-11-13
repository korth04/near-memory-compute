# Stockham F3 block: the CPU stub alone (fsk_cpu_stub).
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_cpu_stub
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fsk_f3_fsk_cpu_stub

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../../src/fft_sk)
include $(THIS_DIR)/../../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) 
# Pin-limited block: ~300 pins (engine command, SRAM port 0) on the bottom
# edge for a small stub (the in-place stub needed 0.5 for half as many).
export CORE_ASPECT_RATIO = 0.15
export NMC_PIN_ROLE = cpu
# Same block settings as the in-place FFT (4 ns SDC, 40% utilization, block
# PDN, met4 routing limit, SRAM-facing pins).
include $(THIS_DIR)/../../fft_common/block.mk
