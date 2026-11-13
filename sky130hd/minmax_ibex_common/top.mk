# Settings shared by the ibex minmax tops (minmax_is, minmax_ia, minmax_ib).
# Same policy, SRAM, PDN and floorplan as minmax_a / minmax_b; only the SDC
# (10 ns) and the room left for the larger CPU-side block differ.
# Include after THIS_DIR is set.
#
# The tops use the default Verilog frontend: every hardened block (including
# the ibex block) is read as a black box from its abstract Liberty, so the
# ibex sources are not needed here.
MINMAX_SRC    := $(abspath $(THIS_DIR)/../../src/minmax)
MINMAX_COMMON := $(abspath $(THIS_DIR)/../minmax_common)
IBEX_COMMON   := $(abspath $(THIS_DIR)/../minmax_ibex_common)

export SDC_FILE = $(IBEX_COMMON)/constraint.sdc

# OpenRAM SRAM macro. Synthesis takes it as a black box from the Liberty
# file; its behavioral .v is for simulation only.
SRAM     = sky130_sram_1rw1r_64x256_8
SRAM_DIR = $(FLOW_HOME)/platforms/sky130ram/$(SRAM)
export ADDITIONAL_LEFS = $(SRAM_DIR)/$(SRAM).lef
export ADDITIONAL_LIBS = $(SRAM_DIR)/$(SRAM)_TT_1p8V_25C.lib
export ADDITIONAL_GDS  = $(SRAM_DIR)/$(SRAM).gds

# ---- The experiment variables (as minmax_a / minmax_b) ----------------------
# MINMAX_SEPARATION: SRAM top edge to the CPU-side block, um.
# MINMAX_ENGINE_GAP: SRAM top edge to the engine block (IB only), um.
# MINMAX_STATIONS:   1 = read capture register at the SRAM (IS / IA only).
export MINMAX_SEPARATION ?= 1000
export MINMAX_ENGINE_GAP ?= 20
export MINMAX_STATIONS   ?= 0

# Die height = SRAM (403.035) + separation + CPU-side block + margins, in
# whole 2.72 um rows. The ibex block is far larger than the stub (ibex alone
# was ~190k um^2 at 74% after CTS in the 4 ns check), so 800 um instead of
# minmax's 400.
DIE_H := $(shell awk 'BEGIN { h = 403.035 + $(MINMAX_SEPARATION) + 800; \
                              printf "%.2f", 2.72 * int(h / 2.72 + 0.999) }')
export DIE_AREA  = 0 0 1200.14 $(DIE_H)
export CORE_AREA = 10 10 1190.14 $(shell awk 'BEGIN { print $(DIE_H) - 10 }')

# Power grid: platform grid plus the SRAM hookup (see the file for why).
export PDN_TCL = $(MINMAX_COMMON)/top_pdn.tcl

# Skip the final-report IR-drop analysis: the OpenRAM LEF defect makes its
# connectivity check always fail (see minmax_a/config.mk, top_pdn.tcl).
export PWR_NETS_VOLTAGES =
export GND_NETS_VOLTAGES =
