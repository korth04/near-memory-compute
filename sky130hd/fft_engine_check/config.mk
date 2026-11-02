# Timing check of fft_engine alone through the full ORFS flow at the 4 ns study
# clock. Not a study configuration (no SRAM, no floorplan experiment): it only
# confirms the engine's pipeline closes timing before it is split into
# hardened blocks for the near-memory variants. Platform defaults throughout.
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/fft_engine_check/config.mk route
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_engine
export DESIGN_NICKNAME = fft_engine_check

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../src/fft)

include $(THIS_DIR)/../fft_common/fft_files.mk
export VERILOG_FILES = $(FFT_RTL)
export SDC_FILE      = $(abspath $(THIS_DIR)/../minmax_common/constraint.sdc)

# ORFS has no default die size; same as the minmax blocks.
export CORE_UTILIZATION = 40
