# Read data station at the SRAM's read port.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_rd_station
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_f0st_fft_rd_station

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_rd_station.sv

# Small and pin-limited (64 pins on each of two edges): wider than high.
# Narrower than the write station so it clears the port-0 station beside it
# (~19 um between them).
export CORE_ASPECT_RATIO = 0.5
export NMC_PIN_ROLE = near
include $(THIS_DIR)/../../fft_common/block.mk
# Lower than block.mk's 40: in a block this small the port and hold buffers
# roughly double the cell area (the read station filled to 95% and failed
# detailed placement at 40; the write station reached 91%).
export CORE_UTILIZATION = 25
