# Version B top level: the max engine is its own hardened block next to the
# SRAM; only the command/result handshake travels to the CPU stub.
#
#   util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/minmax_b/config.mk
#
# Same die, SRAM position, CPU location and settings as minmax_a/config.mk;
# everything not set here uses the ORFS / sky130hd platform defaults.
# Paths are relative to this file, not DESIGN_HOME (see minmax_a/cpu_side_a).
export PLATFORM        = sky130hd
export DESIGN_NAME     = top_b
export DESIGN_NICKNAME = minmax_b

THIS_DIR      := $(abspath $(dir $(DESIGN_CONFIG)))
MINMAX_SRC    := $(abspath $(THIS_DIR)/../../src/minmax)
MINMAX_COMMON := $(abspath $(THIS_DIR)/../minmax_common)

export VERILOG_FILES = $(MINMAX_SRC)/minmax_pkg.sv \
                       $(MINMAX_SRC)/reduce_engine.sv \
                       $(MINMAX_SRC)/cpu_stub.sv \
                       $(MINMAX_SRC)/top_b.sv
export SDC_FILE      = $(MINMAX_COMMON)/constraint.sdc

export BLOCKS = cpu_stub reduce_engine

# OpenRAM SRAM macro. Synthesis takes it as a black box from the Liberty
# file; its behavioral .v is for simulation only.
SRAM     = sky130_sram_1rw1r_64x256_8
SRAM_DIR = $(FLOW_HOME)/platforms/sky130ram/$(SRAM)
export ADDITIONAL_LEFS = $(SRAM_DIR)/$(SRAM).lef
export ADDITIONAL_LIBS = $(SRAM_DIR)/$(SRAM)_TT_1p8V_25C.lib
export ADDITIONAL_GDS  = $(SRAM_DIR)/$(SRAM).gds

# ---- The experiment variables -------------------------------------------
# MINMAX_SEPARATION: SRAM top edge to CPU stub, um (same meaning as in A).
# MINMAX_ENGINE_GAP: SRAM top edge to the engine block, um. Sweep it from
# near the SRAM toward the CPU, each value with its own FLOW_VARIANT.
export MINMAX_SEPARATION ?= 1000
export MINMAX_ENGINE_GAP ?= 20

# Same die-size formula as A, so A and B dies are identical.
DIE_H := $(shell awk 'BEGIN { h = 403.035 + $(MINMAX_SEPARATION) + 400; \
                              printf "%.2f", 2.72 * int(h / 2.72 + 0.999) }')
export DIE_AREA  = 0 0 1200.14 $(DIE_H)
export CORE_AREA = 10 10 1190.14 $(shell awk 'BEGIN { print $(DIE_H) - 10 }')

export MACRO_PLACEMENT_TCL = $(THIS_DIR)/macros.tcl

# Power grid: platform grid plus the SRAM hookup (see the file for why).
export PDN_TCL = $(MINMAX_COMMON)/top_pdn.tcl

# Skip the final-report IR-drop analysis: the OpenRAM LEF defect makes its
# connectivity check always fail (see minmax_a/config.mk, top_pdn.tcl).
export PWR_NETS_VOLTAGES =
export GND_NETS_VOLTAGES =
