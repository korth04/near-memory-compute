#!/usr/bin/env bash
# Run the FFT layouts for several separations (host side, from flow/):
#   nmc-study/sky130hd/fft_common/run_sweep.sh <sep> [<sep> ...]
# For each separation, F0, F2 and F3 (near gap 20 um) run in parallel, each
# through util/docker_shell + run_variant.sh. Logs: logs/sky130hd/fft_<v>/<variant>/run.log
set -uo pipefail
cd "$(dirname "$0")/../../.."   # flow/
for sep in "$@"; do
  for v in f0 f2 f3; do
    util/docker_shell bash /work/nmc-study/sky130hd/fft_common/run_variant.sh $v $sep 20 > /dev/null 2>&1 &
  done
  wait
  for v in f0 f2 f3; do
    case $v in f0) var=f0_s$sep ;; *) var=${v}_s${sep}_g20 ;; esac
    if [ -f logs/sky130hd/fft_$v/$var/6_report.json ]; then echo "$var ok"; else echo "$var FAILED (see logs/sky130hd/fft_$v/$var/run.log)"; fi
  done
done
