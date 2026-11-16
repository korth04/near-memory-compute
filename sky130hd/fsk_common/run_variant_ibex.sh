#!/usr/bin/env bash
# Run one Stockham-on-ibex layout through the full ORFS flow, inside the ORFS image.
#
# From flow/ on the host:
#   util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/run_variant_ibex.sh <i0|i2|i3> <sep_um> [near_gap_um]
# Variant names: i0_s<sep>  i2_s<sep>_g<gap>  i3_s<sep>_g<gap>; logs in
# /work/logs/sky130hd/fsk_<ver>/<variant>/run.log. NUM_CORES (env) caps threads.
set -euo pipefail
ver=$1
sep=$2
gap=${3:-20}
case $ver in
  i0) variant=i0_s${sep} ;;
  i2|i3) variant=${ver}_s${sep}_g${gap} ;;
  *) echo "usage: $0 <i0|i2|i3> <sep> [gap]" >&2; exit 1 ;;
esac
cfg=/work/nmc-study/sky130hd/fsk_${ver}/config.mk
log_dir=/work/logs/sky130hd/fsk_${ver}/${variant}
mkdir -p "$log_dir"
make DESIGN_CONFIG=$cfg FLOW_VARIANT=$variant FFT_SEPARATION=$sep FFT_NEAR_GAP=$gap \
  > "$log_dir/run.log" 2>&1
echo "fsk: $variant done"
