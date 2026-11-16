#!/usr/bin/env bash
# Run one minmax layout through the full ORFS flow, inside the ORFS image.
#
# From flow/ on the host (docker_shell re-splits arguments, so keep them plain):
#   util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/run_variant.sh \
#     <a|b|is|ia|ib> <separation_um> [engine_gap_um] [stations]
#
# a, b: CPU stub (4 ns). is, ia, ib: ibex (10 ns): software / engine on the
# CPU side / engine next to the SRAM (counterparts of a and b). The gap
# applies to b and ib only; pass - (or any value) as a placeholder to give
# a stations count for is / ia.
#
# The variant name encodes the configuration, so every layout keeps its own
# results/, logs/ and reports/ (and its own copy of the hardened blocks):
#   a_s<sep>_n<stations>          b_s<sep>_g<gap>_n<stations>
#   is_s<sep>_n<stations>  ia_s<sep>_n<stations>  ib_s<sep>_g<gap>_n<stations>
# Output: logs in /work/logs/sky130hd/minmax_<a|b>/<variant>/run.log
set -euo pipefail

ver=$1
sep=$2
gap=${3:-20}
[[ $gap == - ]] && gap=20
stations=${4:-0}
# Optional 5th argument: ORFS MAX_PLACE_STEP_COEF for this layout (default
# unset = platform default). Only for a top level whose global placement
# diverges (GPL-0307), e.g. ib at 250 um after the sleeping-CPU change.
step=${5:-}
extra=()
[[ -n $step ]] && extra=(MAX_PLACE_STEP_COEF=$step)

case $ver in
  a|is|ia) variant=${ver}_s${sep}_n${stations} ;;
  b|ib)    variant=${ver}_s${sep}_g${gap}_n${stations} ;;
  *) echo "usage: $0 <a|b|is|ia|ib> <sep> [gap|-] [stations]" >&2; exit 1 ;;
esac

cfg=/work/nmc-study/sky130hd/minmax_${ver}/config.mk
log_dir=/work/logs/sky130hd/minmax_${ver}/${variant}
mkdir -p "$log_dir"

make DESIGN_CONFIG=$cfg FLOW_VARIANT=$variant \
  MINMAX_SEPARATION=$sep MINMAX_ENGINE_GAP=$gap MINMAX_STATIONS=$stations "${extra[@]}" \
  > "$log_dir/run.log" 2>&1
echo "minmax: $variant done"
