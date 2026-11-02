#!/usr/bin/env bash
# Runs inside the ORFS image (util/docker_shell). See yosys_check.tcl.
set -euo pipefail
for top in fft_top_f0 fft_top_f2 fft_top_f3; do
  FFT_TOP=$top yosys -q -c "$(dirname "$0")/yosys_check.tcl"
  echo "yosys_check: $top ok"
done
