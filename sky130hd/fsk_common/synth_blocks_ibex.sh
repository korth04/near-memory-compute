#!/usr/bin/env bash
# Synthesis only of every ibex FFT block (sizes before choosing separations and
# room). FLOW_VARIANT=synth, separate from real layouts.
#   util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/synth_blocks_ibex.sh
set -uo pipefail
export NUM_CORES=4
for cfg in fsk_i0/fsk_cpu_side_i0 fsk_i0/fsk_p0_station fsk_i2/fsk_near_f2 fsk_i2/fsk_cpu_side_i2 \
           fsk_i3/fsk_near_f3 fsk_i3/fsk_cpu_ibex; do
  ( make DESIGN_CONFIG=/work/nmc-study/sky130hd/$cfg/config.mk FLOW_VARIANT=synth synth \
      > /work/logs/synth_$(echo $cfg | tr / _).log 2>&1 \
      && echo "synth ok: $cfg" || echo "synth FAILED: $cfg" ) &
  while [ "$(jobs -rp | wc -l)" -ge 2 ]; do sleep 5; done
done
wait
