#!/usr/bin/env bash
# Queue scan points behind a running scan: wait for it to exit, then start the
# next run only if it ended cleanly. Run detached, from anywhere:
#   setsid nohup bash nmc-study/sky130hd/scan/run_after.sh <pid> <its .out> <name> \
#     <arguments of "scan.py run"> > nmc-study/results/scan/queue_<name>.out 2>&1 < /dev/null &
# e.g. ... run_after.sh 123 nmc-study/results/scan/tier01.out tier2 --tier 2
# The new run's output goes to results/scan/<name>.out.
# Not started if the earlier run halted, tripped the circuit breaker, ended
# without its "done:" line, left a point at NEEDS_GAP (a gap change would redo
# the whole series), or results/scan/STOP exists.
set -u
pid=$1 prev=$(realpath "$2") name=$3
shift 3
cd "$(dirname "$(realpath "$0")")/../../.." || exit 1      # flow/
out=nmc-study/results/scan

say() { echo "$(date '+%m-%d %H:%M') $*"; }
skip() { say "$name NOT started: $*"; exit 1; }

say "$name queued behind pid $pid ($prev): scan.py run $*"
while kill -0 "$pid" 2>/dev/null; do sleep 60; done

last=$(grep -E ' done: ' "$prev" | tail -1)
[ -n "$last" ] || skip "the earlier run ended without a 'done:' line"
grep -qE '\(HALTED\)|\(breaker\)' <<<"$last" && skip "the earlier run halted or tripped the breaker"
grep -q 'NEEDS_GAP' <<<"$last" && skip "a point needs a different near gap (your decision)"
[ -e "$out/STOP" ] && skip "$out/STOP exists"

say "earlier run ended cleanly; starting $name"
python3 -u nmc-study/sky130hd/scan/scan.py run "$@" > "$out/$name.out" 2>&1
rc=$?
say "$name finished with exit code $rc"
exit $rc
