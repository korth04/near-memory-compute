# Project: near-memory compute timing/energy study (OpenROAD / ORFS)

## Goal
Study memory access timing and energy. Memory is fixed far from the CPU, so test
whether moving isolated memory-heavy logic (min/max over an array; possibly a sum,
to be confirmed) physically closer to the memory reduces that logic's energy and
access time. Targets a physically larger system. Graduate-level project, so explain
choices and tradeoffs, and don't just produce files.

## Environment
- Windows host, everything runs in WSL. Keep this repo in the WSL filesystem, not /mnt/c.
- ORFS runs through Docker. From `flow/`:
  `util/docker_shell make DESIGN_CONFIG=./designs/sky130hd/<design>/config.mk`
- Platform: sky130hd. The flow was validated on gcd first.
- The flow can be run stage by stage (make synth / floorplan / place / cts / route);
  inspect results between stages.

## Design plan
- RTL is SystemVerilog, limited to what Yosys accepts. Default frontend is
  `read_verilog -sv`; `SYNTH_HDL_FRONTEND=slang` is an option for broader SV.
  Style: always_ff / always_comb, packed ports (no unpacked array ports),
  explicit signed/unsigned, no initial blocks or # delays in synthesizable code.
- Memory: real OpenRAM sky130 SRAM macros. Start with
  sky130_sram_1kbyte_1rw1r_32x256_8. Instantiate as a blackbox; the behavioral model
  is for simulation only and must NOT be in VERILOG_FILES (Yosys caps inferred
  memory at SYNTH_MEMORY_MAX_BITS, default 4096; this macro is 8192 bits).
- Macro hookup in config.mk: ADDITIONAL_LEFS, ADDITIONAL_LIBS, ADDITIONAL_GDS.
  Manual placement: MACRO_PLACEMENT_TCL.
- Two RTL versions:
  - A: whole thing in one block (compute logic on the CPU side, data travels from SRAM).
  - B: only the necessary compute logic hardened as its own movable macro, placed
    next to the SRAM. Harden it via ORFS (generate_abstract / ABSTRACT_SOURCE), then
    feed its LEF/Liberty to the top level via ADDITIONAL_LEFS / ADDITIONAL_LIBS.
    B is used to test distance impact on energy/time.
- No CPU for now. Use a CPU-side stand-in (a block issuing reads over wires of
  controllable length). A small ORFS core (riscv32i, ibex) may come later.
- Planned extension: after min/max, move FFT logic components closer to the cache.

## Methodology notes
- Register inputs/outputs of combinational blocks so internal paths are timed.
- Estimate parasitics after placement or global route (estimate_parasitics) so wire
  length shows up in timing and power.
- Power: report_power uses Liberty power plus switching activity. Default activity is
  a guess; use SAIF/VCD from simulation of the real access pattern.
- Compare setup and hold slack, and power, between A and B and across B placements.
- Watch for clock insertion delay mismatch between macros with post-CTS Liberty and
  ideal clocks pre-CTS (needs min/max_clock_tree_path in the Liberty).

## Conventions
- Design sources: flow/designs/src/<name>/
- Design config: flow/designs/sky130hd/<name>/config.mk and constraint.sdc
- Don't modify platform files under flow/platforms/ without asking.
- Lint (Verilator) and simulate before running the ORFS flow.
- Only report results you actually got from reports/logs. Say so if a step wasn't run.

## Verified (2026-10-18)
- Prebuilt macros in flow/platforms/sky130ram (lef/lib/gds/v): sky130_sram_1rw1r_{44x64,80x64,64x256,128x256}_8
  (WORDSIZExWORDS, 1 RW + 1 R port). sky130_sram_1kbyte_1rw1r_32x256_8 exists only as an
  OpenRAM config (.py), not built. 64x256: 1040.76 x 403.035 um.
- No ORFS design uses sky130_sram. Macro templates: sky130hd/microwatt (ADDITIONAL_*),
  gf180/uart-blocks and asap7/riscv32i (BLOCKS hierarchical hardening).
- SRAM power pins are vdd/gnd on met3. Default sky130hd pdn.tcl macro grid connects met4-met5 only,
  so a custom PDN_TCL (met3-met4 connect + global_connect vdd/gnd) is needed.
- SRAM Liberty: no min/max_clock_tree_path; internal_power is scalar (fixed energy per access).
- In WSL, docker isn't on PATH (Docker Desktop WSL integration is off), and openroad/yosys/verilator/iverilog
  aren't installed natively.

- util/docker_shell runs inside the image's own /OpenROAD-flow-scripts/flow, with this repo's flow/ mounted at
  /work (WORK_HOME=/work, so logs/results land here). `./designs/...` means the image's copy; new designs
  must be addressed as DESIGN_CONFIG=/work/designs/sky130hd/<design>/config.mk. docker_shell also re-splits
  arguments, so pass complex commands as a script file.
- ORFS image has openroad, yosys, klayout but no verilator/iverilog; those are installed natively in WSL
  (Verilator 5.032, Icarus 12).
- Yosys's read_verilog -sv rejects `module m import pkg::*; (`; use a file-scope `import pkg::*;`.

## minmax design (flow/designs/src/minmax)
- minmax_pkg (AW=8, WW=64, DW=32, LANES=2), max_engine, cpu_stub, cpu_side_a (A's CPU-side block), top_a, top_b.
- Engine op: unsigned 32-bit max, 2 lanes per 64-bit word, 1 word/cycle; full 256-word scan = 263 cycles host-to-host.
- Hardened modules take no parameters (sizes come from the package) so Yosys doesn't rename them $paramod.
- tb/: `make lint`, `make sim TOP=top_a|top_b`, `make sim-iverilog`, `make vcd` (VCD of loop-mode window only).
  Sim uses a patched copy of the OpenRAM model (gen_sram_model.sh) that removes the posedge `dout = 'x` race.

## minmax_a ORFS config (flow/designs/sky130hd/minmax_a, minmax_common)
- Policy: ORFS/platform defaults everywhere except what's required. Required and set:
  block CORE_UTILIZATION; top DIE_AREA + MACRO_PLACEMENT_TCL (the experiment: MINMAX_SEPARATION, default
  1000 um); SDC (20 ns clock); PDN_TCL for block and top; top PWR/GND_NETS_VOLTAGES empty.
- Why custom PDN: default top grid doesn't connect the SRAM's vdd/gnd pins, and a default-grid block exports
  met5 pins the top can't reach. block_pdn.tcl = platform minus met5; top_pdn.tcl = platform + vdd/gnd
  global connects + SRAM straps over single-net pad columns (pdngen -offset is the strap centre).
- OpenRAM LEF defect: in pad columns x=163.77 and 876.35, 130 vdd pads overlap gnd pads on met3, so
  check_power_grid / IR drop always fail on u_sram. Hence IR drop is skipped at the top only.
- SRAM Liberty buses are [0:63] (bit_from 0) but its Verilog model is [63:0], so in the physical netlist
  every SRAM bus is bit-reversed relative to the RTL. Functionally harmless (writes and reads reverse alike).
- A failed ORFS step still leaves its .log, so make won't rerun it; delete the log first.
- Block hardened abstract (.lib) has min/max_clock_tree_path but no internal_power: block power must be
  taken from the block's own run and added to the top-level report by hand.

## minmax_b and power method
- minmax_b: BLOCKS = cpu_stub max_engine; same die/SRAM/CPU location as A; engine MINMAX_ENGINE_GAP (default
  20 um) above the SRAM. Block configs identical in style to A's.
- OpenSTA can't take simulation activity at our top level: activity spreads along the timing graph from ports
  and register outputs; black-box macro outputs (SRAM, hardened-block abstracts without functions) are never
  reached, so every top-level signal net gets activity 0 and pin annotations there are ignored. read_vcd
  works inside blocks (from the block's ports): use minmax_common/power.tcl per block.
- Top level: minmax_common/net_power_data.tcl (net C from SPEF, cell internal power at activity 1, tagged with
  the RTL signal via the hardened-block pin) + vcd_power.py (scales by VCD toggle rates; clock tree and
  leakage from 6_finish.rpt). Run net_power_data via `make ... RUN_SCRIPT=... run`.
- OpenROAD quirks found: get_ports -filter "direction == ..." on the VDD port segfaults (skip supply nets);
  report_power output isn't captured by with_output_to_variable (use `> file`).
- SRAM power in its Liberty is a fixed energy per clock edge (9.14 mW at 50 MHz in both A and B, idle or not).

## Open items (verify, then update this file)
- Clock period: not chosen yet (see methodology discussion).
