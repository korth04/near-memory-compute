# RTL lint and simulation for the FFT design (native WSL tools, not Docker).
#
#   make lint TOP=fft_top_f0          Verilator lint (synthesizable RTL only)
#   make sim TOP=fft_top_f2           Verilator simulation (also fft_top_f3)
#   make sim-iverilog TOP=fft_top_f0  Icarus simulation
#   make vcd TOP=fft_top_f2           Icarus simulation + VCD of the loop window
#   make all-tops                     lint + both simulators, every top
#   make rom                          regenerate ../fft_cos_rom.sv
#
# TOP: fft_top_f0 (all FFT logic on the CPU side), fft_top_f2 (add/sub
# half next to the SRAM, multiplier on the CPU side) or fft_top_f3 (whole
# engine next to the SRAM). Same RTL underneath,
# so every top must give identical results and cycle counts.
#
# The SRAM simulation model is generated with minmax's gen_sram_model.sh.
# Gate-level simulation (make gls) comes with the ORFS configs.

FLOW_DIR := $(abspath ../../../..)
SRC_DIR  := $(abspath ..)
MINMAX_TB := $(abspath ../../minmax/tb)
TOP      ?= fft_top_f0
TOPS     := fft_top_f0 fft_top_f2 fft_top_f3
BUILD    := build/$(TOP)

SRAM     := sky130_sram_1rw1r_64x256_8
SRAM_V   := $(FLOW_DIR)/platforms/sky130ram/$(SRAM)/$(SRAM).v
SRAM_SIM := $(BUILD)/$(SRAM)_sim.v

RTL := $(SRC_DIR)/fft_pkg.sv \
       $(SRC_DIR)/fft_cos_rom.sv \
       $(SRC_DIR)/fft_twiddle.sv \
       $(SRC_DIR)/fft_csa.sv \
       $(SRC_DIR)/fft_bfly_mul.sv \
       $(SRC_DIR)/fft_core.sv \
       $(SRC_DIR)/fft_engine.sv \
       $(SRC_DIR)/fft_port0_mux.sv \
       $(SRC_DIR)/fft_cpu_stub.sv \
       $(SRC_DIR)/fft_p0_station.sv \
       $(SRC_DIR)/fft_cpu_side_f0.sv \
       $(SRC_DIR)/fft_top_f0.sv \
       $(SRC_DIR)/fft_near_f2.sv \
       $(SRC_DIR)/fft_cpu_side_f2.sv \
       $(SRC_DIR)/fft_top_f2.sv \
       $(SRC_DIR)/fft_near_f3.sv \
       $(SRC_DIR)/fft_top_f3.sv

TB := tb_fft.sv

.PHONY: lint sim sim-iverilog vcd all-tops rom clean $(BUILD)/tb.vvp

$(SRAM_SIM): $(SRAM_V) $(MINMAX_TB)/gen_sram_model.sh
	@mkdir -p $(dir $@)
	$(MINMAX_TB)/gen_sram_model.sh $< $@

# The SRAM is a black box for lint: a stub with only the port list.
$(BUILD)/sram_stub.sv: $(SRAM_V)
	@mkdir -p $(dir $@)
	printf '/* verilator lint_off UNUSEDSIGNAL */\n/* verilator lint_off UNUSEDPARAM */\n/* verilator lint_off UNDRIVEN */\n' > $@
	sed -n '/^module/,/);/p' $< >> $@
	sed -n '/^\s*\(input\|output\|parameter\)/p' $< >> $@
	echo endmodule >> $@

# Waived as in minmax: IMPORTSTAR (Yosys needs the file-scope import) and
# PINCONNECTEMPTY (intentionally open outputs). SYNTHESIS: lint sees what
# Yosys sees (no simulation-only checks).
LINT_FLAGS := --lint-only -Wall -DSYNTHESIS -Wno-DECLFILENAME -Wno-IMPORTSTAR -Wno-PINCONNECTEMPTY

lint: $(BUILD)/sram_stub.sv
	verilator $(LINT_FLAGS) --top-module $(TOP) $(RTL) $(BUILD)/sram_stub.sv

$(BUILD)/verilator/Vtb_fft: $(RTL) $(TB) $(SRAM_SIM)
	verilator --binary --timing -j 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	  --top-module tb_fft +define+TOP=$(TOP) --trace -Mdir $(BUILD)/verilator $(RTL) $(SRAM_SIM) $(TB)

sim: $(BUILD)/verilator/Vtb_fft
	$(BUILD)/verilator/Vtb_fft

$(BUILD)/tb.vvp: $(RTL) $(TB) $(SRAM_SIM)
	@mkdir -p $(BUILD)
	iverilog -g2012 -DTOP=$(TOP) -s tb_fft -o $@ $(RTL) $(SRAM_SIM) $(TB)

sim-iverilog: $(BUILD)/tb.vvp
	vvp -n $<

# Icarus honors $$dumpoff, so the VCD is exactly the 4-FFT window.
vcd: $(BUILD)/tb.vvp
	vvp -n $< +vcd=$(BUILD)/$(TOP)_loop.vcd

all-tops:
	for t in $(TOPS); do \
	  $(MAKE) --no-print-directory lint TOP=$$t && \
	  $(MAKE) --no-print-directory sim TOP=$$t && \
	  $(MAKE) --no-print-directory sim-iverilog TOP=$$t || exit 1; \
	done

rom:
	python3 $(SRC_DIR)/gen_cos_rom.py 256 > $(SRC_DIR)/fft_cos_rom.sv

clean:
	rm -rf $(BUILD)
