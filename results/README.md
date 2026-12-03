# Results

Small, committed outputs of the minmax study. Everything here is regenerated
from the ORFS runs (which are not in git) by the scripts listed below.

| File | What | Made by |
|---|---|---|
| `runs/<variant>_<op>.json` | one layout, one op (max or sum): energy per scan by part, per-group net data, timing rows, ORFS metrics, cross-check | `sky130hd/minmax_common/analyze_variant.sh` |
| `runs/<variant>_<op>.txt` | the same, as the printed table | same |
| `runs/<variant>_timing.csv` | worst setup/hold path per crossing interface, decomposed | `timing.tcl` |
| `runs/<variant>_wires.json` | per-bit read-bus length: routed, pin-to-pin, ideal | `wire_audit.py` |
| `runs/<variant>_layout.png` | layout with crossing nets highlighted | `layout_image.tcl` |
| `summary.csv` | one row per layout and op | `summarize.py` |
| `figures/*.png` | study figures | `summarize.py` (needs matplotlib) |

Variant names: `a_s<separation>_n<stations>`, `b_s<separation>_g<engine gap>_n<stations>`
(um; stations = read pipeline registers, 1 = capture register at the SRAM).

Reproduce one layout (from `flow/`):

    util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/run_variant.sh a 1000 20 0
    nmc-study/sky130hd/minmax_common/analyze_variant.sh a a_s1000_n0
    python3 nmc-study/sky130hd/minmax_common/wire_audit.py a a_s1000_n0 --json nmc-study/results/runs/a_s1000_n0_wires.json
    python3 nmc-study/results/summarize.py

## FFT (`fft/`)

| File | What | Made by |
|---|---|---|
| `fft/runs/<variant>_layout.png` | layout with the nets between blocks, SRAM and I/O highlighted | `sky130hd/fft_common/layout_image.tcl` |
| `fft/runs/<variant>.json`, `.txt` | one layout: energy per FFT by part, per-group net data, timing rows, ORFS metrics, cross-check | `sky130hd/fft_common/analyze_variant.sh` |
| `fft/runs/<variant>_timing.csv` | worst setup/hold path per interface | `minmax_common/timing.tcl` + `fft_common/timing_groups.tcl` |
| `fft/runs/<variant>_check.txt`, `.json` | independent check of the layout's gate-level results vs NumPy, a Python fixed-point model and the RTL | `src/fft/tb/check_fft.py` |
| `fft/io/rtl_<f0\|f2\|f3>.log`, `fft/io/<variant>.log` | every SRAM word written (input) and read back (result, input again), per test | testbench `+io_log` |
| `fft/summary.csv`, `fft/figures/*.png` | one row per layout; figures | `fft/summarize.py` (needs matplotlib) |

Variant names: `f0_s<separation>` (all FFT logic on the CPU side, = A),
`f2_s<separation>_g<near gap>` (add/subtract half near the SRAM, multiplier on
the CPU side), `f3_s<separation>_g<near gap>` (whole engine near the SRAM, = B).

Layout colors (OpenROAD highlight groups):

| Color | Nets |
|---|---|
| green | SRAM read data (dout1) |
| yellow | SRAM read request (addr1, csb1) |
| cyan | command (start, src, dst) |
| magenta | done |
| red | writes: port 0 into the SRAM, and F0's engine writes to the station |
| dark green | F2 multiplier traffic (d, e out; y back) |
| purple | the CPU's own port-0 traffic (input load, result read-back) |

Unhighlighted grey dots near the die edge are I/O buffers of the testbench pins.
In F0 the small unlabeled box just above the SRAM is the port-0 station.

## Distance scan (`scan/`, branch data_scans)

Written by `sky130hd/scan/scan.py` (plan and fail-safe rules: `../SCAN_PLAN.md`):
`ledger.json` (every attempt and outcome), `{minmax,fft}/runs/` (per layout, same
files as above), `summary_{minmax,fft}.csv`, `trends.txt`, `figures/`.
