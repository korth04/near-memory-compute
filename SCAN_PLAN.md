# Distance scan: plan (branch `data_scans`)

Status 2026-12-02: approved by the user with two changes (20 um gap everywhere
and existing layouts reused; ibex min/max IS, IA, IB included). Tiers 0 and 1
approved to run, then check in. Later the same day the user asked to queue
tier 2 behind them (`sky130hd/scan/run_after.sh`). Tiers 0-2 finished
2026-12-02 18:44 (section 11). Tier 3 for ibex (section 12) and pipeline
stations for F0 and F3 (tier 5, section 13) finished 2026-12-03 01:03, all
passing. The rest of tiers 3-4 (4 ns designs at 6 mm and beyond, apart from
F3 at 6000 um) is not approved. Stub min/max at 6000/8000 um, F0st at 1750 um
and the in-place FFT on ibex (tiers 6-7, section 14) finished 2026-12-04.
Progress: `scan.py status`.

## 1. Goal

More points on the energy and timing vs separation curves for min/max/sum
(A, B) and the in-place FFT (F0, F2, F3), on the existing 64x256 SRAM (2 KB,
treated as the L1): interpolate between 250 and 2000 um, then extend to 3, 4,
6, 8, 12 and 16 mm. If the trends hold up, follow with an L3-sized memory.

## 2. Points (`sky130hd/scan/points.csv`)

Versions: min/max A, B (CPU stub, 4 ns), IS, IA, IB (ibex, 10 ns); in-place FFT
F0, F2, F3 (4 ns).

| Tier | Purpose | Layouts to build | Separations (um) |
|---|---|---|---|
| 0 | reproduce three existing 1000 um layouts (A, IB, F0) | 3 | 1000 |
| 1 | interpolation, every 250 um; 36 existing layouts reused | 31 | A, B, IS, IA, IB, F0: 750, 1250, 1500, 1750; F2 the same; F3: 1250, 1500, 1750 |
| 2 | 3-4 mm probe, current RTL | 16 | 3000, 4000 |
| 3 | 6-8 mm (needs stations) | 16 | 6000, 8000 |
| 4 | 12-16 mm (needs stations) | 16 | 12000, 16000 |

Tiers 0 and 1: roughly 7 h and 22 GB. Later tiers: see `run --dry-run`. Above
4 mm any estimate is extrapolation (a 16 mm die is 1.2 x 17 mm).

## 3. How new points stay on the existing curves

1. **Near gap 20 um**, as in the existing layouts.
2. **Hardened blocks are copied from existing layouts**, not rebuilt. Checked:
   within each version the existing block netlists and LEFs are byte-identical.
3. **Pins as they were:** the stub min/max blocks keep ORFS default pins (the
   2026-11-01 SRAM-facing rule is still not applied to them); the FFT and ibex
   blocks already follow it. So don't compare stub min/max with ibex or FFT
   wire lengths without saying so.
4. **IS stays on the pre-sleep ibex netlist**, which its 250, 500 and 2000 um
   layouts use (1000 um from `results/runs_polling/`). IS never sleeps, but its
   block differs from IB's, which has the newer one; the single rebuilt IS
   layout was about 2% lower.
5. **Reproduction gate (tier 0):** each rebuilt layout must match the existing
   one within 0.5% total energy and 3% top-level data energy, or tier 1 does
   not start.
6. Preflight refuses to run if RTL, layout configs, floorplans, SDC or PDN
   differ from `main`.
7. New variants end in `_ds1`; results go to `results/scan/`. Passed layouts are
   pruned to the `6_final.*` files (`--no-prune` keeps all).

Edits to shared scripts (analysis only): both `analyze_variant.sh` take an
output directory (`NMC_OUT`); `minmax_common/post.sh` parses stations from
tagged names; `net_power_data.tcl` traces repeater chains up to 512 deep.

## 4. Fail-safe strategy

Principle: **retry automatically only when the retry cannot change what is
measured, or when the study already has a precedent.** Anything that changes the
experiment stops that point and comes to you. Every attempt has its own variant
name and a ledger record (`results/scan/ledger.json`); failed runs stay on disk.

### Before launching (preflight)
Docker up and the pinned image; tools and numpy present; near block fits in the
gap; disk space on both the WSL disk and C: (never below 30 GB); memory.

### Build failures

| Failure | Automatic action | If that fails |
|---|---|---|
| docker_shell launch race | retry, up to 2 times | stop point |
| tool crash | retry once | stop point |
| out of memory | retry once with 2 threads | stop point |
| placer diverges (GPL-0307) | top level `MAX_PLACE_STEP_COEF` 1.02, then 1.01 (precedent: `ib_s250`) | stop point |
| cells not legalized (DPL-0033, the 20 um problem) | **probe** gap 30, then 40, build only, kept out of the series | `NEEDS_GAP`: you decide |
| block doesn't fit, pins, PDN, CTS, congestion, routing, timeout, unknown | none | `BLOCKED` |
| Docker down, disk full | halt everything | |

If a gap probe succeeds, the rule is the one used for Stockham: gate on all
affected points at the new gap, then redo the whole series under a new tag. No
curve mixes gaps (the B gap sweep excepted, which is about the gap).

### Checks on a layout that builds

| Check | Outcome if it fails |
|---|---|
| gate-level simulation; FFT independent check | **halt everything** (wrong results) |
| net activity equals RTL activity | halt everything |
| 0 DRC; every top-level net traced; >98% of block pins annotated | `REVIEW` |
| hold met; blocks meet their own timing | `REVIEW` |
| setup on kernel-loop crossings | minmax A: retry with the capture register if the read hop fails. Otherwise `NEEDS_STATIONS`: energy recorded, left out of fits |
| setup on host load / read-back paths only | `OK_HOSTWARN` (accepted, as in existing results) |

### Containment
- Two points ending in the same failure class stop new launches.
- Tiers 1 and up refuse to start until all five pilot points pass.
- Tiers 3-4 refuse to start without `--allow-unstationed`; they run one at a time.
- Wall limits per build: 3 h (tiers 0-1), 5 h, 10 h, 18 h.
- `touch results/scan/STOP` stops new launches. Ctrl-C does not stop containers
  already running (`docker ps`, `docker stop`).

## 5. Expected trouble beyond 2 mm

Applies to the 4 ns designs; ibex at 10 ns has far more room. Extrapolated from existing slacks (wire plus repeaters roughly
0.4 ns/mm), not measured:

| Path | Setup slack at 2 mm (ns) | Expectation |
|---|---|---|
| F0 station write (`eng_write`) | +0.21 | fails at about 3 mm |
| F0 read request | +0.51 | fails at about 3 mm |
| minmax A read request (old pins) | +0.43 | fails at about 3 mm |
| F0 read data (half cycle) | +0.84 | fails by about 4 mm |
| F2 multiplier out / back | +0.65 / +1.02 | marginal at 3-4 mm |
| B result (old pins), F3 command / done | +1.1 to +1.9 | may survive 4 mm |
| anything crossing 6 mm or more | | cannot meet one 4 ns cycle |

So tier 2 is a probe that tells which paths need registers, and **tiers 3-4 need
RTL work that is not written yet**: pipeline stations along the route,
consistent with the existing rule that distance costs register stages.

- A generic station block, repeated N times on each crossing path.
- `reduce_engine`: read latency is already configurable, but `XW = 3` caps the
  extra cycles at 7.
- `fft_core`: needs an extra-read-latency input and a longer drain for writes.
- F2: the 16-entry x queue only covers about 3 stages each way; deepening it
  changes the area of every F2 layout.
- CPU stubs: host read capture timing is fixed.
- All of it needs lint, RTL sim and the independent checker before layout.

A stationed series changes the RTL, so it gets a new tag, and at least the
1000, 2000 and 4000 um points should be repeated in it to join the curves.

## 6. Analysis

`summarize.py` writes `results/scan/summary_{minmax,fft}.csv`, `trends.txt`
(linear fit per version over timing-met points, with the largest residual) and
two figures. On the four existing FFT F0 points the fit is already not quite
straight (18.4 nJ/mm, residual 2.0 nJ), which the denser points should explain
(repeater count and clock tree are the candidates).

Caveats that grow with distance: one synchronous clock tree spans the die, so
clock energy rises with separation; the die is mostly empty; sky130 has no thick
long-haul wires, so delay per mm is pessimistic; zero-delay simulation has no
glitch power. A 2 KB memory 16 mm away is not a realistic design: read the long
points as a wire study.

## 7. L3 follow-on (outline only, after tier 3)

Replace the single macro by an array of the 128x256 SRAMs (4 KB each; for
example 16 to 32 of them, 64-128 KB), so that millimetre distances come from the
memory's own size instead of empty space. Needs bank decode and a pipelined
return network, a larger kernel (longer scans; FFT of 4096 points or more), and
a decision on where near-memory logic sits (one block at the array edge, or one
per bank). Die area, run time and the macro power-grid workaround all need a
feasibility check first.

## 8. How to run (from `flow/`)

    S=nmc-study/sky130hd/scan/scan.py
    python3 $S run --tier 0 1 --dry-run
    setsid nohup python3 -u $S run --tier 0 1 > nmc-study/results/scan/tier01.out 2>&1 < /dev/null &
    python3 $S status

Stop for review after tiers 0 and 1, and after each later tier.

## 9. Tested before the first run

- Syntax of all scripts; dry run and preflight.
- Failure classifier on the real `i3_s1000_g20` DPL-0033 log and made-up messages.
- Recording of the 36 reused layouts (all meet loop timing), tables, fits, figures.
- Block copying, on a scratch tree.
- **Not tested before launch:** anything inside the container; the retry paths.

## 10. Decisions

- (user, 2026-12-02) 20 um gap, reuse existing layouts; include ibex min/max.
- Open: 6 mm and beyond (pipeline stations, slower clock, or energy only).
- Open: apply the pin rule to stub min/max later (would be a new series).
- Open: clean up old intermediates in `flow/results` before the large tiers.

## 11. Results of tiers 0-2 (2026-12-02)

All 50 layouts of this series built on the first attempt (3 reproductions, which
matched, and 47 new points). Every new layout passed gate-level simulation and
the activity cross-check. Data: `results/scan/summary_*.csv`, `trends.txt`.
Only FFT F0 needs stations: at 1750 and 3000 um on the engine write
(-0.15, -0.20 ns), at 4000 um also on read data (-0.25 ns; write -0.81 ns).
Section 5 expected more failures at 3-4 mm than occurred; F2, B, F3 and
min/max A (with its capture register) meet their loop paths at 4 mm. Thinnest
passing margins at 4 mm: min/max A read request +0.01 ns, F2 multiplier out
+0.12 ns.

Energy excl. SRAM (nJ per scan / FFT), saving against the CPU-side version:

| Separation | A / B | IA / IB | F0 / F2 / F3 |
|---|---|---|---|
| 3000 um | 24.22 / 14.75 (39%) | 55.84 / 49.40 (12%) | 402.3* / 381.5 / 353.7 (F3 12%) |
| 4000 um | 26.15 / 14.42 (45%) | 58.69 / 49.11 (16%) | 427.7* / 397.6 / 353.5 (F3 17%) |

\* F0 misses loop timing: energy only. A has its capture register from 2000 um.


## 12. Tier 3, ibex only (2026-12-02/03)

The user approved ibex IS/IA/IB at 6000 and 8000 um (10 ns has room; the 4 ns
designs need stations first). All 6 built on the first attempt and are `OK`;
the thinnest loop margin is IS read data at 8000 um, +1.24 ns.

| Energy excl. SRAM (nJ / scan, max) | 4000 um | 6000 um | 8000 um |
|---|---|---|---|
| IA (engine on the CPU side) | 58.69 | 64.33 | 71.93 |
| IB (engine next to the SRAM) | 49.11 | 50.64 | 51.44 |
| IB saving | 16% | 21% | 28% |
| IS (software) | 1178.9 | 1213.8 | 1257.9 |

IS's top-level wires grow from 14 to 55 nJ (4 to 8 mm), small next to its
~1150 nJ of software work.

## 13. Pipeline stations (tier 5, 2026-12-02/03)

The user approved station RTL for F0 (option 3) and F3 at 6000 um (option 2).
Rule as before: distance costs register stages, each configuration gets the
fewest that meet the loop paths. A station is a small hardened block on the
crossing; the default RTL (every earlier layout) is unchanged: preflight
compares the default-preprocessed source (`verilator -E`) with `main`.

RTL (`src/fft`), all lint clean, 19/19 checks in Verilator and Icarus,
`check_fft.py` bit-identical to F0/F3, no same-cycle read/write of one address:
- `fft_wr_station` (u_wst): engine write register, half way along the write path.
- `fft_rq_station` (u_rqs, beside u_wst) and `fft_rd_station` (u_rst, at the
  SRAM's read port): read request and read data registers; `fft_core` takes
  the read data two cycles later under `FFT_RD_STATION`. 1162 cycles per FFT.
- `fft_top_f0st` = F0 + u_wst (stations=1) or + all three (stations=2;
  config `FFT_STATIONS`). 1146 cycles per FFT with 1.
- `fft_cmd_station` (u_cst) / `fft_top_f3st` = F3 + one register on
  start/src/dst and one on done, half way between the CPU side and the
  engine block. 1148 cycles per FFT.

Getting the small blocks through ORFS (trial layouts at 4000 um, not in the
series): port buffers on every pin (ORFS `buffer_ports`) about double a tiny
block's area, so the stations use CORE_UTILIZATION 25 (read station failed
detailed placement at 95% fill); the request station at a square shape was
too narrow for the met4 straps (PDN-0185), hence aspect 0.5. The read
request first sat at the SRAM end of the read station (-0.22 ns: the CPU side's
~1.7 ns clock-to-pin plus 4 mm), so it got its own station half way.

F0 with stations (energy per FFT excl. SRAM, nJ; all `OK_HOSTWARN`: only host
load/read-back paths miss, as in every earlier F0 layout):

| Separation | F0 (no stations) | F0st | stations | cycles | thinnest loop slack (ns) |
|---|---|---|---|---|---|
| 1000 um | 359.3 | 369.1 | write | 1146 | +1.03 read data |
| 2000 um | 380.1 | 392.2 | write | 1146 | +0.76 read data/request |
| 2000 um | 380.1 | 407.2 | write + read | 1162 | +0.67 read request (station) |
| 3000 um | 402.2* | 413.4 | write | 1146 | +0.06 read data |
| 4000 um | 427.7* | 450.2 | write + read | 1162 | +0.28 engine write |

\* misses loop timing without stations (energy only).

Cost of a station: the write station block is +10.7 nJ per FFT (registers
clocked every cycle; 73 flops plus port buffers), the read pair another
+9.9 nJ, and 16 more cycles per FFT add +2.9 nJ of SRAM energy (fixed energy
per clock edge). Top-level wires move by at most 3 nJ either way. So against
F3 at 4000 um (353.5 nJ) the met-timing F0 costs 450.2 nJ: F3 saves 21.5%,
compared with 17% against the F0 that misses timing.

F3 with the command station (`f3st`, 1148 cycles per FFT, both `OK_HOSTWARN`):

| Separation | F3 | F3st | loop slack, CPU half / engine half (ns) |
|---|---|---|---|
| 4000 um | 353.5 | 355.9 | command +1.31 / +2.13, done +2.08 / +1.04 |
| 6000 um | 358.6* | 360.4 | command +0.53 / +1.85, done +1.24 / +1.09 |

\* F3 at 6000 um without the station: command -0.57 ns, done -0.49 ns.

The station costs +1.7 nJ per FFT in block energy (18 flops, port buffers,
clock pins) plus 0.4 nJ of SRAM energy for 2 more cycles. At 6000 um the host
read-back path misses by 1.23 ns (host I/O, accepted as before). The thinnest
loop margin in the series is F3st at 4000 um on the SRAM write (+0.004 ns,
near block to din0 over the macro; F3 at 4000 um had +0.17 ns there): met, but
placement noise. There is no met-timing F0 at 6000 um to compare with (F0
would need more stations).

Fits in `trends.txt`: the F0ST line mixes 1 and 2 stations (hence its 10.9 nJ
residual); read the table instead. F3ST has 2 points, no fit. Still at
`NEEDS_STATIONS` with no station counterpart at that distance: F0 1750 um
(the 2000 um F0st point covers that range). Added 2026-12-03: f0st_s1750_n1,
OK_HOSTWARN (loop paths met; -0.34 ns on host ports only).

Stub min/max at 6000 and 8000 um (tier 3, 2026-12-03): all four NEEDS_STATIONS.
Energy per scan excl. SRAM (nJ), not timing-valid: A 32.99 / 41.36, B 15.74 /
16.42 (6000 / 8000 um). Failing: A read_data_cap -1.31 / -4.82, read_req -0.08 /
-2.84 ns; B result -0.22 / -1.07, command - / -0.37 ns. Stations for these: open.

## 14. In-place FFT on ibex (tiers 6-7, 2026-12-03/04)

I0 / I2 / I3 = F0 / F2 / F3 with fft_cpu_stub replaced by ibex (fft_cpu_ibex),
10 ns clock, 1159 cycles per FFT, no adder mapping in any block (so the
Stockham adder confound does not recur). Tier 6 (1000 um) hardened the blocks,
tier 7 copied them. All 27 points OK; every layout passes GLS (19 checks,
bit-exact) and the activity cross-check.

Energy per FFT excl. SRAM (nJ; SRAM 211.7 in every layout):

| sep um | I0 | I2 | I3 |
|---|---|---|---|
| 250 | 485.8 | - | - |
| 500 | 490.9 | 486.8 | - |
| 750 | 497.4 | 487.9 | 483.6 |
| 1000 | 496.7 | 489.9 | 483.7 |
| 1250 | 496.7 | 493.3 | 486.8 |
| 1500 | 503.1 | 494.5 | 490.6 |
| 1750 | 511.2 | 500.4 | 486.7 |
| 2000 | 516.2 | 500.4 | 485.9 |
| 3000 | 533.0 | 509.0 | 503.5 |
| 4000 | 549.1 | 522.9 | 503.3 |

Blocks: I0 460.7, I2 464.7, I3 462.5 nJ (equal within 1%). Top-level data
wires + repeaters: I0 22 -> 82 nJ (250 -> 4000 um, ~16 nJ/mm); I2 multiplier
traffic 2.9 -> 33.4 nJ (500 -> 4000), reads/writes flat.

Caveats and fixes:
- Block timing (user decision 2026-12-04: keep 10 ns, report): fft_cpu_side_i0
  setup -0.535 ns, fft_cpu_side_i2 -0.218 ns (ibex instr_rdata_id ->
  multiplier -> register file). scan.py ACCEPTED_BLOCK_MISS. Top-level loop and
  crossing paths meet 10 ns everywhere. Energy is from zero-delay GLS.
- GLS: ibex netlists need GLS_FLOP_INIT (un-reset flops start at 0, as in
  Verilator); without it the first I0 GLS hung for 2 h in loop mode. tb_fft.sv
  has a 200k-cycle watchdog.
- Annotation check: unannotated block pins = router antenna diodes (not in the
  simulated netlist; count matches exactly in every block checked). scan.py
  subtracts them (antenna_diodes) before the 2% limit.
- OPEN: I3's write group (near block -> over the SRAM -> din0 on its far edge;
  does not cross the separation) varies with layout: routed length 80, 80, 94,
  118, 88, 83, 199, 257 mm at 750 .. 4000 um, energy 11.5 .. 25.9 nJ, i.e.
  ~0.10-0.15 nJ per routed mm. I2 (same path) stays 64-93 mm. Cause not
  investigated; it makes I3's curve noisy (+17 nJ at 3-4 mm).
