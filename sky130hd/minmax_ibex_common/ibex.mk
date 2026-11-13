# ibex sources for a block that contains cpu_ibex. ibex needs the slang
# frontend (as in ORFS's designs/sky130hd/ibex); slang reads all files at
# once, ours included. The sources are this ORFS clone's designs/src/ibex_sv
# (lowRISC ibex 77d8010, ORFS's default configuration: RV32IMC, fast
# multiplier, flop register file, no PMP / icache / writeback stage).
#
# No adder mapping (as ORFS's own ibex config: "Adders degrade ibex setup
# repair"). With the platform's mapping, ibex's fast multiplier becomes
# ripple chains of fa_1/fa_2 cells that ABC can't restructure: cpu_ibex alone
# met 10 ns by only 0.07 ns, and cpu_side_ia (ibex + engine) failed by
# 0.21 ns (TNS -9.7 ns) on instr_rdata_id -> multiplier -> register file,
# through 12 full adders (2026-11-13). Required, so it is set.
export ADDER_MAP_FILE :=

# ORFS's ibex config also sets SWAP_ARITH_OPERATORS, CTS clustering,
# PLACE_DENSITY_LB_ADDON and a FASTROUTE_TCL for its 8 ns target; at 10 ns
# the platform defaults are kept (study policy).
IBEX_SRC := $(abspath $(THIS_DIR)/../../../../designs/src/ibex_sv)

IBEX_FILES := $(sort $(wildcard $(IBEX_SRC)/*.sv)) \
              $(IBEX_SRC)/syn/rtl/prim_clock_gating.v

export VERILOG_INCLUDE_DIRS = $(IBEX_SRC)/vendor/lowrisc_ip/prim/rtl/
export SYNTH_HDL_FRONTEND = slang
