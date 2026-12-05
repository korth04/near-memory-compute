# In-place-FFT-on-ibex block fft_cpu_ibex (i3). Built automatically by the top level.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_cpu_ibex
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_i3_fft_cpu_ibex

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk
include $(THIS_DIR)/../../minmax_ibex_common/ibex.mk

export VERILOG_FILES = $(IBEX_FILES) $(FFT_RTL) $(FFT_SRC)/fft_rom.sv $(FFT_SRC)/fft_cpu_ibex.sv
export NMC_PIN_ROLE = cpu
include $(THIS_DIR)/../../fft_common/block_ibex.mk
