#!/usr/bin/env bash
# Post-flow analysis of one finished minmax layout, inside the ORFS image.
# Needs the gate-level VCDs first (host: make gls ... in src/minmax/tb).
#
# From flow/ on the host:
#   util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/post.sh <a|b|is|ia|ib> <variant>
#
# Runs, each with the full ORFS environment of the design (make ... run):
#   top:    net_power_data.tcl  -> results/.../net_power_data.csv
#           timing.tcl          -> results/.../timing.csv (+ log)
#           layout_image.tcl    -> reports/.../minmax_layout.webp.png
#   blocks: power.tcl per op    -> logs/sky130hd/<nick>_<block>/<variant>/power_<op>.log
set -euo pipefail

ver=$1
variant=$2
common=/work/nmc-study/sky130hd/minmax_common
top_cfg=/work/nmc-study/sky130hd/minmax_${ver}/config.mk
gls=/work/nmc-study/src/minmax/tb/build/gls/${variant}
# The station count changes BLOCKS (which abstract Liberty files are read),
# so it must match the flow run; it is encoded in the variant name.
[[ $variant =~ _n([0-9]+) ]] || { echo "post.sh: no _n<stations> in $variant" >&2; exit 1; }
stations=${BASH_REMATCH[1]}

# Block (module) -> instance name at the top level.
declare -A inst=([cpu_side_a]=u_cpu [cpu_stub]=u_cpu [reduce_engine]=u_eng [rd_capture]=u_cap
                 [cpu_ibex]=u_cpu [cpu_side_ia]=u_cpu)

run() {  # <config> <script> <log stem> [VAR=value ...]
  local cfg=$1 script=$2 stem=$3
  shift 3
  make DESIGN_CONFIG=$cfg FLOW_VARIANT=$variant MINMAX_STATIONS=$stations RUN_SCRIPT=$script \
    RUN_LOG_NAME_STEM=$stem "$@" run > /dev/null
}

run $top_cfg $common/net_power_data.tcl net_power_data
run $top_cfg $common/timing.tcl timing
run $top_cfg $common/layout_image.tcl layout_image

for odb in /work/results/sky130hd/minmax_${ver}_*/${variant}/6_final.odb; do
  dir=$(dirname "$odb")
  block=$(basename "$(dirname "$dir")")
  block=${block#minmax_${ver}_}
  for op in max sum; do
    run /work/nmc-study/sky130hd/minmax_${ver}/${block}/config.mk $common/power.tcl power_${op} \
      MINMAX_VCD=$gls/${op}_loop.vcd MINMAX_VCD_SCOPE=tb_minmax/dut/${inst[$block]}
  done
done
echo "minmax post: $ver $variant done"
