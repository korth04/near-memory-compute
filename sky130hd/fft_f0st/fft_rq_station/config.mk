# Read request station, half way along the read request path.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_rq_station
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_f0st_fft_rq_station

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_rq_station.sv

# Only 9 registers: at a square shape the core is ~27 um wide, too narrow
# for the block power grid's met4 straps (PDN-0185). Wider than high.
export CORE_ASPECT_RATIO = 0.5
export NMC_PIN_ROLE = near
include $(THIS_DIR)/../../fft_common/block.mk
# As the other stations: port buffers double the area of a block this small.
export CORE_UTILIZATION = 25
