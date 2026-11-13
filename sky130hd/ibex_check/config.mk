# Feasibility check: stock ORFS ibex_core alone at the study clock (4 ns).
# Same settings as designs/sky130hd/ibex/config.mk (ORFS's reference, 8 ns)
# except the SDC. Throwaway: answers "does ibex close at 4 ns in sky130hd?".
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/ibex_check/config.mk
export DESIGN_NICKNAME = ibex_check
export DESIGN_NAME     = ibex_core
export PLATFORM        = sky130hd

THIS_DIR  := $(abspath $(dir $(DESIGN_CONFIG)))
IBEX_SRC  := $(abspath $(THIS_DIR)/../../../designs/src/ibex_sv)

export VERILOG_FILES = $(sort $(wildcard $(IBEX_SRC)/*.sv)) \
    $(IBEX_SRC)/syn/rtl/prim_clock_gating.v
export VERILOG_INCLUDE_DIRS = $(IBEX_SRC)/vendor/lowrisc_ip/prim/rtl/
export SYNTH_HDL_FRONTEND = slang

export SDC_FILE = $(THIS_DIR)/constraint.sdc

export ADDER_MAP_FILE :=
export CORE_UTILIZATION = 50
export PLACE_DENSITY_LB_ADDON = 0.25
export TNS_END_PERCENT = 100
export FASTROUTE_TCL = $(FLOW_HOME)/designs/sky130hd/ibex/fastroute.tcl
export CTS_CLUSTER_SIZE = 20
export CTS_CLUSTER_DIAMETER = 50
export SWAP_ARITH_OPERATORS = 1
export OPENROAD_HIERARCHICAL = 1
