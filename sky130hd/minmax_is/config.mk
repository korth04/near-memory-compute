# Version IS top level: ibex reduces in software on the CPU side, loading
# every element from the SRAM across the separation (no engine).
#
#   util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/run_variant.sh is <sep> - [stations]
#
# Same floorplan as minmax_a (u_cpu MINMAX_SEPARATION um north of the SRAM,
# optional read capture u_cap at the SRAM). 10 ns clock (see the SDC).
export PLATFORM        = sky130hd
export DESIGN_NAME     = top_is
export DESIGN_NICKNAME = minmax_is

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
include $(THIS_DIR)/../minmax_ibex_common/top.mk

export VERILOG_FILES = $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/rd_capture.sv \
                       $(MINMAX_SRC)/top_is.sv

export BLOCKS = cpu_ibex
ifeq ($(MINMAX_STATIONS),1)
  export BLOCKS += rd_capture
  export VERILOG_DEFINES += -DMINMAX_RD_CAPTURE
else ifneq ($(MINMAX_STATIONS),0)
  $(error MINMAX_STATIONS=$(MINMAX_STATIONS) not supported (0 or 1))
endif

export MACRO_PLACEMENT_TCL = $(abspath $(THIS_DIR)/../minmax_a/macros.tcl)
