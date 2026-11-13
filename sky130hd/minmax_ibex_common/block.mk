# Settings shared by the ibex minmax hardened blocks: the same as the stub
# minmax / FFT blocks, plus the 10 ns SDC. Include after THIS_DIR is set
# (block config dirs are one level deeper than the tops).
MINMAX_SRC    := $(abspath $(THIS_DIR)/../../../src/minmax)
MINMAX_COMMON := $(abspath $(THIS_DIR)/../../minmax_common)
IBEX_COMMON   := $(abspath $(THIS_DIR)/../../minmax_ibex_common)

export SDC_FILE = $(IBEX_COMMON)/constraint.sdc

# ORFS has no default die size; this is the usual way to set it (gcd uses 38).
export CORE_UTILIZATION = 40

# Power grid: platform grid without met5, so the top level can connect to it.
export PDN_TCL = $(MINMAX_COMMON)/block_pdn.tcl

# Route only up to met4 (see minmax_a/cpu_side_a/config.mk, PDN-0006).
export MAX_ROUTING_LAYER = met4

# Pin sides: pins face what they connect to (SRAM south, CPU side north).
# Each block config sets NMC_PIN_ROLE = cpu | near (see the script).
export IO_CONSTRAINTS = $(MINMAX_COMMON)/block_pins.tcl
