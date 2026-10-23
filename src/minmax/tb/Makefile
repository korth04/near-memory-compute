# RTL lint and simulation for the minmax designs (native WSL tools, not Docker).
#
#   make lint                 Verilator lint of both tops (synthesizable RTL only)
#   make sim TOP=top_a        Verilator simulation
#   make sim-iverilog TOP=top_b
#   make vcd TOP=top_a OP=sum simulation + VCD of the loop-mode window (OP=max|sum)
#
# Needs: verilator (5.x), iverilog (optional)

TOP      ?= top_a
OP       ?= max
FLOW_DIR := $(abspath ../../../..)
SRC_DIR  := $(abspath ..)
BUILD    := build/$(TOP)

SRAM     := sky130_sram_1rw1r_64x256_8
SRAM_V   := $(FLOW_DIR)/platforms/sky130ram/$(SRAM)/$(SRAM).v
SRAM_SIM := build/$(SRAM)_sim.v

RTL := $(SRC_DIR)/minmax_pkg.sv \
       $(SRC_DIR)/reduce_engine.sv \
       $(SRC_DIR)/cpu_stub.sv \
       $(SRC_DIR)/cpu_side_a.sv \
       $(SRC_DIR)/top_a.sv \
       $(SRC_DIR)/top_b.sv

TB := tb_minmax.sv

.PHONY: lint sim sim-iverilog vcd clean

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
	verilator $(LINT_FLAGS) --top-module top_b $(RTL) build/sram_stub.sv

$(BUILD)/Vtb_minmax: $(RTL) $(TB) $(SRAM_SIM)
	verilator --binary --timing -j 0 -Wno-fatal -Wno-lint -Wno-style \
	  --top-module tb_minmax +define+TOP=$(TOP) --trace \
	  -Mdir $(BUILD) $(RTL) $(SRAM_SIM) $(TB)

sim: $(BUILD)/Vtb_minmax
	$(BUILD)/Vtb_minmax

vcd: $(BUILD)/Vtb_minmax
	$(BUILD)/Vtb_minmax +op=$(OP) +vcd=$(BUILD)/$(TOP)_$(OP)_loop.vcd

sim-iverilog: $(RTL) $(TB) $(SRAM_SIM)
	@mkdir -p $(BUILD)
	iverilog -g2012 -DTOP=$(TOP) -s tb_minmax -o $(BUILD)/tb.vvp $(RTL) $(SRAM_SIM) $(TB)
	vvp -n $(BUILD)/tb.vvp

clean:
	rm -rf build
