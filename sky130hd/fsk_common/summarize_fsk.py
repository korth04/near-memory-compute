#!/usr/bin/env python3
"""results/fsk/runs/*.json (analyze.py output) -> results/fsk/summary.csv.

One row per analyzed layout: energy per FFT (nJ) by part, SRAM energy, cycles
per FFT, and the worst setup / hold slack on the crossing paths. Layouts that
were built but not analyzed have no row. Usage (from flow/): python3 <this file>
"""
import csv
import glob
import json
import os
import re

rows = []
for f in sorted(glob.glob("nmc-study/results/fsk/runs/*.json")):
    if f.endswith("_check.json"):
        continue
    d = json.load(open(f))
    e = d["energy_per_fft_nJ"]
    v = d["variant"]
    m = re.match(r"(\w\d)_s(\d+)(?:_g(\d+))?", v)
    setup = [float(t["slack"]) for t in d["timing"] if t["check"] == "max"]
    # FFT-loop crossings vs the host load / read-back paths (idle-time CPU access, not in the loop)
    host = ("cpu_port0", "cpu_readback")
    loop_setup = [float(t["slack"]) for t in d["timing"] if t["check"] == "max" and t["group"] not in host]
    host_setup = [float(t["slack"]) for t in d["timing"] if t["check"] == "max" and t["group"] in host]
    hold = [float(t["slack"]) for t in d["timing"] if t["check"] == "min"]
    chk = f.replace(".json", "_check.json")
    ok = json.load(open(chk))["problems"] == 0 if os.path.exists(chk) else ""
    rows.append({
        "variant": v, "ver": d["ver"], "sep_um": m.group(2) if m else "", "gap_um": m.group(3) or "",
        "period_ns": round(d["period_ns"], 2), "cycles_per_fft": round(d["loop_cycles_per_fft"]),
        "top_data_nJ": round(e["top_data"], 3), "clock_tree_nJ": round(e["clock_tree"], 3),
        "blocks_nJ": round(e["blocks"], 3), "total_excl_sram_nJ": round(e["total_excl_sram"], 3),
        "sram_nJ": round(e["sram"], 3),
        "crossing_setup_ns": min(setup) if setup else "",
        "loop_setup_ns": min(loop_setup) if loop_setup else "", "host_setup_ns": min(host_setup) if host_setup else "",
        "crossing_hold_ns": min(hold) if hold else "",
        "xcheck_mismatch": d["crosscheck"]["worst_activity_mismatch"], "fft_check_pass": ok})
if rows:
    with open("nmc-study/results/fsk/summary.csv", "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)
print(f"{len(rows)} layouts -> nmc-study/results/fsk/summary.csv")
