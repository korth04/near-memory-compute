# Stockham FFT F2 top level: fsk_core + port-0 mux next to the SRAM
# (fsk_near_f2), stub + the two multipliers on the CPU side (fsk_cpu_side_f2).
#
#   util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/run_variant.sh f2 <sep> [gap]
#
# The first run of a variant hardens its blocks (fsk_near_f2 fsk_cpu_side_f2).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_top_f2
export DESIGN_NICKNAME = fsk_f2

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../src/fft_sk)
include $(THIS_DIR)/../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_near_f2.sv $(FSK_SRC)/fsk_cpu_side_f2.sv $(FSK_SRC)/fsk_top_f2.sv
export BLOCKS = fsk_near_f2 fsk_cpu_side_f2

include $(THIS_DIR)/../fsk_common/top.mk
