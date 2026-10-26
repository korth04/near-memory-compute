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
