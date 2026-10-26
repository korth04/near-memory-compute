#!/usr/bin/env bash
# Run one minmax layout through the full ORFS flow, inside the ORFS image.
#
# From flow/ on the host (docker_shell re-splits arguments, so keep them plain):
#   util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/run_variant.sh \
#     <a|b> <separation_um> [engine_gap_um] [stations]
#
# The variant name encodes the configuration, so every layout keeps its own
# results/, logs/ and reports/ (and its own copy of the hardened blocks):
#   a_s<sep>_n<stations>          b_s<sep>_g<gap>_n<stations>
# Output: logs in /work/logs/sky130hd/minmax_<a|b>/<variant>/run.log
set -euo pipefail

ver=$1
sep=$2
gap=${3:-20}
stations=${4:-0}

case $ver in
  a) variant=a_s${sep}_n${stations} ;;
  b) variant=b_s${sep}_g${gap}_n${stations} ;;
  *) echo "usage: $0 <a|b> <sep> [gap] [stations]" >&2; exit 1 ;;
esac

cfg=/work/nmc-study/sky130hd/minmax_${ver}/config.mk
log_dir=/work/logs/sky130hd/minmax_${ver}/${variant}
mkdir -p "$log_dir"

make DESIGN_CONFIG=$cfg FLOW_VARIANT=$variant \
  MINMAX_SEPARATION=$sep MINMAX_ENGINE_GAP=$gap MINMAX_STATIONS=$stations \
  > "$log_dir/run.log" 2>&1
echo "minmax: $variant done"
