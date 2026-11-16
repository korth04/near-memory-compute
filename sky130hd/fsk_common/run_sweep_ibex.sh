#!/usr/bin/env bash
# Stockham-on-ibex layouts, several at a time, inside one ORFS container
# (separate docker_shell calls started together race on the X auth file).
#
#   util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/run_sweep_ibex.sh <jobs> <cores> <layout> ...
# layout = <ver>:<sep>:<gap>, e.g. i3:1000:20 (colons: docker_shell re-splits
# arguments on whitespace). Each finished layout prints "fsk: <variant> done".
set -uo pipefail
jobs=${1:-2}
export NUM_CORES=${2:-4}
shift 2
here=$(dirname "$(readlink -f "$0")")
printf '%s\n' "$@" | tr ':' ' ' |
  xargs -P "$jobs" -I{} bash -c "bash $here/run_variant_ibex.sh {} || echo 'FAILED: {}'"
echo "fsk sweep: done"
