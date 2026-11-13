# Version IA block: ibex and the reduction engine in one CPU-side block.
# Built automatically by the top level (BLOCKS in ../config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = cpu_side_ia
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = minmax_ia_cpu_side_ia

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
include $(THIS_DIR)/../../minmax_ibex_common/block.mk
include $(THIS_DIR)/../../minmax_ibex_common/ibex.mk

export VERILOG_FILES = $(IBEX_FILES) \
                       $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/mi_rom.sv \
                       $(MINMAX_SRC)/cpu_ibex.sv \
                       $(MINMAX_SRC)/reduce_engine.sv \
                       $(MINMAX_SRC)/cpu_side_ia.sv

export NMC_PIN_ROLE = cpu
