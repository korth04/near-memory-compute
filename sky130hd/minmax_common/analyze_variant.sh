#!/usr/bin/env bash
# Everything after the ORFS flow, for one finished layout (host side, WSL).
#
#   nmc-study/sky130hd/minmax_common/analyze_variant.sh <a|b|is|ia|ib> <variant>
#   (run from flow/)
#
#   1. gate-level simulation of the routed netlists, both ops (Icarus):
#      must pass the same self-checks as RTL; dumps the loop-mode VCD
#   2. post.sh in the ORFS image: top-level net data, timing, block power
#   3. analyze.py per op -> nmc-study/results/runs/<variant>_<op>.json
#      (plus the timing CSV), the small files that get committed
set -euo pipefail

ver=$1
variant=$2
flow=$(pwd)
here=$(dirname "$(readlink -f "$0")")
# NMC_OUT (absolute path) redirects the outputs (the distance scan).
out=${NMC_OUT:-$flow/nmc-study/results/runs}
mkdir -p "$out"

for op in max sum; do
  make -s -C nmc-study/src/minmax/tb gls TOP=top_$ver VARIANT=$variant OP=$op > /dev/null
  log=nmc-study/src/minmax/tb/build/gls/$variant/${op}_sim.log
  if ! grep -qE "^PASS: [0-9]+ checks, 0 errors" "$log"; then
    echo "$variant $op: gate-level simulation FAILED (see $log)" >&2
    exit 1
  fi
done

util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/post.sh "$ver" "$variant" > "$out/../.post_$variant.log" 2>&1 \
  || { echo "$variant: post.sh failed (see nmc-study/results/.post_$variant.log)" >&2; exit 1; }
rm -f "$out/../.post_$variant.log"

cp "results/sky130hd/minmax_$ver/$variant/timing.csv" "$out/${variant}_timing.csv"
cp "reports/sky130hd/minmax_$ver/$variant/minmax_layout.webp.png" "$out/${variant}_layout.png"
for op in max sum; do
  python3 "$here/analyze.py" "$ver" "$variant" "$op" --json "$out/${variant}_${op}.json" \
    > "$out/${variant}_${op}.txt"
done
echo "minmax analyze: $variant done"
