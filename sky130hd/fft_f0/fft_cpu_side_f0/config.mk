# FFT F0 CPU-side block: CPU stand-in, whole FFT engine, port-0 mux.
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_cpu_side_f0
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_f0_fft_cpu_side_f0

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_cpu_side_f0.sv

export NMC_PIN_ROLE = cpu
include $(THIS_DIR)/../../fft_common/block.mk
