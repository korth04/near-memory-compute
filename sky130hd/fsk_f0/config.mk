# Stockham FFT F0 top level (baseline): stub + whole engine on the CPU side
# (fsk_cpu_side_f0), only the port-0 station (fsk_p0_station) next to the SRAM.
#
#   util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/run_variant.sh f0 <sep> [gap]
#
# The first run of a variant hardens its blocks (fsk_cpu_side_f0 fsk_p0_station).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fsk_top_f0
export DESIGN_NICKNAME = fsk_f0

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FSK_SRC  := $(abspath $(THIS_DIR)/../../src/fft_sk)
include $(THIS_DIR)/../fsk_common/fsk_files.mk

export VERILOG_FILES = $(FSK_RTL) $(FSK_SRC)/fsk_p0_station.sv $(FSK_SRC)/fsk_cpu_side_f0.sv $(FSK_SRC)/fsk_top_f0.sv
export BLOCKS = fsk_cpu_side_f0 fsk_p0_station

include $(THIS_DIR)/../fsk_common/top.mk
