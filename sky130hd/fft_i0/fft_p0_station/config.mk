# In-place-FFT-on-ibex block fft_p0_station (i0). Built automatically by the top level.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_p0_station
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_i0_fft_p0_station

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_p0_station.sv
export CORE_ASPECT_RATIO = 0.25
export NMC_PIN_ROLE = near
include $(THIS_DIR)/../../fft_common/block_ibex.mk
