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
- This study is its own git repo at flow/nmc-study inside the ORFS clone (GitHub: korth04/near-memory-compute, private, remote origin; the older korth04/nmc-study is kept as remote old-origin and stops at commit 8e04dd2).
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

## FFT design (flow/nmc-study/src/fft, started 2026-10-27)
- Radix-2 DIF, N = 256 complex points, Q1.15 16-bit re/im, two samples per 64-bit SRAM word (same SRAM as
  minmax). Natural-order input, bit-reversed output. /2 per stage, so result = DFT/N; no overflow for input
  complex magnitude <= 1, y saturates beyond that. Twiddles from a 65-entry quarter-wave cos ROM
  (fft_cos_rom.sv, generated by gen_cos_rom.py).
- Modules (split 2026-10-27 for the variants): fft_pkg; fft_core (sequencer, address gen, gather/scatter,
  add/subtract half of the butterfly, x queue); fft_bfly_mul (twiddle lookup + multiplier, y = d*w/2);
  fft_engine (= fft_core + fft_bfly_mul attached directly); fft_csa (parameterized carry-save tree, only
  inside fft_bfly_mul); fft_twiddle (also outputs -w_im, free since table values are >= 0); fft_cos_rom;
  fft_port0_mux (since 2026-11-01: engine/CPU mux followed by an output register on everything to the SRAM,
  plus a read-return register on dout0 to the CPU side that loads only on CPU reads; identical in every
  variant); fft_cpu_stub (reads captured at k+4). Variant blocks and tops: fft_cpu_side_f0 (stub + engine)
  + fft_p0_station (the port-0 mux alone, next to the SRAM, centred over din0) / fft_top_f0; fft_near_f2 (core +
  mux) + fft_cpu_side_f2 (stub + multiplier) / fft_top_f2; fft_near_f3 (engine + mux) + fft_cpu_stub
  (hardened alone) / fft_top_f3. So the port-0 mux sits next to the SRAM in every variant. The old fft_bfly and fft_top are gone.
- Memory use: stage 0 reads src (128 words) and writes dst, stages 1-7 in place in dst; the input is never
  overwritten, so loop mode repeats identical FFTs (steady state for power). Reads on port 1, writes on
  port 0 through fft_port0_mux (engine has priority; the CPU stub loads input / reads results on port 0
  when the engine is idle). One word read + one written per cycle = one butterfly per cycle.
- Schedule: stages 0-6 read words A, A + h/2 back to back (lane 0 and lane 1 butterflies); stage 7 has both
  operands in one word. Reads, butterflies and writes all follow the same word order, so each uses a counter
  plus word_of(); only valid bits travel down the pipeline. Twiddle exponent = ({pair, lane} << stage) mod 128.
- The pipeline drains between stages (no read-after-write hazard; 15 idle cycles per stage). 1146 cycles per
  FFT in loop mode, identical in every variant (1024 butterfly cycles; the unsplit base version took 1130).
  Checked: no same-address read/write in one cycle (+sram_verbose).
- Pipeline from read issue k: rd_q k+2; gather register k+3; add register k+4 (x = (a+b+1)>>>1 into the x
  queue, d = a-b and exponent e out, registered); fft_bfly_mul (MUL_LAT = 6: input regs; twiddle lookup;
  partial products + carry-save 32 -> 7 rows; 7 rows + rounding constant -> 2 rows; 34-bit carry-propagate
  add; saturate) out at k+11; y return register k+12; write registers k+13. re = d_re*w_re + d_im*(-w_im)
  and im = d_re*w_im + d_im*w_re each go through one tree.
- x queue (fft_core, XQD = 16 entries): x waits for its y; each returning y (valid bit) pops one x, so the
  core works with any round-trip latency to the multiplier (e.g. stations on a long F2 crossing). An entry
  lives 9 cycles, so 9 are used at most. Cheaper than a 9-deep shift register (one entry loads per
  butterfly). Simulation-only over/underflow check under `ifndef SYNTHESIS` (lint uses -DSYNTHESIS).
- All variants have identical registers and cycle counts; the split only moves block boundaries.
- Timing (sky130hd/fft_engine_check, fft_engine alone, full ORFS flow, platform defaults, 4 ns): an earlier
  cut (6 tree levels in one stage, 4-row add, twiddle in the gather cycle) failed by up to 0.65 ns after CTS;
  the current version meets after CTS (WNS +0.036 ns, TNS 0, ~116k um^2 std-cell area at 40% utilization)
  and after global route (WNS +0.010 ns, TNS 0, hold +0.22 ns); detailed route 0 DRC. Post-detailed-route
  STA (6_final) not run. The margin is thin: splitting into blocks may need another cut. (These runs used a
  throwaway config with nickname fft_check; same settings as fft_engine_check.)
- A hand-written "ORFS-like" Yosys + STA estimate (removed) was misleading: it mapped adders to ripple chains
  of sky130 fa/ha cells (ABC can't restructure those) and overstated delays by several ns. Use the real flow.
- Yosys parser limits hit here: no `return` or calls between constant functions (Icarus also rejects the
  latter), no `int unsigned` loop variables in const functions, can't size 2-D packed arrays declared inside
  generate blocks (use flat vectors), a part-select is unsigned (cast with signed'() before sign-extending).
- tb/: `make lint|sim|sim-iverilog|vcd TOP=fft_top_f0|fft_top_f2|fft_top_f3`, `make all-tops` (TOP selects
  the DUT via `define TOP, as in minmax). All three tops pass all checks in both simulators with identical
  results (1146 cycles per FFT in loop mode).
  19 checks: bit-exact vs a fixed-point model (twiddles computed directly with $cos/$sin) and max error vs a
  floating-point DFT (<= 2.6 LSB seen, limit 4); impulse, DC, tone, random, full scale, wrapped addresses,
  in place, a deterministic saturating case, loop mode. `yosys_check.sh` (Docker): structural Yosys check
  of all three tops (passes).
- Independent validation (2026-11-02, user asked: the in-testbench checks were all written alongside the
  design). tb +io_log=<file> logs every SRAM word the CPU side writes (W), every result word read back (R) and
  the input buffer read back after the FFT (S), per test (`make io-log TOP=..` for RTL; `make gls` always
  writes build/gls/<variant>/io.log). src/fft/tb/check_fft.py (needs numpy) uses only those raw words:
  deterministic inputs must match their definitions (confirms word format / lane order), the input buffer
  must be unchanged, a float DIF model predicts saturation, the result vs numpy.fft / N (bit-reversed order)
  within a derived worst-case rounding bound (LOGN * (sqrt2/2 + M*1.5*sqrt2/32768) LSB; twiddle effectively
  w_int/32768), the result bit for bit vs a Python fixed-point model of the documented arithmetic (twiddles
  computed directly, so the quarter-wave ROM is checked), and all logs bit-identical. RTL F0/F2/F3: all pass,
  bit-exact, max error 2.6 LSB, RMS 0.66 LSB vs numpy (bound ~17). Checker validated by corrupting a log:
  one flipped result bit, one changed input-buffer word and a lane swap are each caught (a 1-LSB error only
  by the bit-exact model). analyze_variant.sh runs it on every layout before power. Logs and per-layout
  reports: results/fft/io/, results/fft/runs/<variant>_check.txt.

## FFT near-memory variants (decided 2026-10-27: F0 and F2; F3 built 2026-11-01 as the A/B reference)
- User's aim: reduce the back-and-forth between memory and logic, not remove communication entirely. So
  partial splits (F2) are the point; F3 (whole engine near memory, start/done only crossing) is the
  reference bound, the FFT counterpart of minmax B.
- No local buffer on the CPU side (DECIDED 2026-11-01, user): the study is about moving logic to memory
  (PIM-like), not memory to logic. So F0 reads and writes every stage through the SRAM across the separation,
  as built. A CPU-side buffer/L1 holding the 256 points (1 KB) would cut F0's crossing to one load + one
  store per FFT; state this assumption in the write-up.
- Unlike minmax (512 values in, one result out), the FFT reduces nothing: every stage reads and writes back
  all the data. Per FFT: 1024 word reads + 1024 word writes = 131k data bit transfers (8x a minmax scan,
  in both directions). First-order cost if all of it crosses (minmax ~180 fJ per bit transfer per mm):
  ~24 nJ per FFT per mm. Estimate only.
- Data bits crossing the separation per butterfly:
  - F0 all logic on the CPU side (baseline, sky130hd/fft_f0): 128 (64-bit word read + 64-bit word written,
    plus addresses)
  - F2 fft_core near memory, multiplier + twiddle ROM far (sky130hd/fft_f2): d 34 + exponent 7 out, y 32 back
    = 73. The exponent could be regenerated on the far side from valid + stage (would save 7 bits), not done.
  - F3 whole engine near memory (sky130hd/fft_f3, user asked 2026-11-01 for the A/B pair F0 vs F3): 0 per
    butterfly; start/src/dst and done once per FFT, plus the CPU's own input load / read-back when idle.
  - F1 (address gen + gather/scatter near, whole butterfly far, ~128) dropped as a variant.
- SRAM pin geometry: read port (dout1, addr1) on the macro's north edge, write data (din0) on its south edge
  (y = 2.8 um, x = 140-508 um), addr0/csb0/web0 at the west edge. The macro obstructs met1-met3 only, so in
  the minmax floorplan (blocks north of the SRAM) every write wire runs over the macro on met4, ~400 um
  extra in every variant, including the "near" block. Kept for comparability with minmax; a write-side
  block south of the SRAM is a possible later variant.
- ORFS configs: sky130hd/fft_f0 (BLOCKS fft_cpu_side_f0, fft_p0_station), sky130hd/fft_f2 (BLOCKS
  fft_near_f2, fft_cpu_side_f2), sky130hd/fft_f3 (BLOCKS fft_near_f3, fft_cpu_stub); shared fft_common/{fft_files.mk, top.mk, block.mk, macros.tcl, run_variant.sh}. Same
  policy, SDC, PDN and floorplan as minmax (u_cpu FFT_SEPARATION um north of the SRAM, u_near FFT_NEAR_GAP
  um, both centred over dout1); die height = 403 + sep + 700 um (FFT blocks are larger). Run:
  `util/docker_shell bash /work/nmc-study/sky130hd/fft_common/run_variant.sh <f0|f2|f3> <sep> [gap]`
  (variants f0_s<sep>, f2_s<sep>_g<gap>, f3_s<sep>_g<gap>).
- Block pins (DECIDED 2026-11-01, user; open decision 1): FFT blocks use IO_CONSTRAINTS =
  minmax_common/block_pins.tcl, NMC_PIN_ROLE per block config: cpu = every pin except host_*, clk, rst_n on
  the bottom edge; near = sram_* on the bottom edge, the rest (to the CPU side) on the top edge. host_*, clk,
  rst_n stay at ORFS default. The two small blocks (fft_p0_station, fft_cpu_stub, ~160 pins on one edge) don't
  fit a square block (~132 um, 140 slots, PPL-0111), so they get CORE_ASPECT_RATIO = 0.5 (same area, ~187 x 93
  um). Old-pin runs kept as f0_s1000_oldpins / f2_s1000_g20_oldpins in flow/{results,logs,reports,objects}.
  Minmax still uses default pins: apply the same rule there and rerun its 11 layouts (TODO).
- Pins-only runs at 1000 um (2026-11-01, before the dout0 register; runs deleted, numbers here): all 0 DRC.
  f0_s1000 setup -0.15 ns (TNS -1.10), all on host_rdata output ports (was -0.64 on the write crossing;
  the pin rule fixed that); f2_s1000_g20 -0.06 ns on sram_dout0 -> CPU side (CPU read-back, half cycle over
  1 mm); f3_s1000_g20 -0.17 ns, host_rdata ports only. Blocks all met: cpu_side_f0 +0.13, p0_station +0.76,
  near_f2 +0.40, cpu_side_f2 +0.13, near_f3 +0.10, cpu_stub +1.69 ns. Hence the dout0 read-return register
  in fft_port0_mux (all variants). host_* port slack is testbench I/O at the die edge, reported as in minmax.
- With the dout0 register (mux still with CPU input registers; runs deleted): f0_s1000 met (+0.006 ns,
  0 DRC); f2_s1000_g20 -0.15 ns and f3_s1000_g20 -0.25 ns, both on the near block's mux output -> SRAM din0 /
  wmask0 (combinational after the engine's write registers, then ~400 um over the macro to the south-edge
  write pins; F0's station had its own write register). Fix (2026-11-01): fft_port0_mux = mux + output
  register for all variants, CPU input registers and the station's write register removed. Now every
  variant has the same registers (F0 no longer has 83 extra flops); engine writes reach the SRAM one cycle
  later in F2/F3 (as F0 already did), cycles per FFT unchanged (1146), and +sram_verbose shows no
  same-cycle read/write of one address in any top (16640 reads, 16640 writes each).
- First rerun with that mux: f2 -0.28 ns on cpu_csb0 alone (it was the load enable of ~80 address/mask/data
  flops after its 1 mm crossing; fix: those flops load the mux output every cycle, select = local eng_wr_en),
  and fft_p0_station failed PPL-0111 (219 pins on its top edge after losing the write register's area;
  fix: CORE_ASPECT_RATIO 0.25, ~250 x 62 um).
- CURRENT 1000 um layouts (2026-11-01, SRAM-facing pins + final mux), all 0 DRC, all internal paths met:
  f0_s1000: setup -0.087 ns (TNS -0.46), all 19 violators host_rdata output ports; hold +0.15. Blocks:
    cpu_side_f0 +0.13 ns, 146.0k um^2; p0_station +1.62 ns, 10.4k um^2.
  f2_s1000_g20: setup +0.065 ns, hold +0.28, no violators. Blocks: near_f2 +0.44 ns, 71.0k um^2;
    cpu_side_f2 +0.07 ns, 87.9k um^2.
  f3_s1000_g20: setup -0.17 ns (TNS -0.17), 2 violators, both host_rdata output ports; hold +0.46. Blocks:
    near_f3 +0.12 ns (hold +0.06), 145.3k um^2; cpu_stub +1.71 ns, 10.9k um^2.
  host_* ports are testbench I/O at the die edge (20% output delay), reported as in minmax, not fixed.
- Separation (DECIDED 2026-11-02, user): stays SRAM top edge to CPU block (the study premise: memory fixed
  far from the CPU, logic moves into the gap). The near block must fit in between: F3's (~558 um square) and
  F2's (~420 um) don't at 250 um, F3's not at 500 um (MPL-0041 overlap). So the sweep is F0 at 250/500/1000/
  2000, F2 at 500/1000/2000, F3 at 750/1000/2000 (all near gap 20 um). fft_common/run_sweep.sh runs F0/F2/F3
  per separation.
- Sweep timing (all 0 DRC, all hold met): violators only on host_* testbench ports, except f3_s2000_g20
  -0.01 ns on one u_near/sram_dout0 bit (SRAM dout0 -> read-return register: half cycle, over the macro from
  the south-edge dout0 pins; CPU read-back only, not in the FFT loop; reported, not fixed). F0 at 2000 um
  met its SRAM read path without a read station (worst setup there is host_rdata, -0.39 ns).

## FFT results (4 ns, random data, 1146 cycles per FFT in every layout; results/fft/summary.csv)
- Every layout passes gate-level sim (19 checks) and check_fft.py (bit-exact vs the Python model and vs RTL,
  max 2.6 LSB vs numpy); activity cross-check mismatch 0 everywhere.
- Energy per FFT excl. SRAM (nJ), F0 / F2 / F3: 250 um 349.0 / - / -; 500 um 350.3 / 354.1 / -; 750 um
  - / - / 348.9; 1000 um 359.3 / 358.3 / 348.5; 2000 um 380.1 / 370.4 / 351.7. F3 saves 3.0% at 1000 um and
  7.5% at 2000 um. SRAM 209.2 nJ/FFT in every layout (Liberty: fixed energy per edge).
- Top-level wires + repeaters (nJ/FFT): F0 18.2, 19.4, 28.1, 46.0 (250-2000 um; ~18 nJ/mm beyond 500 um);
  F2 15.7, 19.5, 29.0 (500-2000; the multiplier traffic, 2.2 -> 14.7 nJ, is what grows); F3 14.2, 13.7, 15.9
  (750-2000; flat: only command/done cross). Even F3 pays ~8.5 nJ for writes: din0 is on the SRAM's far edge.
- Blocks dominate and differ by split (identical at every separation, the blocks are deterministic):
  F0 328.1 (CPU side 309.2 + station 18.9), F2 335.7 (near 173.5 + CPU side 162.2), F3 331.9 (near 314.9 +
  stub 17.0). So F3's logic costs +3.8 nJ over F0 and F2's +7.6 nJ (split overhead: separately hardened
  blocks, boundary registers/buffers); at 500 um F2 is worse than F0.
- Inside the F3 near block: flops 38%, block clock tree 32%, combinational 30%; switching (net charging,
  incl. intra-block wires) 35%, cell internal 65%. ~2000 flops clocked every cycle (no clock gating).
- First full-flow runs at 1000 um (2026-10-27, before the fixes below), all blocks met timing with 0 DRC:
  fft_cpu_side_f0 setup +0.15 / hold +0.22 ns, 146k um^2 cells; fft_near_f2 +0.45 / +0.34 ns, 62k um^2
  (the 16-entry x queue is a good part of it; 9 entries would do); fft_cpu_side_f2 +0.13 / +0.19 ns, 87k um^2.
  Top levels routed with 0 DRC but failed setup:
  - f2_s1000_g20: WNS -0.16 ns, only on the CPU's port-0 signals passing combinationally through
    fft_near_f2's mux (input load / read-back, not the FFT traffic). Fix: fft_port0_mux registers the CPU
    signals (all variants; CPU reads take one more cycle).
  - f0_s1000: WNS -1.27 ns, TNS -57 ns, on all of port 0 (din0, wmask0, addr0, csb0, web0); reads met. Every
    write bit runs the separation, then over the macro to din0 on its south edge, plus pin detours; the
    block's output pin drove ~0.26 pF and repair_timing removed buffers and gave up (RSZ-0062). Fix:
    fft_p0_station, a write register + the port-0 mux as a block next to the SRAM (policy: distance costs
    register stages; counterpart of minmax A's rd_capture). No extra cycles per FFT (the drain covers the
    one-cycle-later write; sim confirms no same-address read/write). Present in every F0 layout, so F0 has
    83 more flops than F2 near memory.
  Reruns with both fixes (2026-10-27):
  - f2_s1000_g20: all timing met (setup +0.23 ns, worst path is testbench I/O host_rdata; hold +0.08 ns),
    0 DRC. Blocks: near +0.36 / +0.12 ns, 66k um^2; CPU side +0.17 / +0.29 ns, 87k um^2.
  - f0_s1000: setup WNS -0.64 ns, TNS -7.8 ns (was -1.27 / -57). Station -> SRAM now meets; what fails is
    the CPU-side block -> station crossing (eng_wr_en, 31 eng_wr_data bits, a few cpu_din0/wmask0 bits).
    Cause: the F0 block's abstract has ~1.68 ns clock-to-pin at zero load (flop deep in a ~565 um block,
    routed to a pin ORFS put on any side), and no max_capacitance on outputs, so the top level never
    buffers at the pin: the pin drives ~0.21 pF (~1.4 mm) itself (2.98 ns to the pin, slew 2 ns).
    Station blocks 9.8k um^2, +1.0 ns. Not fixed yet: needs a choice (see Open decision 1 and TODO):
    pins on the SRAM-facing edge (+ a tighter block output delay so the block buffers to its pins), or a
    second station (+1 write cycle, then the core needs a wr_extra drain allowance).
- F0 at 2000 um will likely need a read station too (half-cycle SRAM read, as minmax A at 2000 um); that
  needs an rd_extra input on fft_core like reduce_engine's. Not done.
- Debug helper: fft_common/violators.tcl (one line per violating endpoint, via `make ... RUN_SCRIPT=... run`).

## ibex (real CPU) study (started 2026-11-12)
- User asked to replace the CPU stub with a real core (ibex, ORFS's designs/src/ibex_sv, lowRISC 77d8010,
  default config RV32IMC). Three versions (user chose "both" kinds of A, 2026-11-12): IS = ibex reduces in
  software (loads every element from SRAM port 1 across the separation), IA = ibex + reduce_engine in one
  CPU-side block (cpu_side_ia), IB = ibex on the CPU side + reduce_engine next to the SRAM. Sweep: 250/500/
  1000/2000 um for all three + IB gap sweep at 1000 um (minmax_common/run_sweep_ibex.sh, one container).
- Clock: DECIDED 2026-11-13 (user), 10 ns for all ibex layouts. ibex_core alone at 4 ns (sky130hd/ibex_check,
  through CTS): WNS -4.72 ns, period_min 8.72 ns (instr_rdata_id -> branch target -> prefetch fetch_addr).
- cpu_ibex.sv: ibex + program ROM (mi_rom.sv, generated by fw/asm.py from fw/minmax.s; no RISC-V toolchain on
  host or image, so a small Python RV32I assembler) + MMIO mailbox (host commands, same host ports as cpu_stub,
  so tb_minmax is reused) + engine command registers + SRAM read bridge (one 32-bit lane per load, two SRAM
  reads per word, rd_extra like the engine). Strap use_engine selects software or engine; same block in IS/IB.
- RTL (2026-11-13): lint clean; all three pass 37/37 checks, both ops, with and without the read capture.
  Full scan host-to-host: IS ~4630 cycles (~9 per element), IA/IB ~293 (engine 263 + firmware ~30).
- First layouts at 1000 um (platform adder mapping): cpu_ibex block ~170k um^2 cells, die 354k um^2 (~595 um
  square), setup +0.07 / hold +0.26 ns, 0 DRC (IS and IB identical: deterministic); IS top +3.56/+1.26, IB top
  +3.76/+1.09, engine block +5.07; but cpu_side_ia (ibex + engine) failed -0.21 ns (TNS -9.7) on
  instr_rdata_id -> multiplier -> register file through 12 fa_1/fa_2 cells. Fix (2026-11-13): ADDER_MAP_FILE :=
  in minmax_ibex_common/ibex.mk (ORFS's own ibex setting), all ibex layouts redone with it.
- Pipeline dry run on the old IS 1000 layout: GLS of the routed ibex netlist passes 37/37 both ops (~3 min
  per op, 626 MB VCD), 4626 cycles/scan, power annotated (57611 pins, 123 not), cross-check 0. Bug found:
  net_power_data.tcl's block list lacked cpu_ibex/cpu_side_ia (704 crossing nets got no identity), fixed.
  Old numbers (not final): ibex block ~1146 nJ/scan, SRAM 845 nJ/scan (fixed energy per clock edge x 4626).
- Machine: 16 cores, 15 GB WSL. 4 parallel layouts with all cores each overloaded it (user, 2026-11-13).
  run_sweep_ibex.sh now defaults to 2 jobs x NUM_CORES=4. WSL "memory" is mostly page cache (VCDs, ODBs);
  drop_caches / .wslconfig autoMemoryReclaim suggested to the user.
- docker_shell: several calls started together race on /tmp/.docker.xauth and fail with 127; run parallel
  layouts inside one container (run_sweep_ibex.sh).

## Stockham ("vectorized") FFT (started 2026-11-13; src/fft_sk, sky130hd/fsk_*)
- Professor's suggestion (logged 2026-11-13 at the user's request): use the VECTORIZED version of the
  radix-2 FFT algorithms. DECIDED 2026-11-13 (user): "we want multiple butterflies per cycle", so Stockham
  autosort radix-2 on the larger SRAM (sky130_sram_1rw1r_128x256_8), 2 butterflies per clock, N = 256 kept.
  Built on the stub first, then to be ported to ibex. Variants F0/F2/F3 as in-place (user), 4 ns (user).
  The in-place FFT stays as it was: its final state is git tag fft-inplace-n256 (cfa8ffe).
- Algorithm: stage t (s = 2^t), j = 0..127, p = j >> t: a = x[j], b = x[j+128], e = p << t;
  y[j + s*p] = (a+b)/2, y[j + s*p + s] = (a-b) W^e / 2. Out of place, natural-order output, same butterflies
  as in-place DIF, so the result equals the in-place model's bit-reversed result reordered, bit for bit
  (checked in Python first, then RTL and the independent checker).
- 128-bit word = 4 samples; 64-word buffers. Pair g reads words g and g+32 (4 butterflies), writes 2 words:
  t >= 2 sums word wx = (j + ((j>>t)<<t))/4 and products word wx + 2^(t-2); t = 1 {x0 x1 y0 y1},{x2 x3 y2 y3};
  t = 0 {x0 y0 x1 y1},{x2 y2 x3 y3} at words 2g, 2g+1. One read + one write per clock = 2 butterflies/clock.
- Memory: src (never written), dst, tmp = dst + 64 (mod 256); stage t reads src (t=0) / tmp (odd) / dst
  (even) and writes tmp (even) / dst (odd); 192 of 256 words. Same host interface as the in-place stub.
- RTL: fsk_pkg, fsk_core (new), fsk_mul2 (2 x fsk_bfly_mul), fsk_engine; fsk_bfly_mul/twiddle/cos_rom are
  GENERATED by src/fft_sk/gen_arith.sh from src/fft (fft_pkg -> fsk_pkg only): Verilator and Yosys share
  file-scope imports across files, so importing fft_pkg (WW=64) next to fsk_pkg (WW=128) silently picked
  the wrong WW (caught by lint). fft_csa is shared. fsk_port0_mux, fsk_cpu_stub, fsk_p0_station,
  fsk_cpu_side_f0/f2, fsk_near_f2/f3, fsk_top_f0/f2/f3 = the fft_ versions at 128 bits.
- RTL verification (2026-11-13): lint clean; all three tops pass 19/19 checks in Verilator and Icarus;
  636 cycles per FFT in loop mode (in-place: 1146); no same-cycle read/write of one address (+sram_verbose:
  7680 reads, 8320 writes per tb run). tb/check_fsk.py (independent, from I/O logs): bit-exact vs the
  in-place model (reordered) and vs a word-level Stockham model, max 2.6 LSB vs numpy, input preserved,
  F0/F2/F3 bit-identical. Checker validated by corrupting a log (1-LSB flip, lane swap, changed input word:
  each caught). numpy: pip3 install --target <dir> numpy (not installed system-wide).
- 128x256 SRAM: 1141.72 x 632.475 um; dout1 top edge (x 216.9-925.2), din0 bottom edge (x 228.9-970.7),
  OBS met1-met3 only. Power pads = the 64x256 pattern shifted +50.45 um, same overlap defect (516 vdd pads
  overlap gnd on met3 in two mixed columns): fsk_common/top_pdn.tcl = minmax's with strap offsets +50.45.
  Liberty access energy 89.5 vs 45.6 (64x256): ~same per bit.
- ORFS configs: fsk_common/{fsk_files.mk, top.mk (die 1300.14 wide, height 632.475 + sep + FSK_CPU_ROOM),
  macros.tcl, top_pdn.tcl, run_variant.sh, synth_blocks.sh}; fsk_f0/f2/f3 with blocks as in fft_*, block
  settings = fft_common/block.mk. Pin-limited small blocks: p0_station CORE_ASPECT_RATIO 0.1, cpu_stub 0.15
  (first guesses, ~2x the pins of the in-place blocks). Layouts not run yet.
- Porting to ibex later: ibex needs a store path to the SRAM, a larger ROM, and likely a real RISC-V
  toolchain (software FFT is too big for fw/asm.py).

## Sleeping CPU (min/max, 2026-11-15)
- The polling firmware kept ibex clocked for the whole engine run (~70 nJ of ~81 per scan, independent of
  placement), which hid the wire effect. Now: cpu_ibex wires eng_flag_q (engine done) to ibex's fast interrupt 0;
  fw/minmax.s enables it in mie (mstatus.MIE stays 0, so no trap) and executes wfi in the engine wait loop;
  ibex's own clock gate (prim_clock_gating, inside ibex_core) stops the core clock meanwhile. RTL: 37/37 in all
  three tops; core sleeps ~259 of ~293 cycles per full scan. IS never sleeps (software loop), keeps the old netlist
  (its ROM/irq wire differ slightly; is_s1000 rebuilt as a check).
- Testbench bug found: rst_n started at 0 with no falling edge, so two-state Verilator never applied ibex's async
  reset (privilege level stayed U, mie access illegal). tb_minmax now starts rst_n at 1 for 1 time unit.
- Polling-version results kept in results/runs_polling/ (all 15 layouts). New results overwrite results/runs/.
- Energy per scan excl. SRAM, max op (nJ): IA 49.6 / 50.8 / 51.1 / 52.7 at 250/500/1000/2000 um; IB 48.1 / 48.1 /
  48.7 at 500/1000/2000; IB gap sweep at 1000 um 48.1 / 48.9 / 50.1 / 51.2 (gap 20/250/500/750). IB saves 5.4%,
  5.8%, 7.5% vs IA at 500/1000/2000 um. Blocks 46.7 (IA) vs 46.4 (IB): the polling-era "split overhead" is gone.
  (Polling: 78-84 nJ, IB no better than IA.) ib_s250 top: GPL-0307 divergence; rerun with MAX_PLACE_STEP_COEF=1.02
  (platform default 1.05, valid 1.00-1.20), via run_variant.sh's optional 5th argument, top level only.
  Done: ib_s250 = 48.10 nJ (IA 49.64: IB saves 3.1%); both ops pass GLS, cross-check 0, crossing setup +3.8 ns.
  is_s1000 rebuilt on the new netlist: 1130.1 nJ vs 1155.9 polling-era (2% apart from block rebuild/placement).

## Stockham FFT on ibex: design note (2026-11-15)
- Correction to the earlier plan: ibex needs NO store path to the SRAM for the engine variants. The stub's host
  port already loads the input and reads results (host_we / host_re -> SRAM port 0 through fsk_port0_mux), and the
  testbench does that. What the CPU does in the FFT is only control: take a command, start the engine, wait, report
  done. Exactly the IA/IB job in min/max. A store path and a bigger ROM are only needed for a SOFTWARE FFT baseline.
- New block fsk_cpu_ibex = fsk_cpu_stub with its launch logic replaced by ibex: same ports (host_*, eng_start/src/
  dst/done, sram_*0), the host load/read-back path kept as is, plus the cpu_ibex machinery (ROM, MMIO mailbox: CMD
  [start, loop, src, dst], ENG_CMD, ENG_STAT) and the sleeping wfi wait. Loop mode (host_loop) is done in firmware:
  re-issue the command when done. One firmware of ~25 instructions fits the 128-word ROM.
- Variants: same three as the stub, now with a real CPU. F0 = ibex + whole engine in one CPU-side block (+ the
  port-0 station next to the SRAM); F2 = ibex + multiplier far, core near; F3 = engine next to the SRAM, ibex alone
  on the CPU side. fsk_near_f2/f3, fsk_p0_station, fsk_port0_mux, fsk_mul2, fsk_core are reused unchanged.
- Clock: ONE clock for everything, 10 ns (ibex needs ~8.7 ns). The engine met 4 ns, so it has slack at 10 ns and
  its energy per cycle is not comparable with the 4 ns stub numbers (different cell sizing); compare ibex variants
  with each other and with ibex min/max, and rerun the stub at 10 ns if a stub-vs-ibex comparison is wanted. A second
  (faster) engine clock would need a clock-domain crossing; not worth it.
- What a real CPU adds: ibex's own energy (awake only ~30 of ~670 cycles per FFT if it sleeps), the control latency
  (~30 cycles, ~5%), its area (~170k um^2 block, F0's CPU-side block grows to ~600+ um on a side) and its clock tree.
  Cycles per FFT 636 -> ~670; time per FFT = cycles x 10 ns.
- RTL done (2026-11-15): src/fft_sk/{fsk_cpu_ibex, fsk_rom (generated from fw/fft.s, 11 instructions, minmax/fw/asm.py
  --module fsk_rom), fsk_cpu_side_i0/i2, fsk_top_i0/i2/i3}; tb: `make lint|sim TOP=fsk_top_i0|i2|i3` (10 ns,
  ibex sources). Lint clean; all three pass 19/19 checks (Verilator), loop-mode period 649 cycles per FFT (636 + 13
  of firmware/wake latency). Icarus RTL sim and the I/O-log checker not run for the ibex tops; the sleep itself was
  not probed in this design (same wfi/irq mechanism as min/max, where it was). No layouts or ORFS configs yet.
- ORFS setup (2026-11-15): sky130hd/fsk_i0|i2|i3 (+ blocks), fsk_common/{block_ibex.mk, top_ibex.mk (10 ns SDC),
  run_variant_ibex.sh, run_sweep_ibex.sh, post.sh, analyze.py, analyze_variant.sh, run_overnight.sh}. Synthesized
  cell areas (um^2): cpu_side_i0 384k (~1000 um square at 40% utilization), cpu_side_i2 291k, fsk_cpu_ibex 138k,
  near_f3 243k (~780 um: F3 needs separation >= ~900), near_f2 110k, p0_station 10.6k. FSK_CPU_ROOM 1300/1100/800.
  Overnight run started 2026-11-15 22:11 (results/fsk_overnight.log); analysis scripts were NOT tested before launch
  (they had bugs, fixed 2026-11-16: see "Stockham FFT: near gap 25 um and analysis fixes"). Final sweep points are
  in that section; the 2026-11-15 sweep (i2 750/1000/2000, i3 1000/2000 at gap 20) is superseded.
- Open: (1) a software FFT baseline (IS counterpart) needs a store path, a ~200-word ROM with a twiddle table and
  likely a RISC-V compiler; not planned until the engine variants are done. (2) Possibly rerun the stub at 10 ns
  for a stub-vs-ibex comparison.

## Stockham FFT: near gap 25 um and analysis fixes (2026-11-16)
- Near-gap decision (user): the near block sits 25 um above the SRAM in every Stockham F2/F3 layout, stub and ibex.
  At 20 um four ibex layouts (i3 1000/2000, i2 750/1000) failed detailed placement (DPL-0033: cells that cannot
  be legalized). Mechanism: timing-driven placement/repair puts repeater buffers for the SRAM crossing nets into
  the narrow channel between the SRAM top edge and the near block; a few cells end up with no legal site. Marginal,
  not distance dependent. It is not fully explained why ibex F2/F3 are hit and the stub and F0 are not (the 10 ns
  clock changes buffering; unverified). The user asked to change only if 25 um works for all, then redo the rest:
  gate = all five ibex F2/F3 g25 layouts (i2 750/1000/2000, i3 1000/2000) built and analyzed. GATE PASSED.
  g30/g40/g60 for i3_s1000 also legalize; they were not analyzed (not needed).
- Final sweep, 16 layouts at gap 25 um, 4 separations per variant: F2 (stub and ibex) 750/1000/1500/2000; F3
  (stub and ibex) 1000/1250/1500/2000 (650 and 900 dropped at the user's request). F0 and I0 (no near block,
  no gap) stay 250/500/1000/2000. The 20 um layouts (stub F2/F3 all points, i2_s2000_g20) are kept as extra data
  points, not part of the sweep. Blocks are deterministic, so block results are copied to new variant names.
- Scripts (fsk_common): run_variant.sh (stub), run_variant_ibex.sh, run_sweep_*.sh, post.sh, analyze.py,
  analyze_variant.sh, summarize_fsk.py (results/fsk/summary.csv), run_overnight*.sh. Queue scripts used for the
  25 um set were scratch (/tmp/gated25.sh, /tmp/extra25.sh), not committed.
- Analysis bugs fixed (before the fixes, results are wrong; layouts analyzed earlier were redone):
  1. analyze_variant.sh compared the Icarus GLS io.log with the Verilator RTL log; the two use different random
     inputs, so every check failed. Now only the layout's own io.log goes through check_fsk.py (bit-exact vs the
     Python model, numpy error bound, input preserved).
  2. net_power_data.tcl skipped the SRAM instance by its hardcoded 64x256 macro name; with the 128x256 SRAM the
     read data (dout1) was charged as a crossing net, giving an absurd ~1.8 W. Now skips any
     sky130_sram_* ref_name (also fixes minmax's script). i0_s1000 and i0_s250 were redone after this.
- Status (2026-11-17): all queued layouts built and analyzed: 30 in results/fsk/summary.csv (F0/I0 250/500/1000/
  2000; F2/F3 stub and ibex at gap 25 um as listed above; plus the 20 um extras). All pass GLS (19 checks), the
  independent check_fsk.py, and the activity cross-check (mismatch 0). Figures: results/fsk/make_figs.py ->
  results/fsk/figures/fsk_energy_vs_separation.png, fsk_saving_decomposition.png.
- Results (energy per FFT excl. SRAM, nJ; stub 4 ns 636 cycles, ibex 10 ns 649 cycles; SRAM 227.9 stub / 232.7 ibex):
  F0 / F2 / F3 at 1000 um 378.4 / 370.8 / 358.6, at 2000 um 393.6 / 382.8 / 361.5; I0 / I2 / I3 at 1000 um
  461.0 / 461.1 / 416.8, at 2000 um 478.7 / 470.7 / 420.1. Top-level data wires + repeaters: F0 24.4 -> 55.2 nJ
  (250 -> 2000 um, ~linear), F2 23.4 (1000) -> 33.7 (2000), F3 17-19 (flat; only commands cross, plus writes to din0
  on the far edge). Blocks are the bulk (stub F0 334.3, F2 345.2, F3 339.6; ibex I0 418.0, I2 434.2, I3 395.5).
  25 vs 20 um near gap changes totals by <= ~0.4 nJ (i2_s2000 top-level 32.3 vs 35.0 nJ: repeater count).
  Stub savings vs F0: F3 5.2% (1000 um), 8.2% (2000 um); F2 2.0%, 2.7%; F2 is no better than F0 at 750 um.
- CONFOUND in the ibex comparison (found 2026-11-17): blocks that contain ibex (fsk_cpu_side_i0/i2, fsk_cpu_ibex)
  include minmax_ibex_common/ibex.mk, which sets ADDER_MAP_FILE := (empty; needed for ibex timing, see the
  minmax cpu_side_ia failure). The engine blocks without ibex (fsk_near_f2/f3, fsk_p0_station) use the platform
  adder mapping (fa_1/ha_1 cells). So the same engine RTL is mapped differently in I0 (adders as gates: 0 fa_1,
  more xnor2/maj3/xor2/nand2) than in I3 (2477 fa_1 + 754 ha_1). I0 block has 34.1k combinational cells vs
  27.6k for I3's near block + ibex block (+24%), combinational energy 101.5 vs ~78 nJ/FFT (the whole 22 nJ gap in
  blocks; registers and clock tree are equal). Total C of the I0 block 298 pF vs 282 pF. Hence the ibex "block"
  saving of I3 over I0 (22.5 nJ at every separation) is a synthesis difference, not distance. The distance effect
  alone (top-level) is 21.8 nJ at 1000 um and 36 nJ at 2000 um, similar to the stub. Inferred from cell mix and
  power totals; NOT confirmed by a controlled rerun. Fix (not done, user's call): ADDER_MAP_FILE := in all
  ibex-era blocks (near_f2/f3, p0_station too) and rebuild i2/i3 (8 layouts, I0 unchanged), or accept and state.
  The stub comparison is clean (all blocks platform mapping; F3 blocks +5.3 nJ over F0 from the extra boundary).
- Crossing timing (summarize_fsk.py now also writes loop_setup_ns = FFT-loop crossings, host_setup_ns = host
  load/read-back paths cpu_port0, cpu_readback, which are not in the FFT loop): ibex layouts: all crossing
  setup >= +3 ns at 10 ns. Stub F3: all positive. Stub F2: loop paths positive (min +0.03 ns f2_s750_g20,
  otherwise >= +0.20); negative only on cpu_readback (u_near/cpu_dout0 -> CPU side, the CPU reading results
  back while the engine is idle): -0.06 (750), -0.21 (1500), -0.58 (2000 um, g25), -1.05 (2000 um, g20), a
  one-cycle 4 ns path over the separation. Stub F0: real loop-path violations, -0.18 .. -0.37 ns: read_req
  (u_cpu/sram_addr1 -> SRAM addr1) at 250/500/2000 um, eng_write (u_cpu/eng_wr_en -> station) at 1000/2000 um,
  read_data -0.03 at 1000 um. Not distance driven (also at 250 um): the F0 block's outputs have ~1.7 ns clock-to-pin
  inside a ~600 um block (see the 2026-10-27 notes). Energy is from zero-delay GLS, so unaffected, but F0 does not
  meet 4 ns as built; F3/F2 do on the loop. Reported, not fixed.
- A hung `openroad -exit where.tcl` container (diagnostic query on the failed i3_s1000_g20 ODB, idle 5 h) was
  killed. results/where.tcl is the query script (illegal-cell locations).

## Distance scan (branch data_scans, 2026-12-02 on; plan and results: SCAN_PLAN.md)
- sky130hd/scan/{scan.py, points.csv, run_after.sh, summarize.py}; ledger results/scan/ledger.json. Tiers: 0 repro,
  1 every 250 um to 2000, 2 3-4 mm, 3 6-8 mm, 4 12-16 mm, 5 stations (f0st, f3st), 6-7 in-place FFT on ibex.
- run_after.sh <pid> must be the pid of the scan.py or run_after.sh process itself, never the shell wrapper that
  launched it (twice a queue skipped or would have, 2026-12-02/03).
- Stations (tier 5): fft_wr/rq/rd_station + fft_top_f0st (FFT_STATIONS=1|2; fft_core FFT_RD_STATION), fft_cmd_station
  + fft_top_f3st. See SCAN_PLAN.md 13.

## In-place FFT on ibex (I0, I2, I3; started 2026-12-03, user)
- Mirrors the Stockham ibex series: src/fft/fft_cpu_ibex.sv (= fsk_cpu_ibex at 64 bits), fft_rom.sv (generated from
  src/fft_sk/fw/fft.s, identical program), fft_cpu_side_i0/i2, fft_top_i0/i2/i3 (= the fft_*_f0/f2/f3 files with
  fft_cpu_stub replaced by fft_cpu_ibex). tb: `make lint|sim TOP=fft_top_i0|i2|i3` (10 ns via FFT_IBEX, which also
  adds the reset falling edge ibex needs; stub sims unchanged).
- RTL check (2026-12-03): lint clean, 19/19 in Verilator, 1159 cycles per FFT (1146 + 13 firmware/wake), and
  check_fft.py bit-identical to a Verilator F0 log. Icarus can't parse ibex RTL (as for Stockham), so the GLS
  check of each layout uses the stub's Icarus log rtl_f0/f2/f3.log as reference (same inputs);
  results/fft/io/rtl_i*_verilator.log are the Verilator logs.
- ORFS: sky130hd/fft_i0|i2|i3, fft_common/{block_ibex.mk, top_ibex.mk}. 10 ns, and ADDER_MAP_FILE empty in EVERY
  block (ibex or not), so the Stockham adder-mapping confound does not recur. FFT_CPU_ROOM 1100/1000/800 (estimates).
  Near gap 20 um as the in-place stub series.
- Block timing (DECIDED 2026-12-04, user): keep 10 ns and report the misses. fft_cpu_side_i0 setup -0.535 ns,
  fft_cpu_side_i2 -0.218 ns (ibex instr_rdata_id -> multiplier -> register file; TNS I0 -77.6 ns). Top-level
  loop/crossing paths all meet. scan.py ACCEPTED_BLOCK_MISS lets these two through (noted in the ledger detail).
  Energy is from zero-delay GLS, so it doesn't depend on closing timing (only leakage per FFT scales with period).
- GLS of ibex netlists needs GLS_FLOP_INIT (gen_cell_models.py, opt-in; the fft tb Makefile sets it for i*):
  X from un-reset instr_rdata_id reconverges at gate level and ibex never boots in 4-state Icarus
  (Verilator is 2-state and starts at 0). tb_fft.sv has a 200k-cycle watchdog since 2026-12-03.
- Scan: tier 6 = i0/i2/i3 at 1000 um (hardens the blocks), tier 7 = 250-2000 by 250 + 3000/4000 (I2 from 500,
  I3 from 750), blocks copied from tier 6. GAP_BLOCK heights are the stub's until tier 6 measures them.

## Open decisions (user's call; logged 2026-10-25, none decided yet)
1. (DECIDED 2026-11-01, see Closed items.)
2. Test data patterns: random data is the worst case (~50% toggle rate). Sorted, correlated or sparse data toggle
   less and would shrink A's wire energy (and B's savings). Which patterns to add, if any, is open.
3. How to treat the suspect SRAM Liberty timing in the write-up: minimum_period 0.105 ns, clk->dout 0.38-0.53 ns,
   dout launched on the FALLING edge (model reads at negedge), so a read has half a cycle to reach its capture flop.
   Report as a caveat, or correct/re-characterize.
4. Glitch power: zero-delay GLS has no glitches, so combinational glitch power is not counted (affects block logic,
   not wires). Report as a caveat, or add timing-annotated (SDF) GLS.
5. FFT extension: variants decided (F0 = A, F3 = B, F2 partial split; no CPU-side buffer). Still open:
   distances (default: the minmax separations).

6. Modelling limits behind "block logic dominates" (discussed 2026-11-02; at 7 nm-class nodes papers find
   wires dominate). Ours: sky130 130 nm at 1.8 V (logic energy falls much faster with scaling than wire
   energy per mm, ~0.15-0.2 fF/um at any node), 0.25-2 mm distances, SRAM excluded from "data movement",
   a 2 KB SRAM, top-level-only "wire" bucket (intra-block wires counted as block), no clock gating, high
   arithmetic intensity of the FFT, missing glitch power (would raise logic further). Wire gauge / layers come
   from the PDK (min-width rules, router's layer choice, OpenRCX). Possible follow-ups, none decided:
   split block switching into wire vs pin cap (SPEF, no new runs); report data movement incl. SRAM; rerun on
   asap7 (fakeram7 SRAM) to test the node effect; node-scaling sensitivity of the measured numbers; clock
   gating (sky130 dlclkp in RTL); longer distances.

## Closed items
- Block pin placement (decision 1), DECIDED 2026-11-01 by the user: pins on the side facing what they connect
  to (SRAM-facing edge), via minmax_common/block_pins.tcl. Done for FFT; minmax blocks and sweep still to redo.
- B block overhead question from 20 ns (B blocks +0.33 mW) is gone at 4 ns: B blocks 11.29 mW vs A 11.71 mW.
