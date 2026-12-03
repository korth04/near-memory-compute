#!/usr/bin/env bash
# Queue a tier behind a running scan: wait for it to exit, then start the next
# tier only if it ended cleanly. Run detached, from anywhere:
#   setsid nohup bash nmc-study/sky130hd/scan/run_after.sh <pid> <its .out> <tier> \
#     > nmc-study/results/scan/queue_tier<tier>.out 2>&1 < /dev/null &
# Not started if the earlier run halted, tripped the circuit breaker, ended
# without its "done:" line, left a point at NEEDS_GAP (a gap change would redo
# the whole series), or results/scan/STOP exists.
set -u
pid=$1 prev=$(realpath "$2") tier=$3
cd "$(dirname "$(realpath "$0")")/../../.." || exit 1      # flow/
out=nmc-study/results/scan

say() { echo "$(date '+%m-%d %H:%M') $*"; }
skip() { say "tier $tier NOT started: $*"; exit 1; }

say "tier $tier queued behind pid $pid ($prev)"
while kill -0 "$pid" 2>/dev/null; do sleep 60; done

last=$(grep -E ' done: ' "$prev" | tail -1)
[ -n "$last" ] || skip "the earlier run ended without a 'done:' line"
grep -qE '\(HALTED\)|\(breaker\)' <<<"$last" && skip "the earlier run halted or tripped the breaker"
grep -q 'NEEDS_GAP' <<<"$last" && skip "a point needs a different near gap (your decision)"
[ -e "$out/STOP" ] && skip "$out/STOP exists"

say "earlier run ended cleanly; starting tier $tier"
python3 -u nmc-study/sky130hd/scan/scan.py run --tier "$tier" > "$out/tier$tier.out" 2>&1
rc=$?
say "tier $tier finished with exit code $rc"
exit $rc
