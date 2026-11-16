#!/usr/bin/env bash
# Unattended rerun of the sleeping-CPU ibex layouts and their analysis.
# Run on the host from flow/, detached:
#   setsid nohup bash nmc-study/sky130hd/minmax_common/run_overnight.sh > nmc-study/results/overnight.log 2>&1 &
# 1. clears the old IA/IB flow outputs (a finished step's log stops make from
#    rerunning it; the reduce_engine blocks are unchanged and kept)
# 2. builds IA/IB at 250/500/1000/2000 um + IB's gap sweep + IS at 1000 um
#    (2 layouts at a time, 4 cores each)
# 3. analyzes each layout (gate-level sim, power, timing), one at a time;
#    a failure is logged and the loop moves on
# Needs only Docker and the local tools: no network.
cd "$(dirname "$(readlink -f "$0")")/../../.." || exit 1   # flow/
echo "start $(date)"
layouts="ia:1000:-:0 ib:1000:20:0 ia:250:-:0 ib:250:20:0 ia:500:-:0 ib:500:20:0 ia:2000:-:0 ib:2000:20:0 ib:1000:250:0 ib:1000:500:0 ib:1000:750:0 is:1000:-:0"
variant() { IFS=: read -r v s g n <<< "$1"; if [ "$v" = ib ]; then echo "ib_s${s}_g${g}_n${n}"; else echo "${v}_s${s}_n${n}"; fi; }
for l in $layouts; do
  v=${l%%:*}; var=$(variant "$l")
  for k in results logs reports objects; do
    rm -rf $k/sky130hd/minmax_$v/$var $k/sky130hd/minmax_${v}_cpu_side_ia/$var $k/sky130hd/minmax_${v}_cpu_ibex/$var
  done
  rm -rf nmc-study/src/minmax/tb/build/gls/$var
done
util/docker_shell bash /work/nmc-study/sky130hd/minmax_common/run_sweep_ibex.sh 2 4 $layouts 2>&1 | grep -E "done|FAILED"
echo "layouts built $(date)"
for l in $layouts; do
  v=${l%%:*}; var=$(variant "$l")
  bash nmc-study/sky130hd/minmax_common/analyze_variant.sh $v $var 2>&1 | tail -3 || echo "ANALYZE FAILED: $var"
  rm -f nmc-study/src/minmax/tb/build/gls/$var/*.vcd
done
echo "ALL DONE $(date)"
