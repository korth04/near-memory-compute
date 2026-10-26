# RTL lint and simulation for the minmax designs (native WSL tools, not Docker).
#
#   make lint                 Verilator lint of both tops (synthesizable RTL only)
#   make sim TOP=top_a        Verilator simulation (CAP=1: A with the read capture)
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

TB := tb_minmax.sv

.PHONY: lint sim sim-iverilog vcd clean gls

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

$(BUILD)/Vtb_minmax: $(RTL) $(TB) $(SRAM_SIM)
	verilator --binary --timing -j 0 -Wno-fatal -Wno-lint -Wno-style \
	  --top-module tb_minmax +define+TOP=$(TOP) $(DEFS) --trace \
	  -Mdir $(BUILD) $(RTL) $(SRAM_SIM) $(TB)

sim: $(BUILD)/Vtb_minmax
	$(BUILD)/Vtb_minmax

# Note: Verilator ignores $$dumpoff, so this VCD runs past the 4-scan window
# to the end of the test. The power analysis uses the Icarus gate-level VCD
# (make gls), which stops exactly after 4 scans.
vcd: $(BUILD)/Vtb_minmax
	$(BUILD)/Vtb_minmax +op=$(OP) +vcd=$(BUILD)/$(TOP)_$(OP)_loop.vcd

sim-iverilog: $(RTL) $(TB) $(SRAM_SIM)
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
NICK     := $(if $(filter top_a,$(TOP)),minmax_a,minmax_b)
RES      := $(FLOW_DIR)/results/sky130hd
GLS      := build/gls/$(VARIANT)
LIB      := $(FLOW_DIR)/platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
GLS_NETS  = $(RES)/$(NICK)/$(VARIANT)/6_final.v \
            $(wildcard $(RES)/$(NICK)_*/$(VARIANT)/6_final.v)

.PHONY: gls
gls: $(SRAM_SIM)
	@mkdir -p $(GLS)
	python3 gen_cell_models.py $(LIB) $(GLS)/cells.v $(GLS_NETS)
	iverilog -g2012 -DTOP=$(TOP) -s tb_minmax -o $(GLS)/tb.vvp \
	  $(SRC_DIR)/minmax_pkg.sv $(GLS)/cells.v $(GLS_NETS) $(SRAM_SIM) $(TB)
	vvp -n $(GLS)/tb.vvp +op=$(OP) +vcd=$(GLS)/$(OP)_loop.vcd > $(GLS)/$(OP)_sim.log
	@grep -E "^(PASS|FAIL):" $(GLS)/$(OP)_sim.log

clean:
	rm -rf build
