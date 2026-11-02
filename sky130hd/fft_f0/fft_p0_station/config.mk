# FFT F0 port-0 station: engine write register + port-0 mux, next to the
# SRAM. Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = fft_p0_station
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = fft_f0_fft_p0_station

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
FFT_SRC  := $(abspath $(THIS_DIR)/../../../src/fft)
include $(THIS_DIR)/../../fft_common/fft_files.mk

export VERILOG_FILES = $(FFT_RTL) $(FFT_SRC)/fft_p0_station.sv

# Pin-limited block: with the pin rule (minmax_common/block_pins.tcl) the top
# edge carries 219 pins (CPU port-0 signals in, engine writes in, read data
# out), but the block is small (~15k um^2 at 40% utilization): square it is
# ~125 um wide, at height / width 0.5 ~177 um (188 slots, PPL-0111). Same area,
# wide and flat instead: 0.25 gives ~250 x 62 um (~265 slots), long edges
# facing the SRAM and the CPU side.
export CORE_ASPECT_RATIO = 0.25
export NMC_PIN_ROLE = near
include $(THIS_DIR)/../../fft_common/block.mk
