# RTL lint and simulation for the Stockham FFT (native WSL tools, not Docker).
# Same targets as src/fft/tb/Makefile:
#
#   make lint TOP=fsk_top_f0          Verilator lint (synthesizable RTL only)
#   make sim TOP=fsk_top_f2           Verilator simulation (also fsk_top_f3)
#   make sim-iverilog TOP=fsk_top_f0  Icarus simulation
#   make vcd TOP=fsk_top_f2           Icarus simulation + VCD of the loop window
#   make io-log TOP=fsk_top_f3        Icarus simulation + I/O log (for check_fsk.py)
#   make all-tops                     lint + both simulators, every top
#   make gls TOP=fsk_top_f3 VARIANT=f3_s1000_g20   gate-level sim of a layout
#
# TOP: fsk_top_f0 (all FFT logic on the CPU side), fsk_top_f2 (add/sub half
# next to the SRAM, multipliers on the CPU side) or fsk_top_f3 (whole engine
# next to the SRAM). Same RTL underneath, so every top must give identical
# results and cycle counts.
#
# The arithmetic modules are generated from src/fft (../gen_arith.sh); the
# SRAM simulation model is generated with minmax's gen_sram_model.sh.

FLOW_DIR := $(abspath ../../../..)
SRC_DIR  := $(abspath ..)
FFT_DIR  := $(abspath ../../fft)
MINMAX_TB := $(abspath ../../minmax/tb)
TOP      ?= fsk_top_f0
TOPS     := fsk_top_f0 fsk_top_f2 fsk_top_f3
IBEX_TOPS := fsk_top_i0 fsk_top_i2 fsk_top_i3
IS_IBEX  := $(filter $(TOP),$(IBEX_TOPS))
BUILD    := build/$(TOP)

SRAM     := sky130_sram_1rw1r_128x256_8
SRAM_V   := $(FLOW_DIR)/platforms/sky130ram/$(SRAM)/$(SRAM).v
SRAM_SIM := $(BUILD)/$(SRAM)_sim.v

PKGS := $(SRC_DIR)/fsk_pkg.sv
RTL := $(PKGS) \
       $(SRC_DIR)/fsk_cos_rom.sv \
       $(SRC_DIR)/fsk_twiddle.sv \
       $(FFT_DIR)/fft_csa.sv \
       $(SRC_DIR)/fsk_bfly_mul.sv \
       $(SRC_DIR)/fsk_mul2.sv \
       $(SRC_DIR)/fsk_core.sv \
       $(SRC_DIR)/fsk_engine.sv \
       $(SRC_DIR)/fsk_port0_mux.sv \
       $(SRC_DIR)/fsk_cpu_stub.sv \
       $(SRC_DIR)/fsk_p0_station.sv \
       $(SRC_DIR)/fsk_cpu_side_f0.sv \
       $(SRC_DIR)/fsk_top_f0.sv \
       $(SRC_DIR)/fsk_near_f2.sv \
       $(SRC_DIR)/fsk_cpu_side_f2.sv \
       $(SRC_DIR)/fsk_top_f2.sv \
       $(SRC_DIR)/fsk_near_f3.sv \
       $(SRC_DIR)/fsk_top_f3.sv

# ibex versions: 10 ns clock, the ibex sources (vendored, many lint warnings of
# their own: lint-ibex shows only warnings in this study's files), the ROM and
# the ibex block and tops.
IBEX_DIR := $(FLOW_DIR)/designs/src/ibex_sv
IBEX_RTL := $(IBEX_DIR)/ibex_pkg.sv \
            $(filter-out $(IBEX_DIR)/ibex_pkg.sv,$(sort $(wildcard $(IBEX_DIR)/*.sv))) \
            $(IBEX_DIR)/syn/rtl/prim_clock_gating.v
IBEX_INC := -I$(IBEX_DIR)/vendor/lowrisc_ip/prim/rtl
RTL_IBEX := $(SRC_DIR)/fsk_rom.sv \
            $(SRC_DIR)/fsk_cpu_ibex.sv \
            $(SRC_DIR)/fsk_cpu_side_i0.sv \
            $(SRC_DIR)/fsk_top_i0.sv \
            $(SRC_DIR)/fsk_cpu_side_i2.sv \
            $(SRC_DIR)/fsk_top_i2.sv \
            $(SRC_DIR)/fsk_top_i3.sv
DEFS := $(if $(IS_IBEX),-DCLK_NS=10.0)
# fsk_pkg first (file-scope imports), then ibex, then everything else
SIM_RTL := $(if $(IS_IBEX),$(IBEX_RTL) $(RTL) $(RTL_IBEX),$(RTL))
SIM_INC := $(if $(IS_IBEX),$(IBEX_INC))

TB := tb_fsk.sv

.PHONY: lint sim sim-iverilog vcd io-log all-tops clean gls $(BUILD)/tb.vvp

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
ifeq ($(IS_IBEX),)
	verilator $(LINT_FLAGS) --top-module $(TOP) $(RTL) $(BUILD)/sram_stub.sv
else
	@out=$$(verilator $(LINT_FLAGS) -Wno-fatal -Wno-UNUSEDPARAM --top-module $(TOP) $(IBEX_INC) \
	  $(SIM_RTL) $(BUILD)/sram_stub.sv 2>&1 | grep -E '^%(Warning|Error)' | grep -v 'ibex_sv/'); \
	if [ -n "$$out" ]; then echo "$$out"; exit 1; fi; echo "lint $(TOP): clean (ibex's own warnings not shown)"
endif

$(BUILD)/verilator/Vtb_fsk: $(SIM_RTL) $(RTL_IBEX) $(TB) $(SRAM_SIM)
	verilator --binary --timing -j 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	  --top-module tb_fsk +define+TOP=$(TOP) $(DEFS) $(SIM_INC) --trace -Mdir $(BUILD)/verilator $(SIM_RTL) $(SRAM_SIM) $(TB)

sim: $(BUILD)/verilator/Vtb_fsk
	$(BUILD)/verilator/Vtb_fsk

$(BUILD)/tb.vvp: $(RTL) $(TB) $(SRAM_SIM)
	@mkdir -p $(BUILD)
	iverilog -g2012 -DTOP=$(TOP) -s tb_fsk -o $@ $(RTL) $(SRAM_SIM) $(TB)

sim-iverilog: $(BUILD)/tb.vvp
	vvp -n $<

# Icarus honors $$dumpoff, so the VCD is exactly the 4-FFT window.
vcd: $(BUILD)/tb.vvp
	vvp -n $< +vcd=$(BUILD)/$(TOP)_loop.vcd

# RTL I/O log for the independent Python check (check_fsk.py)
io-log: $(BUILD)/tb.vvp
	vvp -n $< +io_log=$(BUILD)/io.log | grep -E "^(PASS|FAIL):"

all-tops:
	for t in $(TOPS); do \
	  $(MAKE) --no-print-directory lint TOP=$$t && \
	  $(MAKE) --no-print-directory sim TOP=$$t && \
	  $(MAKE) --no-print-directory sim-iverilog TOP=$$t || exit 1; \
	done

# ---- Gate-level simulation of a finished ORFS layout ----------------------
#   make gls TOP=fsk_top_f3 VARIANT=f3_s1000_g20
# Same as minmax's make gls: the routed netlists (top 6_final.v plus every
# hardened block's 6_final.v) with zero-delay cell models generated from the
# Liberty (minmax's gen_cell_models.py), the same self-checking testbench,
# and a VCD of the loop-mode window (4 FFTs) with every net of the physical
# design. That VCD drives the power analysis. Icarus, not Verilator: the
# clock reaches the flops through the CTS buffer tree, and Icarus's event
# scheduling handles that exactly.
VARIANT  ?= f3_s1000_g20
NICK     := $(patsubst fsk_top_%,fsk_%,$(TOP))
RES      := $(FLOW_DIR)/results/sky130hd
GLS      := build/gls/$(VARIANT)
LIB      := $(FLOW_DIR)/platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
GLS_NETS  = $(RES)/$(NICK)/$(VARIANT)/6_final.v \
            $(wildcard $(RES)/$(NICK)_*/$(VARIANT)/6_final.v)

gls: $(SRAM_SIM)
	@mkdir -p $(GLS)
	python3 $(MINMAX_TB)/gen_cell_models.py $(LIB) $(GLS)/cells.v $(GLS_NETS)
	iverilog -g2012 -DTOP=$(TOP) $(DEFS) -s tb_fsk -o $(GLS)/tb.vvp \
	  $(PKGS) $(GLS)/cells.v $(GLS_NETS) $(SRAM_SIM) $(TB)
	vvp -n $(GLS)/tb.vvp +vcd=$(GLS)/loop.vcd +io_log=$(GLS)/io.log > $(GLS)/sim.log
	@grep -E "^(PASS|FAIL):" $(GLS)/sim.log

clean:
	rm -rf $(BUILD)
