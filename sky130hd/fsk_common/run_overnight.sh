#!/usr/bin/env bash
# Unattended build + analysis of the Stockham-on-ibex layouts. From flow/, detached:
#   setsid nohup bash nmc-study/sky130hd/fsk_common/run_overnight.sh > nmc-study/results/fsk_overnight.log 2>&1 < /dev/null &
# Builds (2 layouts at a time, 4 cores each) and, in parallel, analyzes each
# layout as soon as it is built (gate-level sim, independent FFT check, power,
# timing), one at a time. A failure is logged and the next layout goes on.
# Needs only Docker and local tools (no network). numpy from ~/nmc-pylib.
cd "$(dirname "$(readlink -f "$0")")/../../.." || exit 1   # flow/
export PYTHONPATH=$HOME/nmc-pylib
echo "start $(date)"
layouts="i3:1000:20 i0:1000:20 i2:1000:20 i0:250:20 i0:500:20 i2:750:20 i3:2000:20 i2:2000:20 i0:2000:20"
sweep_out=nmc-study/results/fsk_sweep.out
: > $sweep_out
util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/run_sweep_ibex.sh 2 4 $layouts 2>&1 \
  | grep --line-buffered -E "^fsk|FAILED" >> $sweep_out &
n=1
while true; do
  line=$(sed -n "${n}p" $sweep_out)
  if [ -z "$line" ]; then
    grep -q "^fsk sweep: done" $sweep_out && break
    sleep 30; continue
  fi
  n=$((n+1))
  case $line in
    "fsk: "*" done")
      var=$(echo "$line" | awk '{print $2}'); ver=${var%%_*}
      echo "$(date +%H:%M) analyzing $var"
      bash nmc-study/sky130hd/fsk_common/analyze_variant.sh $ver $var 2>&1 | tail -4
      rm -f nmc-study/src/fft_sk/tb/build/gls/$var/*.vcd ;;
    FAILED*) echo "BUILD $line" ;;
  esac
done
wait
echo "ALL DONE $(date)"
