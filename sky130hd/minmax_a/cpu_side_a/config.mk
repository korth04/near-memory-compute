# Version A CPU-side block: cpu_stub + reduce_engine, hardened as one macro.
# Built automatically by the top level (BLOCKS = cpu_side_a in ../config.mk).
# Everything not set here uses the ORFS / sky130hd platform defaults.
#
# Paths are relative to this file, not DESIGN_HOME: under util/docker_shell,
# DESIGN_HOME is the image's own designs/ tree, while ORFS's flow/ (which holds nmc-study/) is at /work.
# (DESIGN_DIR isn't set yet when this file is read, so use DESIGN_CONFIG.)
export PLATFORM        = sky130hd
export DESIGN_NAME     = cpu_side_a
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = minmax_a_cpu_side_a

THIS_DIR      := $(abspath $(dir $(DESIGN_CONFIG)))
MINMAX_SRC    := $(abspath $(THIS_DIR)/../../../src/minmax)
MINMAX_COMMON := $(abspath $(THIS_DIR)/../../minmax_common)

export VERILOG_FILES = $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/reduce_engine.sv \
                       $(MINMAX_SRC)/cpu_stub.sv \
                       $(MINMAX_SRC)/cpu_side_a.sv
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
