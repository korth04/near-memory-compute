# Version IA top level: ibex and the reduction engine together on the CPU
# side (cpu_side_ia), far from the SRAM: minmax_a with a real CPU.
#
#   util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/run_variant.sh ia <sep> - [stations]
#
# Same floorplan as minmax_a. 10 ns clock (see the SDC).
export PLATFORM        = sky130hd
export DESIGN_NAME     = top_ia
export DESIGN_NICKNAME = minmax_ia

THIS_DIR := $(abspath $(dir $(DESIGN_CONFIG)))
include $(THIS_DIR)/../minmax_ibex_common/top.mk

export VERILOG_FILES = $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/rd_capture.sv \
                       $(MINMAX_SRC)/top_ia.sv

export BLOCKS = cpu_side_ia
ifeq ($(MINMAX_STATIONS),1)
  export BLOCKS += rd_capture
  export VERILOG_DEFINES += -DMINMAX_RD_CAPTURE
else ifneq ($(MINMAX_STATIONS),0)
  $(error MINMAX_STATIONS=$(MINMAX_STATIONS) not supported (0 or 1))
endif

export MACRO_PLACEMENT_TCL = $(abspath $(THIS_DIR)/../minmax_a/macros.tcl)
