#!/usr/bin/env python3
"""Top-level power of a minmax design from simulation activity.

Combines net_power_data.csv (net capacitance and per-cell internal power at
activity 1.0, each tagged with the RTL signal it carries; written by
net_power_data.tcl) with toggle counts from the testbench VCD:

  switching  P = 1/2 * C * Vdd^2 * a / T     per net
  internal   P = P_int(a=1) * a               per buffer/inverter
  a = transitions per clock cycle of the signal, over the VCD window

Clock-tree power and leakage don't depend on data activity, so they come from
ORFS's own final report (6_finish.rpt). SRAM and hardened-block internals are
not included here: the SRAM's Liberty charges a fixed energy per clock edge,
and each block's power comes from its own run (power.tcl).

Usage (from flow/):
  python3 nmc-study/sky130hd/minmax_common/vcd_power.py \\
    results/sky130hd/minmax_a/base/net_power_data.csv \\
    nmc-study/src/minmax/tb/build/top_a/top_a_loop.vcd \\
    reports/sky130hd/minmax_a/base/6_finish.rpt
"""
import argparse
import csv
import re
import sys
from collections import defaultdict

VDD = 1.8
PERIOD = 1.6e-9  # must match constraint.sdc and the testbench clock
DUT_SCOPE = "tb_minmax.dut"

TIMESCALE_UNITS = {"s": 1.0, "ms": 1e-3, "us": 1e-6, "ns": 1e-9, "ps": 1e-12, "fs": 1e-15}


def parse_vcd(path, wanted_scopes):
    """Return (vars, toggles, t_first, t_last, timescale, done_rises).

    vars:    {(scope, name): (id, msb, lsb)} for variables in wanted_scopes
    toggles: {id: [count per bit, index = string position]} 0<->1 only
    """
    scope = []
    timescale = None
    vars_ = {}
    widths = {}
    in_timescale = False
    header_done = False
    prev = {}
    toggles = {}
    t_first = t_last = None
    done_id = None
    done_prev = None
    done_rises = 0

    with open(path) as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            if not header_done:
                if in_timescale or line.startswith("$timescale"):
                    m = re.search(r"(\d+)\s*(s|ms|us|ns|ps|fs)", line)
                    if m:
                        timescale = int(m.group(1)) * TIMESCALE_UNITS[m.group(2)]
                        in_timescale = False
                    else:
                        in_timescale = True
                    continue
                if line.startswith("$scope"):
                    scope.append(line.split()[2])
                elif line.startswith("$upscope"):
                    scope.pop()
                elif line.startswith("$var"):
                    f = line.split()
                    width, vid, name = int(f[2]), f[3], f[4]
                    msb, lsb = width - 1, 0
                    if len(f) > 5 and f[5].startswith("["):
                        r = re.match(r"\[(\d+)(?::(\d+))?\]", f[5])
                        msb = int(r.group(1))
                        lsb = int(r.group(2)) if r.group(2) is not None else msb
                    path_ = ".".join(scope)
                    widths[vid] = width
                    if path_ in wanted_scopes:
                        vars_[(path_, name)] = (vid, msb, lsb)
                        if path_ == DUT_SCOPE and name == "host_done":
                            done_id = vid
                elif line.startswith("$enddefinitions"):
                    header_done = True
                    ids = {v[0] for v in vars_.values()}
                    toggles = {i: [0] * widths[i] for i in ids}
                continue

            if line[0] == "#":
                t = int(line[1:])
                if t_first is None:
                    t_first = t
                t_last = t
                continue
            if line[0] == "$":  # $dumpvars, $end, $dumpoff, ...
                continue
            if line[0] in "bB":
                val, vid = line[1:].split()
            elif line[0] in "rR":
                continue
            else:
                val, vid = line[0], line[1:]
            if vid not in toggles:
                continue
            w = widths[vid]
            val = val.lower()
            if len(val) < w:
                pad = val[0] if val[0] in "xz" else "0"
                val = pad * (w - len(val)) + val
            old = prev.get(vid)
            if old is not None:
                cnt = toggles[vid]
                for i, (a, b) in enumerate(zip(old, val)):
                    if a != b and a in "01" and b in "01":
                        cnt[i] += 1
            prev[vid] = val
            if vid == done_id:
                if done_prev == "0" and val == "1":
                    done_rises += 1
                done_prev = val
    return vars_, toggles, t_first, t_last, timescale, done_rises


def identity_key(identity):
    """'u_cpu/sram_dout1[5]' -> ('tb_minmax.dut.u_cpu', 'sram_dout1', 5)."""
    m = re.match(r"(?:([^/]+)/)?([^/\[]+)(?:\[(\d+)\])?$", identity)
    if not m:
        raise ValueError(f"can't parse identity {identity!r}")
    inst, name, bit = m.groups()
    scope = DUT_SCOPE + ("." + inst if inst else "")
    return scope, name, int(bit) if bit is not None else 0


def group_of(name):
    """Group by the block-pin name a net was traced to. The engine's ports are
    sram_dout/sram_addr/sram_csb; cpu_side_a exposes them as sram_*1."""
    if name in ("sram_dout", "sram_dout1"):
        return "read data (SRAM dout1 -> engine)"
    if name in ("sram_addr", "sram_csb", "sram_addr1", "sram_csb1"):
        return "read address/select (engine -> SRAM)"
    if name.startswith("sram_") and name.endswith("0"):
        return "write port (CPU -> SRAM port 0)"
    if name.startswith("eng_") or name in ("start", "base_addr", "len_words", "done", "result", "busy"):
        return "command/result (CPU <-> engine)"
    if name.startswith("host_") or name in ("rst_n", "clk"):
        return "host pins (top-level I/O)"
    return "other"


def finish_report(path):
    """Clock group total and std-cell leakage from ORFS's report_power."""
    clock = leak = None
    with open(path) as fh:
        text = fh.read()
    block = text[text.find("finish report_power"):]
    for line in block.splitlines():
        f = line.split()
        if len(f) >= 5 and f[0] in ("Sequential", "Combinational", "Clock"):
            leak = (leak or 0.0) + float(f[3])
            if f[0] == "Clock":
                clock = float(f[4])
        if f and f[0] == "Total":
            break
    return clock, leak


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("csv")
    ap.add_argument("vcd")
    ap.add_argument("finish_rpt")
    args = ap.parse_args()

    rows = list(csv.DictReader(open(args.csv)))
    keys = {identity_key(r["identity"]) for r in rows if r["identity"]}
    scopes = {k[0] for k in keys} | {DUT_SCOPE}
    vars_, toggles, t0, t1, ts, scans = parse_vcd(args.vcd, scopes)
    window = (t1 - t0) * ts
    cycles = window / PERIOD

    def activity(identity):
        scope, name, bit = identity_key(identity)
        if (scope, name) not in vars_:
            raise KeyError(f"{scope}.{name} not in VCD")
        vid, msb, lsb = vars_[(scope, name)]
        width = len(toggles[vid])
        pos = (msb - bit) if msb >= lsb else (bit - msb)
        if not 0 <= pos < width:
            raise KeyError(f"bit {bit} out of range for {scope}.{name}")
        return toggles[vid][pos] / cycles

    sw = defaultdict(float)
    internal = defaultdict(float)
    cap = defaultdict(float)
    for r in rows:
        if not r["identity"]:
            continue
        a = activity(r["identity"])
        g = group_of(identity_key(r["identity"])[1])
        v = float(r["value"])
        if r["kind"] == "net":
            sw[g] += 0.5 * v * VDD * VDD * a / PERIOD
            cap[g] += v
        elif r["kind"] == "cell_int":
            internal[g] += v * a

    clock, leak = finish_report(args.finish_rpt)

    print(f"VCD window: {window * 1e6:.2f} us = {cycles:.0f} cycles of {PERIOD * 1e9:.1f} ns, "
          f"{scans} completed scans")
    print(f"{'group':40s} {'net cap':>10s} {'switching':>11s} {'internal':>11s} {'total':>11s}")
    tot_sw = tot_int = 0.0
    for g in sorted(set(sw) | set(internal)):
        tot_sw += sw[g]
        tot_int += internal[g]
        print(f"{g:40s} {cap[g] * 1e12:8.2f}pF {sw[g] * 1e6:9.2f}uW {internal[g] * 1e6:9.2f}uW "
              f"{(sw[g] + internal[g]) * 1e6:9.2f}uW")
    data = tot_sw + tot_int
    print(f"{'data nets + buffers':40s} {'':10s} {tot_sw * 1e6:9.2f}uW {tot_int * 1e6:9.2f}uW {data * 1e6:9.2f}uW")
    print(f"{'clock tree (ORFS report)':40s} {'':10s} {'':11s} {'':11s} {clock * 1e6:9.2f}uW")
    print(f"{'std-cell leakage (ORFS report)':40s} {'':10s} {'':11s} {'':11s} {leak * 1e6:9.2f}uW")
    top = data + clock + leak
    print(f"{'TOP-LEVEL TOTAL (excl. macros)':40s} {'':10s} {'':11s} {'':11s} {top * 1e6:9.2f}uW")
    if scans:
        print(f"energy per scan (top level, excl. macros): {top * window / scans * 1e9:.3f} nJ")


if __name__ == "__main__":
    sys.exit(main())
