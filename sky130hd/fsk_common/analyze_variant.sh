#!/usr/bin/env bash
# Everything after the ORFS flow, for one finished Stockham FFT layout (host side,
# WSL; fft_common/analyze_variant.sh for the fsk_* layouts, both the stub
# versions f0|f2|f3 and the ibex versions i0|i2|i3).
#
#   nmc-study/sky130hd/fsk_common/analyze_variant.sh <f0|f2|f3|i0|i2|i3> <variant>
#   (run from flow/; numpy on PYTHONPATH: pip3 install --target <dir> numpy)
#
#   0. the RTL I/O log of this top (Verilator, once per top) for the bit-for-bit comparison
#   1. gate-level simulation of the routed netlists (Icarus): must pass the
#      same 19 self-checks as RTL; dumps the loop-mode VCD (4 FFTs) + I/O log
#   1b. independent check (src/fft_sk/tb/check_fsk.py): the layout's I/O log vs NumPy,
#      both bit-exact models, and bit for bit vs the RTL log
#   2. post.sh in the ORFS image: top-level net data, timing, layout image, block power
#   3. analyze.py -> nmc-study/results/fsk/runs/<variant>.json and .txt
set -euo pipefail

ver=$1
variant=$2
flow=$(pwd)
here=$(dirname "$(readlink -f "$0")")
out=$flow/nmc-study/results/fsk/runs
mkdir -p "$out" "$out/../io"
tb=nmc-study/src/fft_sk/tb

rtl_log=$out/../io/rtl_$ver.log
if [ ! -s "$rtl_log" ]; then
  make -s -C $tb sim TOP=fsk_top_$ver > /dev/null
  $tb/build/fsk_top_$ver/verilator/Vtb_fsk +io_log=$flow/${rtl_log#$flow/} > /dev/null
fi

make -s -C $tb gls TOP=fsk_top_$ver VARIANT=$variant > /dev/null
log=$tb/build/gls/$variant/sim.log
if ! grep -qE "^PASS: [0-9]+ checks, 0 errors" "$log"; then
  echo "$variant: gate-level simulation FAILED (see $log)" >&2
  exit 1
fi

python3 -c "import numpy" 2>/dev/null || { echo "check_fsk.py needs numpy on PYTHONPATH" >&2; exit 1; }
cp "$tb/build/gls/$variant/io.log" "$out/../io/$variant.log"
python3 $tb/check_fsk.py "$rtl_log" "$out/../io/$variant.log" \
  --json "$out/${variant}_check.json" > "$out/${variant}_check.txt" \
  || { echo "$variant: independent FFT check FAILED (see $out/${variant}_check.txt)" >&2; exit 1; }

util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/post.sh "$ver" "$variant" > "$out/../.post_$variant.log" 2>&1 \
  || { echo "$variant: post.sh failed (see nmc-study/results/fsk/.post_$variant.log)" >&2; exit 1; }
rm -f "$out/../.post_$variant.log"

cp "results/sky130hd/fsk_$ver/$variant/timing.csv" "$out/${variant}_timing.csv"
cp "reports/sky130hd/fsk_$ver/$variant/fft_layout.webp.png" "$out/${variant}_layout.png"
python3 "$here/analyze.py" "$ver" "$variant" --json "$out/${variant}.json" > "$out/${variant}.txt"
rm -f "$tb/build/gls/$variant/loop.vcd"
echo "fsk analyze: $variant done"
