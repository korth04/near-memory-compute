#!/usr/bin/env bash
# Stockham FFT stub layouts (4 ns), several at a time inside one ORFS container
# (run_sweep_ibex.sh counterpart; layouts as <ver>:<sep>:<gap>, ver f0|f2|f3).
set -uo pipefail
jobs=${1:-2}
export NUM_CORES=${2:-4}
shift 2
here=$(dirname "$(readlink -f "$0")")
printf '%s\n' "$@" | tr ':' ' ' |
  xargs -P "$jobs" -I{} bash -c "bash $here/run_variant.sh {} || echo 'FAILED: {}'"
echo "fsk sweep: done"
