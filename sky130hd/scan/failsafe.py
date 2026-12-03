"""Fail-safe rules for the distance scan: what went wrong, and what (if
anything) may be tried automatically. The strategy is written up in
../../SCAN_PLAN.md; keep the two in step.

Rule of thumb: a retry is automatic only if it can't change what the layout
measures (infrastructure), or if the study already has a precedent for it
(placer step size, minmax A's capture register). Anything that changes the
experiment (the near gap, pipeline stations, utilization, pins) stops the
point and asks.
"""
import re

# class -> (regex over the make / docker output, short meaning). First match wins.
PATTERNS = [
    ("DOCKER_DOWN", r"Cannot connect to the Docker daemon|activate the WSL integration|docker: not found",
     "Docker is not reachable"),
    ("DISK_FULL", r"No space left on device|Disk quota exceeded", "out of disk"),
    ("OOM", r"std::bad_alloc|Out of memory|\bKilled\b|Error 137\b", "out of memory"),
    ("GPL_DIVERGE", r"GPL-030[0-9]|RePlAce diverged|GPL-0206", "global placement diverged"),
    ("DPL_ILLEGAL", r"DPL-003[3-6]", "detailed placement could not legalize cells"),
    ("MACRO_FIT", r"MPL-0041|PPL-0024.*macro|overlaps? (with )?(another )?macro", "macros don't fit"),
    ("PIN_CAPACITY", r"PPL-0111|PPL-0024", "not enough pin slots on a block edge"),
    ("PDN", r"PDN-\d{4}", "power grid generation failed"),
    ("CTS", r"ERROR CTS-\d{4}", "clock tree synthesis failed"),
    ("CONGESTION", r"GRT-0116|GRT-0118|GRT-0119", "global route congestion"),
    ("ROUTE", r"ERROR DRT-\d{4}", "detailed route failed"),
    ("CRASH", r"Signal 11 received|Segmentation fault", "tool crash"),
    # last: a hardened block's abstract target failed (its own log says why)
    ("BLOCK_BUILD", r"results/sky130hd/[^/\s]+/[^/\s]+/[^/\s]+_typ\.lib\] Error",
     "a hardened block failed to build (see that block's logs)"),
]


def classify(returncode, text):
    """(class, meaning, evidence line, failing ORFS stage or '')."""
    stages = re.findall(r"\bdo-([1-6]_[0-9a-z_]+)", text)
    stage = stages[-1] if stages else ""
    if returncode == 124:
        return "TIMEOUT", "wall-time limit hit", "", stage
    errors = [ln for ln in text.splitlines()
              if re.search(r"\[ERROR|\bError\b|\bERROR\b|No space|Killed|Cannot connect|WSL integration"
                           r"|bad_alloc|Out of memory|Signal 11|Segmentation fault|diverged", ln)]
    # Match on error lines first (warnings quote many of the same code families).
    for hay in ("\n".join(errors), text if returncode in (125, 126, 127, 137) else ""):
        for cls, rx, meaning in PATTERNS:
            m = re.search(rx, hay)
            if m:
                line = next((ln for ln in hay.splitlines() if re.search(rx, ln)), m.group(0))
                return cls, meaning, line.strip()[:200], stage
    if returncode == 137:
        return "OOM", "container or tool killed (exit 137)", "", stage
    if returncode in (125, 126, 127):
        return "DOCKER_LAUNCH", "docker_shell could not start (e.g. the /tmp/.docker.xauth race)", "", stage
    return "UNKNOWN", "unrecognised failure", (errors[-1].strip()[:200] if errors else ""), stage


# Failures that make every further launch pointless.
HALT_ALL = {"DOCKER_DOWN", "DISK_FULL"}

GPL_STEPS = ("1.02", "1.01")        # platform default 1.05, valid 1.00-1.20
GAP_PROBES = (5, 15)                # um above the series gap


def next_action(cls, history):
    """history: classes of this point's earlier failed attempts (not this one).

    Returns (action, argument):
      ("retry", {})                  same configuration again
      ("retry", {"make": [...]})     with extra make variables (top level only)
      ("retry", {"cores": 2})        with fewer threads
      ("probe_gap", GAP_PROBES)      find out which gap legalizes, then stop
      ("stop", reason)
    """
    n = history.count(cls)
    if cls in ("DOCKER_LAUNCH", "CRASH"):
        return ("retry", {}) if n < (2 if cls == "DOCKER_LAUNCH" else 1) else ("stop", "repeated " + cls)
    if cls == "OOM":
        return ("retry", {"cores": 2}) if n < 1 else ("stop", "out of memory twice")
    if cls == "GPL_DIVERGE":
        if n < len(GPL_STEPS):
            return ("retry", {"make": ["MAX_PLACE_STEP_COEF=" + GPL_STEPS[n]]})
        return ("stop", "still diverges at the smallest placer step")
    if cls == "DPL_ILLEGAL":
        return ("probe_gap", GAP_PROBES)
    reasons = {
        "MACRO_FIT": "geometry: the block doesn't fit in this separation (drop the point or change the floorplan)",
        "PIN_CAPACITY": "block config: needs a wider block edge (CORE_ASPECT_RATIO), which re-hardens the series",
        "PDN": "power grid: needs a PDN_TCL look",
        "CTS": "clock tree: needs a decision (long-distance CTS settings)",
        "CONGESTION": "routing congestion: needs a look at the congestion map",
        "ROUTE": "detailed route: needs a look",
        "TIMEOUT": "wall-time limit: raise it in scan.py or investigate a hang",
        "BLOCK_BUILD": "block build failed: look at the block's logs (e.g. its size or shape)",
    }
    return ("stop", reasons.get(cls, "no automatic rule for " + cls))
