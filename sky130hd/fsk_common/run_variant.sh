#!/usr/bin/env bash
# Run one Stockham FFT layout through the full ORFS flow, inside the ORFS image
# (fft_common/run_variant.sh for the fsk_* configs).
#
# From flow/ on the host (docker_shell re-splits arguments, so keep them plain):
#   util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/run_variant.sh \
#     <f0|f2|f3> <separation_um> [near_gap_um]
#
# The variant name encodes the configuration, so every layout keeps its own
# results/, logs/ and reports/ (and its own copy of the hardened blocks):
#   f0_s<sep>          f2_s<sep>_g<gap>          f3_s<sep>_g<gap>
# Output: logs in /work/logs/sky130hd/fsk_<f0|f2|f3>/<variant>/run.log
set -euo pipefail

ver=$1
sep=$2
gap=${3:-20}

case $ver in
  f0) variant=f0_s${sep} ;;
  f2) variant=f2_s${sep}_g${gap} ;;
  f3) variant=f3_s${sep}_g${gap} ;;
  *) echo "usage: $0 <f0|f2|f3> <sep> [gap]" >&2; exit 1 ;;
esac

cfg=/work/nmc-study/sky130hd/fsk_${ver}/config.mk
log_dir=/work/logs/sky130hd/fsk_${ver}/${variant}
mkdir -p "$log_dir"

make DESIGN_CONFIG=$cfg FLOW_VARIANT=$variant \
  FFT_SEPARATION=$sep FFT_NEAR_GAP=$gap \
  > "$log_dir/run.log" 2>&1
echo "fsk: $variant done"
