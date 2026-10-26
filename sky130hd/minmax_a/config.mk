# Version A top level: compute on the CPU side, far from the SRAM.
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/minmax_a/config.mk
#
# The first run hardens cpu_side_a (./cpu_side_a/config.mk) and feeds its
# abstract LEF/Liberty in through ADDITIONAL_LEFS/LIBS (ORFS BLOCKS).
# Everything not set here uses the ORFS / sky130hd platform defaults.
#
# Paths are relative to this file, not DESIGN_HOME (see cpu_side_a/config.mk).
export PLATFORM        = sky130hd
export DESIGN_NAME     = top_a
export DESIGN_NICKNAME = minmax_a

THIS_DIR      := $(abspath $(dir $(DESIGN_CONFIG)))
MINMAX_SRC    := $(abspath $(THIS_DIR)/../../src/minmax)
MINMAX_COMMON := $(abspath $(THIS_DIR)/../minmax_common)

export VERILOG_FILES = $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/reduce_engine.sv \
                       $(MINMAX_SRC)/cpu_stub.sv \
                       $(MINMAX_SRC)/cpu_side_a.sv \
                       $(MINMAX_SRC)/rd_capture.sv \
                       $(MINMAX_SRC)/top_a.sv
export SDC_FILE      = $(MINMAX_COMMON)/constraint.sdc

export BLOCKS = cpu_side_a

# ---- Read pipeline stations -------------------------------------------------
# MINMAX_STATIONS: register stages on the read path between the SRAM and the
# CPU side. 0 = none; 1 = a capture register at the SRAM's read port
# (rd_capture, needed when dout1 can't reach the CPU side in the half cycle
# the SRAM leaves). Each configuration uses the fewest that meet timing.
export MINMAX_STATIONS ?= 0
ifeq ($(MINMAX_STATIONS),1)
  export BLOCKS += rd_capture
  export VERILOG_DEFINES += -DMINMAX_RD_CAPTURE
else ifneq ($(MINMAX_STATIONS),0)
  $(error MINMAX_STATIONS=$(MINMAX_STATIONS) not supported yet (0 or 1))
endif

# OpenRAM SRAM macro. Synthesis takes it as a black box from the Liberty
# file; its behavioral .v is for simulation only.
SRAM     = sky130_sram_1rw1r_64x256_8
SRAM_DIR = $(FLOW_HOME)/platforms/sky130ram/$(SRAM)
export ADDITIONAL_LEFS = $(SRAM_DIR)/$(SRAM).lef
export ADDITIONAL_LIBS = $(SRAM_DIR)/$(SRAM)_TT_1p8V_25C.lib
export ADDITIONAL_GDS  = $(SRAM_DIR)/$(SRAM).gds

# ---- The experiment variable ---------------------------------------------
# Edge-to-edge distance (um) from the SRAM's top (read-port) edge to the
# CPU-side block. Override on the command line, e.g. MINMAX_SEPARATION=500,
# together with FLOW_VARIANT so results don't overwrite each other.
# The die size and macro positions follow from it; left to defaults, the
# macro placer would put the two macros wherever it likes.
export MINMAX_SEPARATION ?= 1000

# Die height = SRAM (403.035) + separation + block + margins, rounded up
# to whole 2.72 um rows; 400 um covers the block and margins.
DIE_H := $(shell awk 'BEGIN { h = 403.035 + $(MINMAX_SEPARATION) + 400; \
                              printf "%.2f", 2.72 * int(h / 2.72 + 0.999) }')
export DIE_AREA  = 0 0 1200.14 $(DIE_H)
export CORE_AREA = 10 10 1190.14 $(shell awk 'BEGIN { print $(DIE_H) - 10 }')

export MACRO_PLACEMENT_TCL = $(THIS_DIR)/macros.tcl

# Power grid: platform grid plus the SRAM hookup (see the file for why).
export PDN_TCL = $(MINMAX_COMMON)/top_pdn.tcl

# Skip the final-report IR-drop analysis (ORFS's switch: empty voltages).
# It begins with a power-grid connectivity check, which always fails here on
# a defect in the OpenRAM LEF (overlapping vdd/gnd pads; see top_pdn.tcl).
# IR drop isn't part of this study; the block still gets its own analysis.
export PWR_NETS_VOLTAGES =
export GND_NETS_VOLTAGES =
