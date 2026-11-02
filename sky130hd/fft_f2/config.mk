# FFT F2 top level: the add/subtract half of the butterfly, with sequencing
# and gather/scatter (fft_near_f2), next to the SRAM; the multiplier and
# twiddle ROM on the CPU side (fft_cpu_side_f2). SRAM data stays local; per
# butterfly 34 + 7 bits go to the multiplier and 32 come back.
#
#   util/docker_shell bash /work/nmc-study/sky130hd/fft_common/run_variant.sh f2 <sep> [gap]
#
# The first run hardens both blocks (./fft_near_f2, ./fft_cpu_side_f2).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_top_f2
export DESIGN_NICKNAME = fft_f2

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../src/fft)
include $(THIS_DIR)/../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) \
                       $(FFT_SRC)/fft_near_f2.sv \
                       $(FFT_SRC)/fft_cpu_side_f2.sv \
                       $(FFT_SRC)/fft_top_f2.sv
export BLOCKS = fft_near_f2 fft_cpu_side_f2

include $(THIS_DIR)/../fft_common/top.mk
