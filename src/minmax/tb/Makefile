# RTL lint and simulation for the minmax designs (native WSL tools, not Docker).
#
#   make lint                 Verilator lint of all tops (synthesizable RTL only)
#   make sim TOP=top_a        Verilator simulation (CAP=1: A/IS/IA with the read capture)
#   TOP=top_is|top_ia|top_ib  the ibex systems (10 ns clock, firmware in ../fw)
#   make sim-iverilog TOP=top_b
#   make vcd TOP=top_a OP=sum simulation + VCD of the loop-mode window (OP=max|sum)
#   make gls TOP=top_a VARIANT=a_s1000_n0 OP=max   gate-level sim of a finished layout
#
# Needs: verilator (5.x), iverilog (optional)

TOP      ?= top_a
OP       ?= max
CAP      ?= 0       # 1: version A with the read capture register (rd_capture)
FLOW_DIR := $(abspath ../../../..)
SRC_DIR  := $(abspath ..)
BUILD    := build/$(TOP)$(if $(filter 1,$(CAP)),_cap)
DEFS     := $(if $(filter 1,$(CAP)),-DMINMAX_RD_CAPTURE)

# ibex systems: 10 ns clock (ibex needs ~8.7 ns in sky130hd), and a software
# scan takes thousands of cycles.
IBEX_TOPS := top_is top_ia top_ib
IS_IBEX   := $(filter $(TOP),$(IBEX_TOPS))
ifneq ($(IS_IBEX),)
  DEFS += -DCLK_NS=10.0 -DSCAN_TIMEOUT=20000
endif
IBEX_DIR := $(FLOW_DIR)/designs/src/ibex_sv
IBEX_RTL := $(IBEX_DIR)/ibex_pkg.sv \
            $(filter-out $(IBEX_DIR)/ibex_pkg.sv,$(sort $(wildcard $(IBEX_DIR)/*.sv))) \
            $(IBEX_DIR)/syn/rtl/prim_clock_gating.v
IBEX_INC := -I$(IBEX_DIR)/vendor/lowrisc_ip/prim/rtl

SRAM     := sky130_sram_1rw1r_64x256_8
SRAM_V   := $(FLOW_DIR)/platforms/sky130ram/$(SRAM)/$(SRAM).v
SRAM_SIM := build/$(SRAM)_sim.v

RTL := $(SRC_DIR)/minmax_pkg.sv \
       $(SRC_DIR)/rd_capture.sv \
       $(SRC_DIR)/reduce_engine.sv \
       $(SRC_DIR)/cpu_stub.sv \
       $(SRC_DIR)/cpu_side_a.sv \
       $(SRC_DIR)/top_a.sv \
       $(SRC_DIR)/top_b.sv
RTL_IBEX := $(SRC_DIR)/minmax_pkg.sv \
            $(SRC_DIR)/rd_capture.sv \
            $(SRC_DIR)/reduce_engine.sv \
            $(SRC_DIR)/mi_rom.sv \
            $(SRC_DIR)/cpu_ibex.sv \
            $(SRC_DIR)/cpu_side_ia.sv \
            $(SRC_DIR)/top_is.sv \
            $(SRC_DIR)/top_ia.sv \
            $(SRC_DIR)/top_ib.sv
SIM_RTL := $(if $(IS_IBEX),$(IBEX_RTL) $(RTL_IBEX),$(RTL))
SIM_INC := $(if $(IS_IBEX),$(IBEX_INC))

TB := tb_minmax.sv

.PHONY: lint lint-ibex sim sim-iverilog vcd clean gls

$(SRAM_SIM): $(SRAM_V) gen_sram_model.sh
	@mkdir -p $(dir $@)
	./gen_sram_model.sh $< $@

# The SRAM is a black box for lint: a stub with only the port list.
build/sram_stub.sv: $(SRAM_V)
	@mkdir -p $(dir $@)
	printf '/* verilator lint_off UNUSEDSIGNAL */\n/* verilator lint_off UNUSEDPARAM */\n/* verilator lint_off UNDRIVEN */\n' > $@
	sed -n '/^module/,/);/p' $< >> $@
	sed -n '/^\s*\(input\|output\|parameter\)/p' $< >> $@
	echo endmodule >> $@

# Waived: IMPORTSTAR (Yosys's parser needs the package import at file scope,
# not in the module header) and PINCONNECTEMPTY (intentionally open outputs).
LINT_FLAGS := --lint-only -Wall -Wno-DECLFILENAME -Wno-IMPORTSTAR -Wno-PINCONNECTEMPTY

lint: build/sram_stub.sv
	verilator $(LINT_FLAGS) --top-module top_a $(RTL) build/sram_stub.sv
	verilator $(LINT_FLAGS) -DMINMAX_RD_CAPTURE --top-module top_a $(RTL) build/sram_stub.sv
	verilator $(LINT_FLAGS) --top-module top_b $(RTL) build/sram_stub.sv
	$(MAKE) -s lint-ibex

# ibex itself has many lint warnings (vendored, not ours): show and fail only
# on warnings in this study's files.
lint-ibex: build/sram_stub.sv
	@for t in $(IBEX_TOPS); do \
	  out=$$(verilator $(LINT_FLAGS) -Wno-fatal -Wno-UNUSEDPARAM --top-module $$t $(IBEX_INC) \
	    $(IBEX_RTL) $(RTL_IBEX) build/sram_stub.sv 2>&1 | grep -E '^%(Warning|Error)' | grep -v 'ibex_sv/'); \
	  if [ -n "$$out" ]; then echo "$$out"; exit 1; fi; \
	  echo "lint $$t: clean (ibex's own warnings not shown)"; \
	done

$(BUILD)/Vtb_minmax: $(SIM_RTL) $(TB) $(SRAM_SIM)
	verilator --binary --timing -j 0 -Wno-fatal -Wno-lint -Wno-style \
	  --top-module tb_minmax +define+TOP=$(TOP) $(DEFS) $(SIM_INC) --trace \
	  -Mdir $(BUILD) $(SIM_RTL) $(SRAM_SIM) $(TB)

sim: $(BUILD)/Vtb_minmax
	$(BUILD)/Vtb_minmax

# Note: Verilator ignores $$dumpoff, so this VCD runs past the 4-scan window
# to the end of the test. The power analysis uses the Icarus gate-level VCD
# (make gls), which stops exactly after 4 scans.
vcd: $(BUILD)/Vtb_minmax
	$(BUILD)/Vtb_minmax +op=$(OP) +vcd=$(BUILD)/$(TOP)_$(OP)_loop.vcd

sim-iverilog: $(SIM_RTL) $(TB) $(SRAM_SIM)
	@mkdir -p $(BUILD)
	iverilog -g2012 -DTOP=$(TOP) $(DEFS) -s tb_minmax -o $(BUILD)/tb.vvp $(RTL) $(SRAM_SIM) $(TB)
	vvp -n $(BUILD)/tb.vvp

# ---- Gate-level simulation of a finished ORFS layout ----------------------
#   make gls TOP=top_a VARIANT=a_s1000_n0 OP=max
# Simulates the routed netlists (top 6_final.v plus every hardened block's
# 6_final.v) with zero-delay cell models generated from the Liberty, runs the
# same self-checking testbench, and dumps the loop-mode window with every
# net of the physical design. That VCD drives the power analysis.
# Icarus, not Verilator: the clock reaches the flops through the CTS buffer
# tree, and Icarus's event scheduling handles that exactly.
VARIANT  ?= a_s1000_n0
NICK     := minmax_$(patsubst top_%,%,$(TOP))
RES      := $(FLOW_DIR)/results/sky130hd
GLS      := build/gls/$(VARIANT)
LIB      := $(FLOW_DIR)/platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
GLS_NETS  = $(RES)/$(NICK)/$(VARIANT)/6_final.v \
            $(wildcard $(RES)/$(NICK)_*/$(VARIANT)/6_final.v)

.PHONY: gls
gls: $(SRAM_SIM)
	@mkdir -p $(GLS)
	python3 gen_cell_models.py $(LIB) $(GLS)/cells.v $(GLS_NETS)
	iverilog -g2012 -DTOP=$(TOP) $(filter -DCLK_NS% -DSCAN_TIMEOUT%,$(DEFS)) -s tb_minmax -o $(GLS)/tb.vvp \
	  $(SRC_DIR)/minmax_pkg.sv $(GLS)/cells.v $(GLS_NETS) $(SRAM_SIM) $(TB)
	vvp -n $(GLS)/tb.vvp +op=$(OP) +vcd=$(GLS)/$(OP)_loop.vcd > $(GLS)/$(OP)_sim.log
	@grep -E "^(PASS|FAIL):" $(GLS)/$(OP)_sim.log

clean:
	rm -rf build
