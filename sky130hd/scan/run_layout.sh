#!/usr/bin/env bash
# One ORFS run for the distance scan, inside the ORFS image. Called by scan.py
# (which picks the variant name and records the outcome); not meant to be typed.
#
#   util/docker_shell bash /work/nmc-study/sky130hd/scan/run_layout.sh \
#     <minmax|fft> <ver> <variant> <sep> <gap> <stations> <timeout> <all|build_macros> [VAR=value ...]
#
# timeout: passed to timeout(1), e.g. 3h. Exit code 124 means it was hit.
# Extra VAR=value arguments go to make (e.g. NUM_CORES=4). docker_shell
# re-splits arguments on whitespace, so none may contain spaces.
set -euo pipefail

study=$1 ver=$2 variant=$3 sep=$4 gap=$5 stations=$6 limit=$7 target=$8
shift 8

case $study in
  minmax) nick=minmax_$ver
          vars=(MINMAX_SEPARATION=$sep MINMAX_ENGINE_GAP=$gap MINMAX_STATIONS=$stations) ;;
  fft)    nick=fft_$ver
          vars=(FFT_SEPARATION=$sep FFT_NEAR_GAP=$gap)
          if [ "$ver" = f0st ]; then vars+=(FFT_STATIONS=$stations); fi ;;
  *) echo "run_layout.sh: unknown study $study" >&2; exit 2 ;;
esac

log_dir=/work/logs/sky130hd/$nick/$variant
mkdir -p "$log_dir"
timeout --kill-after=60 "$limit" \
  make DESIGN_CONFIG=/work/nmc-study/sky130hd/$nick/config.mk FLOW_VARIANT=$variant \
  "${vars[@]}" "$@" $target > "$log_dir/run_$target.log" 2>&1
