# In-place-FFT-on-ibex block fft_cpu_side_i2 (i2). Built automatically by the top level.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_cpu_side_i2
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_i2_fft_cpu_side_i2

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk
include $(THIS_DIR)/../../minmax_ibex_common/ibex.mk

export VERILOG_FILES = $(IBEX_FILES) $(FFT_RTL) $(FFT_SRC)/fft_rom.sv $(FFT_SRC)/fft_cpu_ibex.sv $(FFT_SRC)/fft_cpu_side_i2.sv
export NMC_PIN_ROLE = cpu
include $(THIS_DIR)/../../fft_common/block_ibex.mk
