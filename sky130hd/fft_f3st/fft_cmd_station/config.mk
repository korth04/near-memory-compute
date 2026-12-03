# Command station, half way between the CPU side and the engine.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_cmd_station
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_f3st_fft_cmd_station

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_cmd_station.sv

# 18 registers, 18 pins per edge. As fft_rq_station: wider than high so the
# core is wide enough for the block power grid's met4 straps (PDN-0185), and
# a lower utilization because port buffers double the area of a block this
# small.
export CORE_ASPECT_RATIO = 0.5
export NMC_PIN_ROLE = near
include $(THIS_DIR)/../../fft_common/block.mk
export CORE_UTILIZATION = 25
