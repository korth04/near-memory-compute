# RTL lint and simulation for the FFT design (native WSL tools, not Docker).
#
#   make lint TOP=fft_top_f0          Verilator lint (synthesizable RTL only)
#   make sim TOP=fft_top_f2           Verilator simulation (also fft_top_f3)
#   make sim-iverilog TOP=fft_top_f0  Icarus simulation
#   make vcd TOP=fft_top_f2           Icarus simulation + VCD of the loop window
#   make io-log TOP=fft_top_f3        Icarus simulation + I/O log (for check_fft.py)
#   make all-tops                     lint + both simulators, every top
#   make sim TOP=fft_top_f0st [RDST=1]  F0 with write (and read) stations
#   make sim TOP=fft_top_f3st         F3 with a command station
#   make rom                          regenerate ../fft_cos_rom.sv
#   make gls TOP=fft_top_f3 VARIANT=f3_s1000_g20   gate-level sim of a layout
#
# TOP: fft_top_f0 (all FFT logic on the CPU side), fft_top_f2 (add/sub
# half next to the SRAM, multiplier on the CPU side) or fft_top_f3 (whole
# engine next to the SRAM). Same RTL underneath,
# so every top must give identical results and cycle counts.
#
# The SRAM simulation model is generated with minmax's gen_sram_model.sh.

FLOW_DIR := $(abspath ../../../..)
SRC_DIR  := $(abspath ..)
MINMAX_TB := $(abspath ../../minmax/tb)
TOP      ?= fft_top_f0
TOPS     := fft_top_f0 fft_top_f2 fft_top_f3
# fft_top_f0st (F0 with pipeline stations); RDST=1 adds the read station.
RDST     ?= 0
ifeq ($(RDST),1)
DEFS     := -DFFT_RD_STATION
BUILD    := build/$(TOP)_rdst
else
DEFS     :=
BUILD    := build/$(TOP)
endif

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
       $(SRC_DIR)/fft_top_f3.sv \
       $(SRC_DIR)/fft_wr_station.sv \
       $(SRC_DIR)/fft_rd_station.sv \
       $(SRC_DIR)/fft_rq_station.sv \
       $(SRC_DIR)/fft_top_f0st.sv \
       $(SRC_DIR)/fft_cmd_station.sv \
       $(SRC_DIR)/fft_top_f3st.sv

TB := tb_fft.sv

.PHONY: lint sim sim-iverilog vcd io-log all-tops rom clean gls $(BUILD)/tb.vvp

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
	verilator $(LINT_FLAGS) $(DEFS) --top-module $(TOP) $(RTL) $(BUILD)/sram_stub.sv

$(BUILD)/verilator/Vtb_fft: $(RTL) $(TB) $(SRAM_SIM)
	verilator --binary --timing -j 0 -Wno-fatal -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
	  --top-module tb_fft $(DEFS) +define+TOP=$(TOP) --trace -Mdir $(BUILD)/verilator $(RTL) $(SRAM_SIM) $(TB)

sim: $(BUILD)/verilator/Vtb_fft
	$(BUILD)/verilator/Vtb_fft

$(BUILD)/tb.vvp: $(RTL) $(TB) $(SRAM_SIM)
	@mkdir -p $(BUILD)
	iverilog -g2012 -DTOP=$(TOP) $(DEFS) -s tb_fft -o $@ $(RTL) $(SRAM_SIM) $(TB)

sim-iverilog: $(BUILD)/tb.vvp
	vvp -n $<

# Icarus honors $$dumpoff, so the VCD is exactly the 4-FFT window.
vcd: $(BUILD)/tb.vvp
	vvp -n $< +vcd=$(BUILD)/$(TOP)_loop.vcd

# RTL I/O log for the independent Python check (check_fft.py)
io-log: $(BUILD)/tb.vvp
	vvp -n $< +io_log=$(BUILD)/io.log | grep -E "^(PASS|FAIL):"

all-tops:
	for t in $(TOPS); do \
	  $(MAKE) --no-print-directory lint TOP=$$t && \
	  $(MAKE) --no-print-directory sim TOP=$$t && \
	  $(MAKE) --no-print-directory sim-iverilog TOP=$$t || exit 1; \
	done

# ---- Gate-level simulation of a finished ORFS layout ----------------------
#   make gls TOP=fft_top_f3 VARIANT=f3_s1000_g20
# Same as minmax's make gls: the routed netlists (top 6_final.v plus every
# hardened block's 6_final.v) with zero-delay cell models generated from the
# Liberty (minmax's gen_cell_models.py), the same self-checking testbench,
# and a VCD of the loop-mode window (4 FFTs) with every net of the physical
# design. That VCD drives the power analysis. Icarus, not Verilator: the
# clock reaches the flops through the CTS buffer tree, and Icarus's event
# scheduling handles that exactly.
VARIANT  ?= f3_s1000_g20
NICK     := $(patsubst fft_top_%,fft_%,$(TOP))
RES      := $(FLOW_DIR)/results/sky130hd
GLS      := build/gls/$(VARIANT)
LIB      := $(FLOW_DIR)/platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
GLS_NETS  = $(RES)/$(NICK)/$(VARIANT)/6_final.v \
            $(wildcard $(RES)/$(NICK)_*/$(VARIANT)/6_final.v)

gls: $(SRAM_SIM)
	@mkdir -p $(GLS)
	python3 $(MINMAX_TB)/gen_cell_models.py $(LIB) $(GLS)/cells.v $(GLS_NETS)
	iverilog -g2012 -DTOP=$(TOP) -s tb_fft -o $(GLS)/tb.vvp \
	  $(SRC_DIR)/fft_pkg.sv $(GLS)/cells.v $(GLS_NETS) $(SRAM_SIM) $(TB)
	vvp -n $(GLS)/tb.vvp +vcd=$(GLS)/loop.vcd +io_log=$(GLS)/io.log > $(GLS)/sim.log
	@grep -E "^(PASS|FAIL):" $(GLS)/sim.log

rom:
	python3 $(SRC_DIR)/gen_cos_rom.py 256 > $(SRC_DIR)/fft_cos_rom.sv

clean:
	rm -rf $(BUILD)
