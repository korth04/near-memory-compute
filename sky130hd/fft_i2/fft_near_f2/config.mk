# In-place-FFT-on-ibex block fft_near_f2 (i2). Built automatically by the top level.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_near_f2
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_i2_fft_near_f2

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_near_f2.sv
export NMC_PIN_ROLE = near
include $(THIS_DIR)/../../fft_common/block_ibex.mk
