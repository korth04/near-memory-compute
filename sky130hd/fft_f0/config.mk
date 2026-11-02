# FFT F0 top level (baseline): all FFT logic on the CPU side, far from the
# SRAM (counterpart of minmax_a). Every SRAM read and write crosses the
# distance: per butterfly, one 64-bit word each way plus addresses.
#
#   util/docker_shell bash /work/nmc-study/sky130hd/fft_common/run_variant.sh f0 <sep>
#
# The first run hardens both blocks: fft_cpu_side_f0 (CPU stand-in + whole
# engine, far) and fft_p0_station (write register + port-0 mux, next to the
# SRAM; without it the write bus failed setup by 1.27 ns at 1000 um).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_top_f0
export DESIGN_NICKNAME = fft_f0

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../src/fft)
include $(THIS_DIR)/../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) \
                       $(FFT_SRC)/fft_p0_station.sv \
                       $(FFT_SRC)/fft_cpu_side_f0.sv \
                       $(FFT_SRC)/fft_top_f0.sv
export BLOCKS = fft_cpu_side_f0 fft_p0_station

include $(THIS_DIR)/../fft_common/top.mk
