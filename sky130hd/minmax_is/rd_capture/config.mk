# Version IS block (MINMAX_STATIONS=1): read capture register at the SRAM.
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = rd_capture
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = minmax_is_rd_capture

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
include $(THIS_DIR)/../../minmax_ibex_common/block.mk

export VERILOG_FILES = $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/rd_capture.sv

# rd_data_i faces the SRAM, rd_data_o the CPU side (block_pins.tcl).
export NMC_PIN_ROLE = near
