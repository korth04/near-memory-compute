#!/usr/bin/env bash
# Synthesis only of every Stockham FFT block, one at a time (sizes before
# the floorplan is fixed). FLOW_VARIANT=synth, separate from real layouts.
#   util/docker_shell bash /work/nmc-study/sky130hd/fsk_common/synth_blocks.sh
set -uo pipefail
export NUM_CORES=2
for cfg in fsk_f0/fsk_cpu_side_f0 fsk_f0/fsk_p0_station fsk_f2/fsk_near_f2 fsk_f2/fsk_cpu_side_f2 \
           fsk_f3/fsk_near_f3 fsk_f3/fsk_cpu_stub; do
  nice -n 10 make DESIGN_CONFIG=/work/nmc-study/sky130hd/$cfg/config.mk FLOW_VARIANT=synth synth \
    > /dev/null 2>&1 && echo "synth ok: $cfg" || echo "synth FAILED: $cfg"
done
