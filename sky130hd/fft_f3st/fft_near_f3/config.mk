# fft_f3's near-memory block (whole FFT engine + port-0 mux), unchanged; the scan
# copies it from fft_f3.
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_near_f3
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_f3st_fft_near_f3

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_near_f3.sv

export NMC_PIN_ROLE = near
include $(THIS_DIR)/../../fft_common/block.mk
