#!/usr/bin/env python3
"""Energy per scan of one finished minmax layout, from gate-level activity.

Inputs (all produced by the flow; paths relative to flow/):
  results/sky130hd/<nick>/<variant>/net_power_data.csv   net_power_data.tcl
      per top-level signal net: total and pin capacitance (SPEF), routed
      length, and the RTL signal it carries; per top-level buffer/inverter:
      internal power at activity 1 and its output net
  nmc-study/src/minmax/tb/build/gls/<variant>/<op>_loop.vcd   make gls
      gate-level simulation of the routed netlists, loop-mode window only
      (back-to-back full scans), every net of the physical design
  results/sky130hd/<nick>/<variant>/top_power_default.rpt  net_power_data.tcl
      top-level report_power: clock-tree power (activity of a clock is
      exact), std-cell leakage, SRAM power (its Liberty: fixed energy per
      clock edge)
  logs/sky130hd/<nick>_<block>/<variant>/power_<op>.log   power.tcl per block
      each hardened block's power with every internal net annotated from
      the same gate-level VCD

Top-level data power, per net and per buffer (a = toggles per clock cycle,
counted on that exact net in the gate-level VCD):
  switching  P = 1/2 * C * Vdd^2 * a / T
  internal   P = P_int(a=1) * a

Cross-check: the activity of each net is also taken from the RTL signal it
carries (the block port it was traced to). In a zero-delay simulation the
two must agree exactly; any difference means a tracing or naming error.

Usage (from flow/):
  python3 nmc-study/sky130hd/minmax_common/analyze.py <a|b|is|ia|ib> <variant> <max|sum> [--json out.json]
"""
import argparse
import csv
import json
import os
import re
import sys
from collections import defaultdict

VDD = 1.8
DUT = "tb_minmax.dut"
TIMESCALE_UNITS = {"s": 1.0, "ms": 1e-3, "us": 1e-6, "ns": 1e-9, "ps": 1e-12, "fs": 1e-15}
BLOCKS = {"a": ["cpu_side_a", "rd_capture", "link_station"],
          "b": ["cpu_stub", "reduce_engine", "link_station"],
          "is": ["cpu_ibex", "rd_capture"],
          "ia": ["cpu_side_ia", "rd_capture"],
          "ib": ["cpu_ibex", "reduce_engine"]}


def parse_vcd(path, scopes):
    """Toggle counts (0<->1) per bit of every variable in `scopes`.

    Returns (toggles {(scope, bitname): count}, clk_rises, done_rises,
    window seconds). bitname is the net name as OpenROAD prints it:
    escaped names lose their backslash, vectors are split into name[i].
    """
    scope, vars_, widths = [], defaultdict(list), {}
    ts = None
    in_ts = header = False
    prev, cnt = {}, {}
    t0 = t1 = None
    t = None
    clk_id = done_id = None
    rises = {"clk": [], "host_done": []}
    with open(path) as fh:
        for line in fh:
            line = line.strip()
            if not line:
                continue
            if not header:
                if in_ts or line.startswith("$timescale"):
                    m = re.search(r"(\d+)\s*(s|ms|us|ns|ps|fs)", line)
                    in_ts = not m
                    if m:
                        ts = int(m.group(1)) * TIMESCALE_UNITS[m.group(2)]
                elif line.startswith("$scope"):
                    scope.append(line.split()[2])
                elif line.startswith("$upscope"):
                    scope.pop()
                elif line.startswith("$var"):
                    f = line.split()
                    width, vid, name = int(f[2]), f[3], f[4].lstrip("\\")
                    s = ".".join(scope)
                    if s not in scopes:
                        continue
                    widths[vid] = width
                    if len(f) > 5 and f[5].startswith("["):
                        r = re.match(r"\[(\d+)(?::(\d+))?\]", f[5])
                        msb = int(r.group(1))
                        lsb = int(r.group(2)) if r.group(2) is not None else msb
                        step = -1 if msb >= lsb else 1
                        bits = [f"{name}[{i}]" for i in range(msb, lsb + step, step)]
                    else:
                        bits = [name]
                    vars_[vid].append((s, bits))
                    if s == DUT and name == "clk":
                        clk_id = vid
                    if s == DUT and name == "host_done":
                        done_id = vid
                elif line.startswith("$enddefinitions"):
                    header = True
                    cnt = {v: [0] * widths[v] for v in vars_}
                continue
            c = line[0]
            if c == "#":
                t = int(line[1:])
                t0 = t if t0 is None else t0
                t1 = t
                continue
            if c == "$" or c in "rR":
                continue
            if c in "bB":
                val, vid = line[1:].split()
            else:
                val, vid = c, line[1:]
            if vid not in cnt:
                continue
            w = widths[vid]
            val = val.lower()
            if len(val) < w:
                val = (val[0] if val[0] in "xz" else "0") * (w - len(val)) + val
            old = prev.get(vid)
            if vid in (clk_id, done_id) and old == "0" and val == "1":
                rises["clk" if vid == clk_id else "host_done"].append(t)
            if old is not None:
                cc = cnt[vid]
                for i in range(w):
                    a, b = old[i], val[i]
                    if a != b and a in "01" and b in "01":
                        cc[i] += 1
            prev[vid] = val
    toggles = {}
    for vid, uses in vars_.items():
        for s, bits in uses:
            for i, b in enumerate(bits):
                toggles[(s, b)] = cnt[vid][i]
    # Steady-state scan period: clock rises between the first and last
    # host_done rise, divided by the scans in between.
    d = rises["host_done"]
    loop_cycles = None
    if len(d) >= 2:
        loop_cycles = sum(1 for c in rises["clk"] if d[0] < c <= d[-1]) / (len(d) - 1)
    return toggles, len(rises["clk"]), len(d), (t1 - t0) * ts, loop_cycles


def def_lengths(path):
    """Routed length (um) of every net in a DEF: sum of |dx|+|dy| between
    consecutive points of each ROUTED/NEW wire segment (vias add nothing;
    RECT patches are skipped)."""
    lengths = {}
    units = 1000.0
    in_nets = False
    name = None
    total = 0
    with open(path) as fh:
        text_iter = iter(fh)
        for line in text_iter:
            if not in_nets:
                m = re.match(r"\s*UNITS DISTANCE MICRONS (\d+)", line)
                if m:
                    units = float(m.group(1))
                if re.match(r"\s*NETS \d+", line):
                    in_nets = True
                continue
            if line.startswith("END NETS"):
                break
            s = line.strip()
            if s.startswith("- "):
                if name is not None:
                    lengths[name] = total / units
                name = s.split()[1].replace("\\", "")
                total = 0
            if "ROUTED" not in s and "NEW" not in s:
                continue
            s = re.sub(r"RECT\s*\([^)]*\)", "", s)
            pts = re.findall(r"\(\s*(\S+)\s+(\S+)(?:\s+\S+)?\s*\)", s)
            px = py = None
            for x, y in pts:
                x = px if x == "*" else int(x)
                y = py if y == "*" else int(y)
                if px is not None:
                    total += abs(x - px) + abs(y - py)
                px, py = x, y
    if name is not None:
        lengths[name] = total / units
    return lengths


def group_of(identity):
    """Functional group of a top-level net, from the block pin (or top-level
    port) it was traced to. Pin names are the RTL port names."""
    pin = identity.split("/")[-1]
    pin = re.sub(r"\[\d+\]$", "", pin)
    if pin in ("sram_dout", "sram_dout1", "rd_data_i", "rd_data_o"):
        return "read data"
    if pin in ("sram_addr", "sram_csb", "sram_addr1", "sram_csb1",
               "rd_req_i", "rd_req_o"):
        return "read request"
    if re.fullmatch(r"sram_\w+0", pin) or pin in ("wr_i", "wr_o"):
        return "write"
    if pin in ("eng_start", "eng_op", "eng_base", "eng_len", "start", "op",
               "base_addr", "len_words", "cmd_i", "cmd_o"):
        return "command"
    if pin in ("eng_done", "eng_result", "done", "result", "busy", "rsp_i", "rsp_o"):
        return "result"
    if pin.startswith("host_") or pin in ("rst_n", "rd_extra", "use_engine"):
        return "host I/O"
    return "other"


def finish_report(path):
    """Clock group total, std-cell leakage and macro (SRAM) total from the
    top-level report_power written by net_power_data.tcl (ORFS default
    activity; only activity-independent or exact parts are used)."""
    text = open(path).read()
    out = {"clock": None, "leakage": 0.0, "macro": None}
    for line in text.splitlines():
        f = line.split()
        if len(f) >= 5 and f[0] in ("Sequential", "Combinational", "Clock"):
            out["leakage"] += float(f[3])
            if f[0] == "Clock":
                out["clock"] = float(f[4])
        if len(f) >= 5 and f[0] == "Macro":
            out["macro"] = float(f[4])
        if f and f[0] == "Total":
            break
    return out


def block_power(path):
    """Total, group rows and annotation counts from a power.tcl log."""
    text = open(path).read()
    res = {"annotated": None, "unannotated": None}
    m = re.search(r"^vcd\s+(\d+)", text, re.M)
    if m:
        res["annotated"] = int(m.group(1))
    m = re.search(r"^unannotated\s+(\d+)", text, re.M)
    if m:
        res["unannotated"] = int(m.group(1))
    sect = text[text.find("==== power"):]
    for line in sect.splitlines():
        f = line.split()
        if len(f) >= 5 and f[0] in ("Sequential", "Combinational", "Clock", "Total"):
            res[f[0].lower()] = {"internal": float(f[1]), "switching": float(f[2]),
                                 "leakage": float(f[3]), "total": float(f[4])}
        if f and f[0] == "Total":
            break
    return res


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ver", choices=sorted(BLOCKS))
    ap.add_argument("variant")
    ap.add_argument("op", choices=["max", "sum"])
    ap.add_argument("--json")
    args = ap.parse_args()

    nick = f"minmax_{args.ver}"
    res = f"results/sky130hd/{nick}/{args.variant}"
    rows = list(csv.DictReader(open(f"{res}/net_power_data.csv")))
    lengths = def_lengths(f"{res}/6_final.def")
    vcd = f"nmc-study/src/minmax/tb/build/gls/{args.variant}/{args.op}_loop.vcd"

    scopes = {DUT} | {f"{DUT}.{r['identity'].split('/')[0]}" for r in rows if "/" in r["identity"]}
    toggles, cycles, scans, window, loop_cycles = parse_vcd(vcd, scopes)
    if not cycles or not scans:
        sys.exit(f"{vcd}: no clock cycles or no completed scans")
    period = window / cycles

    def act_net(net):
        k = (DUT, net)
        if k not in toggles:
            raise KeyError(f"net {net} not in VCD")
        return toggles[k] / cycles

    def act_identity(identity):
        if "/" in identity:
            inst, pin = identity.split("/", 1)
            k = (f"{DUT}.{inst}", pin)
        else:
            k = (DUT, identity)
        if k not in toggles:
            raise KeyError(f"{identity} not in VCD")
        return toggles[k] / cycles

    g = defaultdict(lambda: defaultdict(float))
    worst_mismatch = 0.0
    nets_checked = 0
    for r in rows:
        grp = group_of(r["identity"]) if r["identity"] else "other"
        a = act_net(r["net"])
        if r["identity"]:
            worst_mismatch = max(worst_mismatch, abs(a - act_identity(r["identity"])))
            nets_checked += 1
        v = float(r["value"])
        if r["kind"] == "net":
            cpin = float(r["pin_cap"])
            g[grp]["nets"] += 1
            g[grp]["cap_total"] += v
            g[grp]["cap_pin"] += cpin
            g[grp]["length_um"] += lengths.get(r["net"], 0.0)
            # sum of a * L (toggles/cycle x um): the first-order model input
            g[grp]["act_len"] += a * lengths.get(r["net"], 0.0)
            g[grp]["sw_wire"] += 0.5 * (v - cpin) * VDD ** 2 * a / period
            g[grp]["sw_pin"] += 0.5 * cpin * VDD ** 2 * a / period
            g[grp]["toggles_per_cycle"] += a
        else:
            g[grp]["cells"] += 1
            g[grp]["internal"] += v * a

    fin = finish_report(f"{res}/top_power_default.rpt")
    blocks = {}
    for b in BLOCKS[args.ver]:
        p = f"logs/sky130hd/{nick}_{b}/{args.variant}/power_{args.op}.log"
        if os.path.exists(p):
            blocks[b] = block_power(p)

    top_data = sum(x["sw_wire"] + x["sw_pin"] + x["internal"] for x in g.values())
    p_blocks = sum(x["total"]["total"] for x in blocks.values())
    p_total = top_data + fin["clock"] + fin["leakage"] + p_blocks
    e = window / scans  # seconds per scan

    def finish_metrics(nick_):
        p = f"logs/sky130hd/{nick_}/{args.variant}/6_report.json"
        if not os.path.exists(p):
            return {}
        return {k[len("finish__"):]: v for k, v in json.load(open(p)).items() if k.startswith("finish__")}

    timing = []
    tpath = f"{res}/timing.csv"
    if os.path.exists(tpath):
        for r in csv.DictReader(open(tpath)):
            nets = r.pop("nets").split(";")
            r["length_um"] = sum(lengths.get(n, 0.0) for n in nets)
            timing.append(r)

    out = {
        "ver": args.ver, "variant": args.variant, "op": args.op,
        "timing": timing,
        "metrics": {"top": finish_metrics(nick),
                    **{b: finish_metrics(f"{nick}_{b}") for b in blocks}},
        "period_ns": period * 1e9, "window_cycles": cycles, "scans": scans,
        "cycles_per_scan": cycles / scans,
        "loop_cycles_per_scan": loop_cycles,
        "groups": {k: dict(v) for k, v in g.items()},
        "top_data_W": top_data, "clock_tree_W": fin["clock"], "leakage_W": fin["leakage"],
        "blocks": blocks, "blocks_W": p_blocks, "sram_W": fin["macro"],
        "total_excl_sram_W": p_total,
        "energy_per_scan_nJ": {
            "top_data": top_data * e * 1e9, "clock_tree": fin["clock"] * e * 1e9,
            "leakage": fin["leakage"] * e * 1e9, "blocks": p_blocks * e * 1e9,
            "total_excl_sram": p_total * e * 1e9, "sram": fin["macro"] * e * 1e9,
        },
        "crosscheck": {"nets_checked": nets_checked, "worst_activity_mismatch": worst_mismatch},
    }

    print(f"{args.variant} op={args.op}: {cycles} cycles of {period * 1e9:.2f} ns, {scans} scans, "
          f"{cycles / scans:.1f} cycles/scan in the window, {loop_cycles} in steady state")
    print(f"{'group':14s} {'nets':>5s} {'length':>9s} {'C wire':>8s} {'C pin':>8s} {'a/net':>6s} "
          f"{'sw wire':>9s} {'sw pin':>9s} {'buf int':>9s} {'nJ/scan':>8s}")
    for k in sorted(g, key=lambda k: -(g[k]["sw_wire"] + g[k]["sw_pin"] + g[k]["internal"])):
        x = g[k]
        tot = x["sw_wire"] + x["sw_pin"] + x["internal"]
        print(f"{k:14s} {x['nets']:5.0f} {x['length_um'] / 1e3:7.2f}mm "
              f"{(x['cap_total'] - x['cap_pin']) * 1e12:6.2f}pF {x['cap_pin'] * 1e12:6.2f}pF "
              f"{x['toggles_per_cycle'] / max(x['nets'], 1):6.3f} "
              f"{x['sw_wire'] * 1e6:7.1f}uW {x['sw_pin'] * 1e6:7.1f}uW {x['internal'] * 1e6:7.1f}uW "
              f"{tot * e * 1e9:8.3f}")
    for name, val in (("top-level data", top_data), ("clock tree (top)", fin["clock"]),
                      ("leakage (top)", fin["leakage"])):
        print(f"{name:30s} {val * 1e6:9.1f} uW {val * e * 1e9:8.3f} nJ/scan")
    for b, x in blocks.items():
        print(f"{'block ' + b:30s} {x['total']['total'] * 1e6:9.1f} uW {x['total']['total'] * e * 1e9:8.3f} nJ/scan"
              f"   (annotated {x['annotated']}, unannotated {x['unannotated']})")
    print(f"{'TOTAL excl. SRAM':30s} {p_total * 1e6:9.1f} uW {p_total * e * 1e9:8.3f} nJ/scan")
    print(f"{'SRAM (Liberty, fixed/edge)':30s} {fin['macro'] * 1e6:9.1f} uW {fin['macro'] * e * 1e9:8.3f} nJ/scan")
    print(f"cross-check: {nets_checked} nets, worst |a_net - a_rtl| = {worst_mismatch:.2e} toggles/cycle")

    if args.json:
        with open(args.json, "w") as fh:
            json.dump(out, fh, indent=1)


if __name__ == "__main__":
    sys.exit(main())
