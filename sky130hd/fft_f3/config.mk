# FFT F3 top level (reference bound, counterpart of minmax_b): the whole FFT
# engine and the port-0 mux (fft_near_f3) next to the SRAM; only the CPU
# stand-in (fft_cpu_stub) on the CPU side. Per FFT only the command and done
# cross the separation (plus the CPU's input load / read-back when idle).
#
#   util/docker_shell bash /work/nmc-study/sky130hd/fft_common/run_variant.sh f3 <sep> [gap]
#
# The first run hardens both blocks (./fft_near_f3, ./fft_cpu_stub).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_top_f3
export DESIGN_NICKNAME = fft_f3

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../src/fft)
include $(THIS_DIR)/../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) \
                       $(FFT_SRC)/fft_near_f3.sv \
                       $(FFT_SRC)/fft_top_f3.sv
export BLOCKS = fft_near_f3 fft_cpu_stub

include $(THIS_DIR)/../fft_common/top.mk
