# Version IB top level: ibex on the CPU side starts the reduction engine,
# which is its own block next to the SRAM: minmax_b with a real CPU. Only
# the command/result handshake crosses the separation.
#
#   util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/run_variant.sh ib <sep> [gap]
#
# Same floorplan as minmax_b. 10 ns clock (see the SDC).
export PLATFORM        = sky130hd
export DESIGN_NAME     = top_ib
export DESIGN_NICKNAME = minmax_ib

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
include $(THIS_DIR)/../minmax_ibex_common/top.mk

export VERILOG_FILES = $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/top_ib.sv

export BLOCKS = cpu_ibex reduce_engine
ifneq ($(MINMAX_STATIONS),0)
  $(error MINMAX_STATIONS=$(MINMAX_STATIONS) not supported for IB (0))
endif

export MACRO_PLACEMENT_TCL = $(abspath $(THIS_DIR)/../minmax_b/macros.tcl)
