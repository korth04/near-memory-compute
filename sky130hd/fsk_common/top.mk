# Settings shared by the Stockham FFT top levels (fsk_f0, fsk_f2, fsk_f3).
# Same policy as the in-place FFT (fft_common/top.mk); what differs is the
# SRAM (sky130_sram_1rw1r_128x256_8, 128-bit words, 1141.72 x 632.475 um),
# its power straps (fsk_common/top_pdn.tcl) and the floorplan sizes.
# Include after THIS_DIR is set.
NMC_COMMON := $(abspath $(THIS_DIR)/../minmax_common)
FSK_COMMON := $(abspath $(THIS_DIR)/../fsk_common)
export SDC_FILE = $(NMC_COMMON)/constraint.sdc

SRAM     = sky130_sram_1rw1r_128x256_8
SRAM_DIR = $(FLOW_HOME)/platforms/sky130ram/$(SRAM)
export ADDITIONAL_LEFS = $(SRAM_DIR)/$(SRAM).lef
export ADDITIONAL_LIBS = $(SRAM_DIR)/$(SRAM)_TT_1p8V_25C.lib
export ADDITIONAL_GDS  = $(SRAM_DIR)/$(SRAM).gds

# ---- The experiment variables (same meaning as fft_common/top.mk) --------------
# FFT_SEPARATION: SRAM top edge to the CPU-side block, um.
# FFT_NEAR_GAP:   SRAM top edge to the near-memory block (F2, F3), um.
export FFT_SEPARATION ?= 1000
export FFT_NEAR_GAP   ?= 20

# Die height = SRAM (632.475) + separation + CPU-side block + margins, in
# whole 2.72 um rows. FSK_CPU_ROOM: room for the CPU-side block. The F0
# block holds the whole engine with two multipliers (about twice the in-place
# engine's datapath), so it is larger than fft's (700 um there).
FSK_CPU_ROOM ?= 1000
DIE_H := $(shell awk 'BEGIN { h = 632.475 + $(FFT_SEPARATION) + $(FSK_CPU_ROOM); \
                              printf "%.2f", 2.72 * int(h / 2.72 + 0.999) }')
# Die width: the SRAM (1141.72 um) at x = 79.58 plus the same right margin
# as the 64x256 layouts.
export DIE_AREA  = 0 0 1300.14 $(DIE_H)
export CORE_AREA = 10 10 1290.14 $(shell awk 'BEGIN { print $(DIE_H) - 10 }')

export MACRO_PLACEMENT_TCL = $(FSK_COMMON)/macros.tcl

# Power grid: platform grid plus the SRAM hookup for this macro.
export PDN_TCL = $(FSK_COMMON)/top_pdn.tcl

# Skip the final-report IR-drop analysis: the OpenRAM LEF has the same
# overlapping vdd/gnd pads in this macro (columns x = 214.47 and 927.04),
# so its connectivity check always fails (see minmax_common/top_pdn.tcl).
export PWR_NETS_VOLTAGES =
export GND_NETS_VOLTAGES =
