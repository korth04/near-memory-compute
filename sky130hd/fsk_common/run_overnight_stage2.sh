#!/usr/bin/env bash
# Stage 2 of the unattended Stockham FFT runs, started now but waiting for
# stage 1 (run_overnight.sh: ibex layouts) to print ALL DONE:
#   1. re-try the analysis of every ibex layout that was built but has no result
#   2. build + analyze the Stockham stub layouts (4 ns): F0 at 250/500/1000/2000,
#      F2 at 750/1000/2000, F3 at 1000/2000 um (counterparts of the ibex ones)
#   3. summary CSV
# From flow/, detached:
#   setsid nohup bash nmc-study/sky130hd/fsk_common/run_overnight_stage2.sh > nmc-study/results/fsk_stage2.log 2>&1 < /dev/null &
cd "$(dirname "$(readlink -f "$0")")/../../.." || exit 1   # flow/
export PYTHONPATH=$HOME/nmc-pylib
while ! grep -q "^ALL DONE" nmc-study/results/fsk_overnight.log 2>/dev/null; do sleep 60; done
echo "stage 1 finished, stage 2 start $(date)"
runs=nmc-study/results/fsk/runs
retry() {  # variant: analyze if it was built but never analyzed
  var=$1; ver=${var%%_*}
  if [ -f results/sky130hd/fsk_$ver/$var/6_final.v ] && [ ! -f $runs/$var.json ]; then
    echo "$(date +%H:%M) re-trying analysis of $var"
    bash nmc-study/sky130hd/fsk_common/analyze_variant.sh $ver $var 2>&1 | tail -4
    rm -f nmc-study/src/fft_sk/tb/build/gls/$var/*.vcd
  fi
}
for v in i3_s1000_g20 i0_s1000 i2_s1000_g20 i0_s250 i0_s500 i2_s750_g20 i3_s2000_g20 i2_s2000_g20 i0_s2000; do retry $v; done

sweep_out=nmc-study/results/fsk_sweep_stub.out
: > $sweep_out
util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/run_sweep_stub.sh 2 4 \
  f0:1000:20 f3:1000:20 f2:1000:20 f0:250:20 f0:500:20 f2:750:20 f3:2000:20 f2:2000:20 f0:2000:20 2>&1 \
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
python3 nmc-study/sky130hd/fsk_common/summarize_fsk.py
echo "STAGE 2 DONE $(date)"
