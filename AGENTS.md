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
- This study is its own git repo at flow/nmc-study inside the ORFS clone (GitHub: korth04/nmc-study, private).
  It must stay under flow/ because docker_shell mounts only flow/ (as /work). Layout mirrors flow/designs/
  (src/, sky130hd/) at the same depth, so the configs' relative paths (../../src, ../../../..) are unchanged.
- The ORFS clone's .git/info/exclude hides nmc-study/ from the ORFS repo. The ORFS clone stays at upstream
  commit ef421749a on its local branch nmc-study (history of the study before the move, never pushed).
- Tools come from the Docker image openroad/orfs:latest,
  sha256:8fd11bc91927b652dcf726703df86bf8c40220906cbac1346eed7c2e991df967 (built 2026-10-08).
- Not in git (regenerable): flow/results (~3 GB), flow/reports, flow/logs, flow/objects, tb/build.
  Final metrics, CSVs and figures will be committed here when produced (small).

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
  block), top_a, top_b.
- Engine (reduce_engine, was max_engine until 2026-10-23): op = OP_MAX (unsigned 32-bit max) or OP_SUM (unsigned
  sum, 41-bit result so 512 x (2^32-1) never overflows). 2 lanes per 64-bit word, 1 word/cycle. Two compute
  stages (s1_q: lane max/sum; acc_q: accumulate), so each cycle holds one adder or comparator. Static input
  rd_extra (tied off at the top) = register stages that pipeline stations add on the read round trip; the
  capture enable is a valid bit delayed by that many cycles. Full 256-word scan = 264 cycles host-to-host
  with rd_extra = 0.
- host_op selects the op per scan (latched with base/len). result/host_result are RW bits.
- Hardened modules take no parameters (sizes come from the package) so Yosys doesn't rename them $paramod.
- tb/: `make lint`, `make sim TOP=top_a|top_b`, `make sim-iverilog`, `make vcd TOP=.. OP=max|sum` (VCD of the
  loop-mode window only, build/<top>/<top>_<op>_loop.vcd). 36 checks, both ops, incl. the 41-bit all-ones sum.
  Sim clock 1.6 ns. Sim uses a patched copy of the OpenRAM model (gen_sram_model.sh) that removes the posedge
  `dout = 'x` race and sets the model's arbitrary 3-unit read DELAY to 0.4 ns (Liberty clk->dout).

## minmax_a ORFS config (flow/nmc-study/sky130hd/minmax_a, minmax_common)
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
- minmax_b: BLOCKS = cpu_stub reduce_engine; same die/SRAM/CPU location as A; engine MINMAX_ENGINE_GAP (default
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

## Study decisions (2026-10-23)
- Metrics: energy per scan (P x cycles x T) with breakdown (wires, repeaters, block logic, clock tree,
  leakage); fJ/bit/mm on crossing nets; first-order model (signals crossing x toggle rate x C/um x L x V^2)
  checked against tool numbers; read-path delay decomposed (SRAM, wire/buffers, skew); hold slack;
  B overhead (area, boundary buffers). Figures: A/B layouts with read bus highlighted, sweeps vs distance,
  energy breakdown bar.
- Sweep: MINMAX_SEPARATION in {250, 500, 1000, 2000} um for A and B; B's MINMAX_ENGINE_GAP from 20 um
  toward the CPU at 1000 um separation. Expand later as needed.
- Test data: uniformly random 32-bit values to start.
- SRAM energy: reported separately, excluded from the A/B comparison (its Liberty charges a fixed energy
  per clock edge, independent of placement and access pattern).
- Add a sum operation (reduction / data compression) alongside max, slightly more computation.
- One clock for all RTL, representing a modern CPU clock: 1.6 ns (see Open items).

## Open items (verify, then update this file)
- Clock period: DECIDED 1.6 ns (625 MHz) for all RTL = ~20 FO4, the FO4-scaled equivalent of a modern CPU cycle
  (literal 3-5 GHz is impossible in sky130hd: FO4 ~80 ps TT from the Liberty; dfrtp clk->Q ~0.32 ns).
  constraint.sdc, the testbench and vcd_power.py are at 1.6 ns. (All A/B results recorded above are from 20 ns.)
- Read-path handling at 1.6 ns: DECIDED (2026-10-23) "distance shows up as extra cycles": each configuration gets
  the fewest read pipeline stages that meet timing, because real CPU caches are multi-cycle (L1 ~4-5 cycles
  load-to-use). Timing results: read latency in cycles and ns vs distance; slack is secondary.
- Re-timing the 20 ns layouts at 1.6 ns (minmax_common/path_report.tcl, PATH_PERIOD=1.6; pessimistic, no repair):
  every crossing path fails, in both A and B. A read data -1.71 ns, read request -1.16, write -1.53. B read
  data -0.64 (even at a 20 um gap), read request -0.41, write -1.28, engine command -2.82, result -1.67.
  The B command/result and block-output numbers are mostly artifacts of blocks built for 20 ns (weak output
  drivers, e.g. reduce_engine clk->result 2.65 ns). The structural one is the SRAM read: data appears at
  falling edge + 0.40 ns, i.e. at ~1.2 ns of the 1.6 ns cycle, leaving ~0.2 ns before the capture edge, and
  the 64 dout1 pins span ~700 um (x = 166..870 in the macro). So every configuration needs a capture
  register right at the SRAM pins.
- Consequence for latency: a streaming scan pays the distance once per scan in both versions (A: read
  request + data round trip through stations; B: command + result round trip). Expect similar end-to-end
  cycles for A and B; B's advantage is energy, and latency for dependent / iterative access.
- Station decisions (2026-10-23): pipeline stations are hardened register blocks placed at even spacing by
  macros.tcl; the same wide capture station sits at the SRAM pins in A and B (part of the memory interface,
  custom block shape/pins allowed since timing requires it); writes are pipelined through stations too.
- reduce_engine block alone at 1.6 ns (full ORFS flow, 2026-10-23): WNS -1.54 ns, TNS -180 ns, 1764 cells,
  16194 um^2. Stage logic incl. flop overhead: lane add/compare 3.13 ns, 41-bit accumulate 3.04 ns, result
  3.14 ns, issue counter 1.81 ns, capture-enable mux + 64 fanout 2.03 ns. For calibration, ORFS's own
  sky130hd gcd (16-bit) misses its 1.1 ns target by 1.46 ns. sky130hd std-cell logic is much slower than the
  FO4 count suggests (flop overhead alone ~0.6 ns = ~7.5 FO4). 1.6 ns would need adders cut into ~8-bit
  chunks, interleaved accumulators for the max recurrence, and sliced control. Clock choice reopened.
- SRAM Liberty timing is suspect: minimum_period 0.105 ns (not believable), clk->dout 0.38-0.53 ns, and dout is
  launched on the FALLING clock edge (model reads at negedge), so a read has half a cycle to reach its capture flop.
- Test data dependence: results use random data (about 50% toggle rate on the read bus, worst case). Sorted,
  correlated or sparse data toggle less and would shrink A's wire energy. Open question: which patterns to add.
- B's two blocks draw ~0.33 mW more than A's single block (seen at 20 ns clock). Cause not found yet.
