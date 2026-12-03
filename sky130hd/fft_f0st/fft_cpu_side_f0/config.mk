# fft_f0's CPU-side block. With FFT_STATIONS=1 it is identical to fft_f0's
# (the scan copies it from there); with 2 it is re-hardened with the define.
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_cpu_side_f0
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_f0st_fft_cpu_side_f0

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_cpu_side_f0.sv

# FFT_STATIONS=2: the core captures read data one cycle later.
ifeq ($(FFT_STATIONS),2)
  export VERILOG_DEFINES += -DFFT_RD_STATION
endif

export NMC_PIN_ROLE = cpu
include $(THIS_DIR)/../../fft_common/block.mk
