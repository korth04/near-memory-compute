# Version B block: reduction engine (max or sum), placed next to the SRAM.
# Built automatically by the top level (BLOCKS in ../config.mk). Same settings
# as minmax_a/cpu_side_a; everything else uses the ORFS / sky130hd defaults.
export PLATFORM        = sky130hd
export DESIGN_NAME     = reduce_engine
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = minmax_b_reduce_engine

THIS_DIR      := $(abspath $(dir $(DESIGN_CONFIG)))
MINMAX_SRC    := $(abspath $(THIS_DIR)/../../../src/minmax)
MINMAX_COMMON := $(abspath $(THIS_DIR)/../../minmax_common)

export VERILOG_FILES = $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/reduce_engine.sv
export SDC_FILE      = $(MINMAX_COMMON)/constraint.sdc

# ORFS has no default die size; this is the usual way to set it (gcd uses 38).
export CORE_UTILIZATION = 40

# Power grid: platform grid without met5, so the top level can connect to it.
export PDN_TCL = $(MINMAX_COMMON)/block_pdn.tcl

# Route only up to met4: the top level runs its met5 power straps over the
# block and drops vias onto the block's met4 power pins. Any met5 routing
# inside makes the abstract obstruct met5 over the whole block, and the top
# PDN then fails (PDN-0006). Same as designs/gf180/uart-blocks/uart_rx.
export MAX_ROUTING_LAYER = met4
