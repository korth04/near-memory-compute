#!/usr/bin/env bash
# All ibex minmax layouts (IS, IA, IB), several at a time, inside one ORFS
# container (separate docker_shell calls started together race on the X
# auth file in /tmp and fail with 127).
#
# From flow/ on the host:
#   util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/run_sweep_ibex.sh [jobs] [cores] [layout ...]
#
# jobs: layouts at a time (default 2). cores: threads per layout (ORFS
# NUM_CORES, default 4; ORFS otherwise uses every core in each job). 2 x 4
# keeps the machine usable (16 cores, 15 GB in WSL; a routing ibex block
# peaks at ~2 GB).
#
# A layout is <ver>:<sep>:<gap|->:<stations>, e.g. is:2000:-:1 (no spaces:
# docker_shell re-splits its arguments on whitespace).
# Without layouts: the separation sweep (250, 500, 1000, 2000 um) for all
# three versions, plus IB's engine-gap sweep at 1000 um (as the stub study).
# Layouts that already finished (6_report.log present) are skipped by make.
set -uo pipefail

jobs=${1:-2}
export NUM_CORES=${2:-4}
shift 2 || shift $#
here=$(dirname "$(readlink -f "$0")")

if [[ $# -gt 0 ]]; then
  layouts=("$@")
else
  layouts=()
  for sep in 250 500 1000 2000; do
    layouts+=("is:$sep:-:0" "ia:$sep:-:0" "ib:$sep:20:0")
  done
  for gap in 250 500 750; do
    layouts+=("ib:1000:$gap:0")
  done
fi

printf '%s\n' "${layouts[@]}" | tr ':' ' ' |
  xargs -P "$jobs" -I{} bash -c "bash $here/run_variant.sh {} || echo 'FAILED: {}'"
echo "ibex sweep: done"
