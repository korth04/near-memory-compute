# Settings shared by the FFT top levels (fft_f0, fft_f2). Same policy and
# floorplan as minmax_a / minmax_b: ORFS / sky130hd defaults except what the
# experiment needs. Include after THIS_DIR is set.
NMC_COMMON := $(abspath $(THIS_DIR)/../minmax_common)
export SDC_FILE = $(NMC_COMMON)/constraint.sdc

# OpenRAM SRAM macro. Synthesis takes it as a black box from the Liberty
# file; its behavioral .v is for simulation only.
SRAM     = sky130_sram_1rw1r_64x256_8
SRAM_DIR = $(FLOW_HOME)/platforms/sky130ram/$(SRAM)
export ADDITIONAL_LEFS = $(SRAM_DIR)/$(SRAM).lef
export ADDITIONAL_LIBS = $(SRAM_DIR)/$(SRAM)_TT_1p8V_25C.lib
export ADDITIONAL_GDS  = $(SRAM_DIR)/$(SRAM).gds

# ---- The experiment variables -------------------------------------------
# FFT_SEPARATION: SRAM top edge to the CPU-side block, um.
# FFT_NEAR_GAP:   SRAM top edge to the near-memory block (F2), um.
# Override on the command line together with FLOW_VARIANT (run_variant.sh).
export FFT_SEPARATION ?= 1000
export FFT_NEAR_GAP   ?= 20

# Die height = SRAM (403.035) + separation + CPU-side block + margins,
# rounded up to whole 2.72 um rows. The FFT blocks are larger than minmax's
# (the whole engine is ~103k um^2 of cells, ~505 um square at 40%
# utilization), so 700 um covers the block and margins (minmax used 400).
DIE_H := $(shell awk 'BEGIN { h = 403.035 + $(FFT_SEPARATION) + 700; \
                              printf "%.2f", 2.72 * int(h / 2.72 + 0.999) }')
export DIE_AREA  = 0 0 1200.14 $(DIE_H)
export CORE_AREA = 10 10 1190.14 $(shell awk 'BEGIN { print $(DIE_H) - 10 }')

export MACRO_PLACEMENT_TCL = $(abspath $(THIS_DIR)/../fft_common/macros.tcl)

# Power grid: platform grid plus the SRAM hookup (see the file for why).
export PDN_TCL = $(NMC_COMMON)/top_pdn.tcl

# Skip the final-report IR-drop analysis: the OpenRAM LEF defect makes its
# connectivity check always fail (see minmax_a/config.mk, top_pdn.tcl).
export PWR_NETS_VOLTAGES =
export GND_NETS_VOLTAGES =
