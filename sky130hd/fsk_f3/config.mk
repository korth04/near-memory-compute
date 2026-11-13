# Stockham FFT F3 top level (reference bound): whole engine + port-0 mux
# next to the SRAM (fsk_near_f3), only the stub on the CPU side (fsk_cpu_stub).
#
#   util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/run_variant.sh f3 <sep> [gap]
#
# The first run of a variant hardens its blocks (fsk_near_f3 fsk_cpu_stub).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_top_f3
export DESIGN_NICKNAME = fsk_f3

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../src/fft_sk)
include $(THIS_DIR)/../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_near_f3.sv $(FSK_SRC)/fsk_top_f3.sv
export BLOCKS = fsk_near_f3 fsk_cpu_stub

include $(THIS_DIR)/../fsk_common/top.mk
