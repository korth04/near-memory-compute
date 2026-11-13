#!/usr/bin/env bash
# util/docker_shell bash /work/nmc-study/sky130hd/ibex_check/run.sh
set -euo pipefail
mkdir -p /work/logs/sky130hd/ibex_check
make DESIGN_CONFIG=/work/nmc-study/sky130hd/ibex_check/config.mk cts > /work/logs/sky130hd/ibex_check/run.log 2>&1
echo "ibex_check: cts done"
