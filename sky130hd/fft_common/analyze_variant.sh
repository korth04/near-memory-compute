#!/usr/bin/env bash
# Everything after the ORFS flow, for one finished FFT layout (host side,
# WSL; FFT version of minmax_common/analyze_variant.sh).
#
#   nmc-study/sky130hd/fft_common/analyze_variant.sh <f0|f2|f3> <variant>
#   (run from flow/)
#
#   1. gate-level simulation of the routed netlists (Icarus): must pass the
#      same 19 self-checks as RTL; dumps the loop-mode VCD (4 FFTs) and the
#      I/O log (every SRAM word written and read back)
#   1b. independent check (src/fft/tb/check_fft.py, needs numpy on
#      PYTHONPATH): the layout's I/O log vs NumPy, vs a Python fixed-point
#      model, and bit for bit vs the RTL log (results/fft/io/rtl_<v>.log,
#      from make io-log); must pass
#   2. post.sh in the ORFS image: top-level net data, timing, layout image,
#      block power
#   3. analyze.py -> nmc-study/results/fft/runs/<variant>.json and .txt,
#      plus the timing CSV and layout image (the small files that get committed)
set -euo pipefail

ver=$1
variant=$2
flow=$(pwd)
here=$(dirname "$(readlink -f "$0")")
# NMC_OUT (absolute path) redirects the outputs (the distance scan); the RTL
# reference I/O logs always come from results/fft/io.
out=${NMC_OUT:-$flow/nmc-study/results/fft/runs}
mkdir -p "$out" "$out/../io"

make -s -C nmc-study/src/fft/tb gls TOP=fft_top_$ver VARIANT=$variant > /dev/null
log=nmc-study/src/fft/tb/build/gls/$variant/sim.log
if ! grep -qE "^PASS: [0-9]+ checks, 0 errors" "$log"; then
  echo "$variant: gate-level simulation FAILED (see $log)" >&2
  exit 1
fi

python3 -c "import numpy" 2>/dev/null || { echo "check_fft.py needs numpy on PYTHONPATH" >&2; exit 1; }
cp "nmc-study/src/fft/tb/build/gls/$variant/io.log" "$out/../io/$variant.log"
# Reference: the Icarus RTL log of the same top (the GLS is Icarus, and the two
# simulators draw different random inputs). ibex versions have none (Icarus
# cannot read ibex), so they use the stub version's: same inputs, and the
# ibex RTL is bit-identical to it (results/fft/io/rtl_i*_verilator.log).
ref=$ver; case $ver in i0) ref=f0 ;; i2) ref=f2 ;; i3) ref=f3 ;; esac
python3 nmc-study/src/fft/tb/check_fft.py "$flow/nmc-study/results/fft/io/rtl_$ref.log" "$out/../io/$variant.log" \
  --json "$out/${variant}_check.json" > "$out/${variant}_check.txt" \
  || { echo "$variant: independent FFT check FAILED (see $out/${variant}_check.txt)" >&2; exit 1; }

util/docker_shell bash /work/nmc-study/sky130hd/fft_common/post.sh "$ver" "$variant" > "$out/../.post_$variant.log" 2>&1 \
  || { echo "$variant: post.sh failed (see nmc-study/results/fft/.post_$variant.log)" >&2; exit 1; }
rm -f "$out/../.post_$variant.log"

cp "results/sky130hd/fft_$ver/$variant/timing.csv" "$out/${variant}_timing.csv"
cp "reports/sky130hd/fft_$ver/$variant/fft_layout.webp.png" "$out/${variant}_layout.png"
python3 "$here/analyze.py" "$ver" "$variant" --json "$out/${variant}.json" > "$out/${variant}.txt"
# The VCD is large (regenerable); keep only the sim log.
rm -f "nmc-study/src/fft/tb/build/gls/$variant/loop.vcd"
echo "fft analyze: $variant done"
