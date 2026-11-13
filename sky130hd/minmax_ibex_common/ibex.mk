# ibex sources for a block that contains cpu_ibex. ibex needs the slang
# frontend (as in ORFS's designs/sky130hd/ibex); slang reads all files at
# once, ours included. The sources are this ORFS clone's designs/src/ibex_sv
# (lowRISC ibex 77d8010, ORFS's default configuration: RV32IMC, fast
# multiplier, flop register file, no PMP / icache / writeback stage).
#
# ORFS's ibex config also sets ADDER_MAP_FILE, SWAP_ARITH_OPERATORS, CTS
# clustering, PLACE_DENSITY_LB_ADDON and a FASTROUTE_TCL, all for its 8 ns
# target. At 10 ns the platform defaults are kept (study policy).
IBEX_SRC := $(abspath $(THIS_DIR)/../../../../designs/src/ibex_sv)

IBEX_FILES := $(sort $(wildcard $(IBEX_SRC)/*.sv)) \
              $(IBEX_SRC)/syn/rtl/prim_clock_gating.v

export VERILOG_INCLUDE_DIRS = $(IBEX_SRC)/vendor/lowrisc_ip/prim/rtl/
export SYNTH_HDL_FRONTEND = slang
