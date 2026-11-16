#!/usr/bin/env bash
# Post-flow analysis of one finished FFT layout, inside the ORFS image (FFT
# version of minmax_common/post.sh). Needs the gate-level VCD first (host:
# make gls ... in src/fft/tb).
#
# From flow/ on the host:
#   util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/post.sh <f0|f2|f3|i0|i2|i3> <variant>
#
# Runs, each with the full ORFS environment of the design (make ... run):
#   top:    net_power_data.tcl  -> results/.../net_power_data.csv
#           timing.tcl          -> results/.../timing.csv (+ log)
#           layout_image.tcl    -> reports/.../fft_layout.webp.png
#   blocks: power.tcl           -> logs/sky130hd/<nick>_<block>/<variant>/power.log
set -euo pipefail

ver=$1
variant=$2
mm=/work/nmc-study/sky130hd/minmax_common
fc=/work/nmc-study/sky130hd/fft_common
top_cfg=/work/nmc-study/sky130hd/fsk_${ver}/config.mk
gls=/work/nmc-study/src/fft_sk/tb/build/gls/${variant}

# Block (module) -> instance name at the top level.
declare -A inst=([fsk_cpu_side_f0]=u_cpu [fsk_p0_station]=u_p0 [fsk_near_f2]=u_near
                 [fsk_cpu_side_f2]=u_cpu [fsk_near_f3]=u_near [fsk_cpu_stub]=u_cpu
                 [fsk_cpu_side_i0]=u_cpu [fsk_cpu_side_i2]=u_cpu [fsk_cpu_ibex]=u_cpu)
case $ver in
  f0) blocks="fsk_cpu_side_f0 fsk_p0_station" ;;
  f2) blocks="fsk_near_f2 fsk_cpu_side_f2" ;;
  f3) blocks="fsk_near_f3 fsk_cpu_stub" ;;
  i0) blocks="fsk_cpu_side_i0 fsk_p0_station" ;;
  i2) blocks="fsk_near_f2 fsk_cpu_side_i2" ;;
  i3) blocks="fsk_near_f3 fsk_cpu_ibex" ;;
  *) echo "usage: $0 <f0|f2|f3|i0|i2|i3> <variant>" >&2; exit 1 ;;
esac

run() {  # <config> <script> <log stem> [VAR=value ...]
  local cfg=$1 script=$2 stem=$3
  shift 3
  make DESIGN_CONFIG=$cfg FLOW_VARIANT=$variant RUN_SCRIPT=$script RUN_LOG_NAME_STEM=$stem "$@" run > /dev/null
}

run $top_cfg $mm/net_power_data.tcl net_power_data NMC_BLOCK_CELLS="$blocks"
run $top_cfg $mm/timing.tcl timing NMC_TIMING_GROUPS_TCL=$fc/timing_groups.tcl
run $top_cfg $fc/layout_image.tcl layout_image

for b in $blocks; do
  run /work/nmc-study/sky130hd/fsk_${ver}/${b}/config.mk $mm/power.tcl power \
    MINMAX_VCD=$gls/loop.vcd MINMAX_VCD_SCOPE=tb_fsk/dut/${inst[$b]}
done
echo "fsk post: $ver $variant done"
