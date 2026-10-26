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
  `util/docker_shell make DESIGN_CONFIG=/work/nmc-study/sky130hd/<design>/config.mk`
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

## Repository layout (2026-10-23)
- This study is its own git repo at flow/nmc-study inside the ORFS clone (GitHub: korth04/near-memory-compute, private, remote origin; the older korth04/nmc-study is kept as remote old-origin, last updated 2026-10-26 before the move).
  It must stay under flow/ because docker_shell mounts only flow/ (as /work). Layout mirrors flow/designs/
  (src/, sky130hd/) at the same depth, so the configs' relative paths (../../src, ../../../..) are unchanged.
- The ORFS clone's .git/info/exclude hides nmc-study/ from the ORFS repo. The ORFS clone stays at upstream
  commit ef421749a on its local branch nmc-study (history of the study before the move, never pushed).
- Tools come from the Docker image openroad/orfs:latest,
  sha256:8fd11bc91927b652dcf726703df86bf8c40220906cbac1346eed7c2e991df967 (built 2026-10-08).
- Not in git (regenerable): flow/results (~3 GB), flow/reports, flow/logs, flow/objects, tb/build.
  Final metrics, CSVs and figures are committed in results/ (small; see results/README.md).

## Conventions
- Design sources: flow/nmc-study/src/<name>/
- Design config: flow/nmc-study/sky130hd/<name>/config.mk and constraint.sdc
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
- In WSL, docker is on PATH (/usr/bin/docker, checked 2026-10-23); openroad/yosys aren't installed natively
  (they run in the image).

- util/docker_shell runs inside the image's own /OpenROAD-flow-scripts/flow, with this repo's flow/ mounted at
  /work (WORK_HOME=/work, so logs/results land here). `./designs/...` means the image's copy; new designs
  must be addressed as DESIGN_CONFIG=/work/nmc-study/sky130hd/<design>/config.mk. docker_shell also re-splits
  arguments, so pass complex commands as a script file.
- ORFS image has openroad, yosys, klayout but no verilator/iverilog; those are installed natively in WSL
  (Verilator 5.032, Icarus 12).
- Yosys's read_verilog -sv rejects `module m import pkg::*; (`; use a file-scope `import pkg::*;`.

## minmax design (flow/nmc-study/src/minmax)
- minmax_pkg (AW=8, WW=64, DW=32, LANES=2, RW=41, XW=3), reduce_engine, cpu_stub, cpu_side_a (A's CPU-side
  block), rd_capture, top_a, top_b.
- Engine (reduce_engine, was max_engine until 2026-10-23): op = OP_MAX (unsigned 32-bit max) or OP_SUM (unsigned
  sum, 41-bit result so 512 x (2^32-1) never overflows). 2 lanes per 64-bit word, 1 word/cycle. Command inputs
  (start/op/base/len) are registered at the block boundary (added 2026-10-25: B at 2000 um failed timing with
  arithmetic on len_words straight off a 2 mm wire; same engine in A, so both pay +1 cycle). Two compute stages
  (s1_q, acc_q). Static input rd_extra (tied off at the top) = extra read-latency cycles from stations; the capture
  enable is a valid bit delayed by that many cycles. Full scan: 265 cycles host-to-host, 263 per scan in loop mode.
- rd_capture (version A only, `MINMAX_STATIONS=1`): 64-bit register at the SRAM read port, rd_extra = 1, selected by
  `MINMAX_RD_CAPTURE` (VERILOG_DEFINES), placed by minmax_a/macros.tcl where B's engine sits.
- host_op selects the op per scan (latched with base/len). result/host_result are RW bits.
- Hardened modules take no parameters (sizes come from the package) so Yosys doesn't rename them $paramod.
- tb/: `make lint`, `make sim TOP=top_a|top_b [CAP=1]`, `make sim-iverilog`, `make vcd`, `make gls TOP=.. VARIANT=..
  OP=max|sum` (gate-level sim of a finished layout). 37 checks, both ops, incl. the 41-bit all-ones sum. Sim clock
  4 ns. Loop-mode VCD window = exactly 4 steady-state scans (starts at a warm-up scan's done, $dumpoff 1 ps after
  the 4th following done). Verilator ignores $dumpoff (its VCD runs on); Icarus honors it, so power uses Icarus GLS.
  SRAM sim model patched by gen_sram_model.sh (removes posedge `dout = 'x` race; read DELAY 0.4 ns = Liberty).
- Gate-level sim: gen_cell_models.py writes zero-delay models of the used sky130hd cells from the Liberty
  (function, ff, latch groups; the platform ships no cell .v). The routed netlists of every layout pass all checks.

## ORFS config (flow/nmc-study/sky130hd/minmax_a, minmax_b, minmax_common)
- Policy: ORFS/platform defaults everywhere except what's required. Required and set: block CORE_UTILIZATION and
  MAX_ROUTING_LAYER = met4; top DIE_AREA + MACRO_PLACEMENT_TCL (the experiment); SDC; PDN_TCL for block and top;
  top PWR/GND_NETS_VOLTAGES empty; A's MINMAX_STATIONS.
- Block MAX_ROUTING_LAYER = met4 (2026-10-25): at 4 ns the router put one route on met5 inside a block, the abstract
  then obstructs met5 over the whole block and the top PDN fails (PDN-0006). Same as gf180 uart-blocks.
- Why custom PDN: default top grid doesn't connect the SRAM's vdd/gnd pins, and a default-grid block exports
  met5 pins the top can't reach. block_pdn.tcl = platform minus met5; top_pdn.tcl = platform + vdd/gnd
  global connects + SRAM straps over single-net pad columns (pdngen -offset is the strap centre).
- OpenRAM LEF defect: in pad columns x=163.77 and 876.35, 130 vdd pads overlap gnd pads on met3, so
  check_power_grid / IR drop always fail on u_sram. Hence IR drop is skipped at the top only.
- SRAM Liberty buses are [0:63] (bit_from 0) but its Verilog model is [63:0], so in the physical netlist
  every SRAM bus is bit-reversed relative to the RTL. Functionally harmless (writes and reads reverse alike).
- SRAM dout pins have max_capacitance 27.6 fF (~180 um of wire), so repair_design always buffers each read bit
  near the SRAM.
- A failed ORFS step still leaves its .log, so make won't rerun it; delete the log first.
- Block abstract (.lib) has min/max_clock_tree_path but no internal_power: block power comes from the block's
  own netlist with the GLS VCD (power.tcl).
- Block pins are placed by ORFS when the block is hardened alone, so they land on all four sides (e.g. A's
  sram_dout1: 27 S, 33 W, 4 N). wire_audit.py: this adds a near-constant ~10.5 mm to the read bus in every layout
  (A and B alike); routing detour itself is only 2-6%. Constraining pins to the SRAM-facing edge is an open choice.

## Run and analysis pipeline (2026-10-25)
- Flow: `util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/run_variant.sh <a|b> <sep> [gap] [stations]`
  (from flow/). FLOW_VARIANT = a_s<sep>_n<st> / b_s<sep>_g<gap>_n<st>; blocks are re-hardened per variant
  (deterministic: identical block power in every B layout).
- Analysis: `nmc-study/sky130hd/minmax_common/analyze_variant.sh <a|b> <variant>` = make gls (both ops, must pass)
  -> post.sh in Docker (net_power_data.tcl, timing.tcl, layout_image.tcl, power.tcl per block per op; passes
  MINMAX_STATIONS from the variant name, else the capture block's Liberty isn't read) -> analyze.py ->
  results/runs/*.json. Then results/summarize.py (summary.csv, figures; needs matplotlib, not installed system-wide:
  `pip3 install --target <dir> matplotlib` + PYTHONPATH).
- Top-level power: per net 1/2 C V^2 a/T (C = OpenRCX SPEF, a = toggles of that net in the GLS VCD) + per repeater
  P_int(a=1) x a; clock tree, leakage and SRAM from report_power (-digits 6). Cross-check: activity per net vs
  activity of the RTL signal it carries; mismatch 0 in all layouts.
- Block power: power.tcl, read_vcd of the GLS VCD at the block instance scope, all internal pins annotated (e.g.
  9035 of 9038). Verified read_vcd uses the dumped window (rate within 0.15% of a direct count).
- OpenROAD quirks: get_ports -filter "direction == ..." on the VDD port segfaults (skip supply nets); report_power
  output isn't captured by with_output_to_variable (use `> file`); PathEnd methods return seconds; querying a pin's
  arrival after find_timing_paths frees the PathEnd (use it first); dbWire getLength returns an unusable SWIG
  pointer (lengths come from the DEF in Python).

## Study decisions
- Metrics: energy per scan (P x scan period) with breakdown (wires, repeaters, block logic, clock tree,
  leakage); fJ/bit/mm on crossing nets; first-order model (signals crossing x toggle rate x C/um x L x V^2)
  checked against tool numbers; read-path delay decomposed (SRAM, wire/buffers, skew); hold slack;
  B overhead (area, boundary buffers). Figures: A/B layouts with crossing nets highlighted, sweeps vs distance,
  energy breakdown bar.
- Sweep: MINMAX_SEPARATION in {250, 500, 1000, 2000} um for A and B; B's MINMAX_ENGINE_GAP in {20, 250, 500, 750}
  at 1000 um. Test data: uniformly random 32-bit values. SRAM energy reported separately (fixed energy per clock edge).
- Clock: DECIDED 2026-10-25, 4 ns (250 MHz) for all RTL. 1.6 ns (~20 FO4) needed far finer pipelining: the engine's
  stages take ~3.1 ns in sky130hd (reduce_engine alone at 1.6 ns: WNS -1.54 ns).
- Read pipeline: "distance shows up as extra cycles", each configuration gets the fewest register stages that meet
  timing. At 4 ns that is none, except A at 2000 um (capture register at the SRAM, +1 cycle). The 2026-10-23 plan
  (same capture station in A and B, writes through stations) was for 1.6 ns and is not needed at 4 ns.

## Results (4 ns, random data, max op; results/summary.csv)
- Energy per scan excl. SRAM (nJ), A / B (engine 20 um from SRAM): 250 um 14.53 / 13.52; 500 um 15.30 / 13.59;
  1000 um 16.95 / 13.63; 2000 um 21.23 (with capture) / 13.79. B saves 7%, 11%, 20%, 35%. Sum op adds ~0.9 nJ in the
  engine for both, top level unchanged. SRAM 48 nJ/scan in every layout. Cycles per scan 263 (A 2000 um: 264).
- B gap sweep at 1000 um: 13.63, 13.92, 14.41, 14.88 nJ for 20, 250, 500, 750 um (A: 16.95).
- Read data dominates the distance cost: A 1.57 -> 3.81 nJ from 250 to 1000 um (~180 fJ per bit transfer per mm of
  bus, incl. repeaters); B ~1.0 nJ at any separation (the 700 um pin spread plus pin-side penalty). Command and
  result toggle once per scan, ~0.001 nJ. Blocks ~12 nJ in both versions (A 12.32, B 3.43 + 8.45).
- Wire switching per mm of bus is consistent (~24-27 uW/mm); repeater overhead is not: A at 1000 um got ~4
  repeaters per bit (half-cycle path, slack +0.12 ns), B at 750 um one per bit. Repeater count is a
  path-dependent outcome of timing-driven placement, repair_design and repair_timing.
- Wire model (0.148 fF/um x sum a*L x V^2/2) vs OpenRCX: median ratio 1.00, range 0.71-1.39 per group.
- Timing: all crossing paths meet in all 11 layouts. Overall WNS of -5, -14, -19 ps in three layouts is on host_result
  output ports (testbench I/O at the die edge, 20% output delay), not on the experiment's paths.
- Block outputs show 1.2-2.0 ns clock-to-pin delay (blocks hardened alone with default IO constraints).

## Open decisions (user's call; logged 2026-10-25, none decided yet)
1. Block pin placement (see ORFS config): keep ORFS default pins (all four sides, ~10.5 mm extra read wire in
   every layout) and report it, or constrain pins to the SRAM-facing edge and rerun the sweep.
2. Test data patterns: random data is the worst case (~50% toggle rate). Sorted, correlated or sparse data toggle
   less and would shrink A's wire energy (and B's savings). Which patterns to add, if any, is open.
3. How to treat the suspect SRAM Liberty timing in the write-up: minimum_period 0.105 ns, clk->dout 0.38-0.53 ns,
   dout launched on the FALLING edge (model reads at negedge), so a read has half a cycle to reach its capture flop.
   Report as a caveat, or correct/re-characterize.
4. Glitch power: zero-delay GLS has no glitches, so combinational glitch power is not counted (affects block logic,
   not wires). Report as a caveat, or add timing-annotated (SDF) GLS.
5. FFT extension (Design plan): when to start, and which FFT components to move next to the memory.

## Closed items
- B block overhead question from 20 ns (B blocks +0.33 mW) is gone at 4 ns: B blocks 11.29 mW vs A 11.71 mW.
