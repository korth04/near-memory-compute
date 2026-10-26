# Version A block: read-data capture register at the SRAM's read port.
# Built automatically by the top level when MINMAX_STATIONS=1 (BLOCKS in
# ../config.mk). Same settings as cpu_side_a; everything else uses the
# ORFS / sky130hd defaults.
export PLATFORM        = sky130hd
export DESIGN_NAME     = rd_capture
# Must be <parent nickname>_<block> so results land where the parent expects.
export DESIGN_NICKNAME = minmax_a_rd_capture

THIS_DIR      := $(abspath $(dir $(DESIGN_CONFIG)))
MINMAX_SRC    := $(abspath $(THIS_DIR)/../../../src/minmax)
MINMAX_COMMON := $(abspath $(THIS_DIR)/../../minmax_common)

export VERILOG_FILES = $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/rd_capture.sv
export SDC_FILE      = $(MINMAX_COMMON)/constraint.sdc

# ORFS has no default die size; this is the usual way to set it (gcd uses 38).
export CORE_UTILIZATION = 40

# Power grid: platform grid without met5, so the top level can connect to it.
export PDN_TCL = $(MINMAX_COMMON)/block_pdn.tcl

# Route only up to met4 (see ../cpu_side_a/config.mk).
export MAX_ROUTING_LAYER = met4
