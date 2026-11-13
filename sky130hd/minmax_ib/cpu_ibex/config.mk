# Version IB block: ibex CPU side (cpu_ibex), the same block in IS and IB.
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = cpu_ibex
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = minmax_ib_cpu_ibex

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
include $(THIS_DIR)/../../minmax_ibex_common/block.mk
include $(THIS_DIR)/../../minmax_ibex_common/ibex.mk

export VERILOG_FILES = $(IBEX_FILES) \
                       $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/mi_rom.sv \
                       $(MINMAX_SRC)/cpu_ibex.sv

export NMC_PIN_ROLE = cpu
