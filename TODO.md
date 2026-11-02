# TODO

Working list for the near-memory compute study. Check items off as they land;
move finished sections to the bottom. Technical detail and decisions go in
`AGENTS.md`; this file only tracks what is left to do.

Status: [ ] open, [~] in progress, [x] done, [?] needs a decision first

---

## 1. min/max/sum: finalize results and visualization

Decisions (see `AGENTS.md`, "Open decisions"):
- [x] Block pin placement: decided 2026-11-01, pins on the SRAM-facing edge
      (minmax_common/block_pins.tcl, done for FFT)
- [ ] Apply the pin rule to the minmax blocks (IO_CONSTRAINTS + NMC_PIN_ROLE in
      cpu_side_a, rd_capture, cpu_stub, reduce_engine; rd_capture may need
      CORE_ASPECT_RATIO like the small FFT blocks) and rerun all 11 layouts
- [?] Test data patterns beyond uniform random (sorted, correlated, sparse)
- [?] SRAM Liberty timing caveat (falling-edge dout, 0.105 ns min period):
      report as-is or re-characterize
- [?] Glitch power: caveat, or SDF-annotated gate-level sim
- [?] Final metric set and figure list for the write-up

Work once decided:
- [ ] Rerun the affected sweep points (`run_variant.sh`, `analyze_variant.sh`)
- [ ] Regenerate `results/summary.csv` and figures (`results/summarize.py`)
- [ ] Final figures: energy vs separation, gap sweep, energy breakdown,
      layouts with crossing nets highlighted, read-path timing
- [ ] Write-up of the minmax results

## 2. FFT: base implementation (`src/fft/`)

- [x] RTL: radix-2 DIF, N = 256, 16-bit fixed point, one butterfly per clock
      (now `fft_core`, `fft_bfly_mul`, `fft_engine`, `fft_csa`, `fft_twiddle`,
      `fft_cos_rom`, `fft_port0_mux`, `fft_cpu_stub`, variant tops)
- [x] Self-checking testbench: bit-exact model + floating-point DFT check,
      Verilator and Icarus, loop-mode VCD window (`src/fft/tb`)
- [x] Yosys accepts the RTL (`tb/yosys_check.sh`)
- [x] Meet 4 ns in the real ORFS flow for `fft_engine` alone (before the
      core / multiplier split; the split only adds registers)
      (`sky130hd/fft_engine_check`): WNS +0.010 ns after global route,
      0 DRC after detailed route; margin is thin
- [ ] Post-route STA (`make finish`) of `fft_engine_check`

## 3. FFT: near-memory variants

Goal: reduce the back-and-forth between memory and logic (not remove it).
- [x] Variant set: F0 (all logic on the CPU side, baseline) and F2 (sum/diff
      half near memory, multiplier + twiddles far); F3 (whole engine near
      memory) later as the reference bound
- [x] Split the engine: `fft_core` + `fft_bfly_mul`, x queue, registered
      boundaries; tops `fft_top_f0`, `fft_top_f2`; both pass all sim checks
      in Verilator and Icarus, Yosys check passes
- [x] ORFS configs `sky130hd/fft_f0`, `sky130hd/fft_f2`, `fft_common/`
- [x] Full-flow runs at 1000 um. f2_s1000_g20: timing met, 0 DRC.
      f0_s1000: 0 DRC but setup -0.64 ns on the CPU-side block -> port-0
      station crossing (block clock-to-pin ~1.7 ns + unbuffered pin)
- [x] Fixes from the first runs: CPU port-0 signals registered in the mux
      (all variants); F0 port-0 station next to the SRAM (write register +
      mux, no extra cycles per FFT)
- [x] Close F0 timing: SRAM-facing block pins (2026-11-01) fixed the write
      crossing; dout0 read-return register in fft_port0_mux for CPU read-back
- [ ] F0 at 2000 um will likely need a read station (rd_extra in fft_core)
- [ ] Optional: x queue 16 -> 9 entries (area of the near block)
- [x] F0, F2, F3 at 1000 um with SRAM-facing pins: all internal paths meet,
      0 DRC (only host_rdata testbench ports miss in F0/F3, as in minmax)
- [x] Independent validation: I/O log + check_fft.py (NumPy, Python fixed-point model,
      RTL vs every layout), run per layout by analyze_variant.sh
- [x] Gate-level sim target (`make gls`) and power pipeline hookup
      (reuse `minmax_common` scripts where possible)
- [x] No CPU-side local buffer (decided 2026-11-01): F0 goes through the SRAM every stage
- [x] Distances: SRAM-to-CPU separation kept (2026-11-02); F0 250/500/1000/2000,
      F2 500/1000/2000, F3 750/1000/2000 (near block must fit in the gap)
- [x] Run sweeps and analyze (results/fft/summary.csv, figures)
- [ ] Compare with minmax (after minmax is rerun with the pin rule)
- [ ] Near-block gap sweep for F2/F3 (not done)
- [?] Modelling limits (AGENTS.md open decision 6): wire vs pin split inside
      blocks, data movement incl. SRAM, asap7 rerun, clock gating
- [x] F3 (fft_near_f3 = engine + mux, CPU stub far) as the reference (B)
- [?] SRAM write port is on the macro's south edge: keep all blocks north
      (writes run ~400 um over the macro in every variant) or add a
      write-side block south of the SRAM

## 4. FFT: possible extensions (later)

- [ ] Overlap stages (remove the 15-cycle drain per stage, ~10% of cycles)
- [ ] Twiddles stored in the SRAM instead of a ROM (more memory traffic,
      less logic)
- [ ] Inverse FFT (conjugate twiddles)
- [ ] Radix-4 (half the passes over memory)
- [ ] Read-latency stations (`rd_extra`, as in `reduce_engine`) if a long
      separation needs extra cycles

## 5. Housekeeping

- [x] Add the FFT design and decisions to `AGENTS.md`
- [ ] Commit `src/fft/`, `sky130hd/fft_*` and this file
