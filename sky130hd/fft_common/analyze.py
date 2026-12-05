#!/usr/bin/env python3
"""Energy per FFT of one finished FFT layout, from gate-level activity.

FFT version of minmax_common/analyze.py, which holds the method and the
parsers reused here (VCD toggle counting, DEF routed lengths, report_power
readers). Inputs (paths relative to flow/):
  results/sky130hd/fft_<v>/<variant>/net_power_data.csv    net_power_data.tcl
  results/sky130hd/fft_<v>/<variant>/top_power_default.rpt net_power_data.tcl
  results/sky130hd/fft_<v>/<variant>/6_final.def           routed lengths
  results/sky130hd/fft_<v>/<variant>/timing.csv            timing.tcl
  nmc-study/src/fft/tb/build/gls/<variant>/loop.vcd        make gls (4 FFTs)
  logs/sky130hd/fft_<v>_<block>/<variant>/power.log        power.tcl per block

Top-level data power, per net and per repeater (a = toggles per clock
cycle on that exact net in the gate-level VCD):
  switching  P = 1/2 * C * Vdd^2 * a / T      (C from the SPEF)
  internal   P = P_int(a=1) * a
Clock tree, top-level leakage and SRAM power come from the top-level
report_power (exact for a clock; the SRAM's Liberty has a fixed energy per
clock edge). Each hardened block: report_power with its own netlist
annotated from the same VCD.

Cross-check: each net's activity is also read from the RTL signal it
carries (the block pin it was traced to); in a zero-delay simulation they
must match exactly.

Usage (from flow/):
  python3 nmc-study/sky130hd/fft_common/analyze.py <f0|f2|f3> <variant> [--json out.json]
"""
import argparse
import csv
import importlib.util
import json
import os
import re
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "minmax_analyze", os.path.join(HERE, "..", "minmax_common", "analyze.py"))
mm = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(mm)
mm.DUT = "tb_fft.dut"   # parse_vcd finds clk and host_done under this scope
DUT = mm.DUT
VDD = mm.VDD

BLOCKS = {"f0": ["fft_cpu_side_f0", "fft_p0_station"],
          "f0st": ["fft_cpu_side_f0", "fft_p0_station", "fft_wr_station"],   # + read station: _n2
          "f2": ["fft_near_f2", "fft_cpu_side_f2"],
          "f3": ["fft_near_f3", "fft_cpu_stub"],
          "f3st": ["fft_near_f3", "fft_cpu_stub", "fft_cmd_station"],
          # in-place FFT on ibex (10 ns)
          "i0": ["fft_cpu_side_i0", "fft_p0_station"],
          "i2": ["fft_near_f2", "fft_cpu_side_i2"],
          "i3": ["fft_near_f3", "fft_cpu_ibex"]}


def group_of(identity):
    """Functional group of a top-level net, from the block pin (or top-level
    port) it was traced to (same groups as layout_image.tcl)."""
    pin = re.sub(r"\[\d+\]$", "", identity.split("/")[-1])
    if pin in ("sram_dout1", "sram_rd_data", "cpu_rd_data"):      # incl. fft_rd_station
        return "read data"
    if pin in ("sram_addr1", "sram_csb1", "cpu_rd_csb", "cpu_rd_addr"):
        return "read request"
    if pin in ("sram_dout0", "cpu_dout0", "cpu_csb0", "cpu_web0", "cpu_wmask0",
               "cpu_addr0", "cpu_din0"):
        return "cpu port 0"
    if pin in ("sram_csb0", "sram_web0", "sram_wmask0", "sram_addr0", "sram_din0",
               "eng_wr_en", "eng_wr_addr", "eng_wr_data",
               "sram_wr_en", "sram_wr_addr", "sram_wr_data"):             # fft_wr_station out
        return "write"
    if pin.startswith("mul_"):
        return "multiplier"
    if pin in ("eng_start", "eng_src", "eng_dst", "start", "src_base", "dst_base",
               "sram_start", "sram_src", "sram_dst"):                     # fft_cmd_station out
        return "command"
    if pin in ("eng_done", "done", "sram_done"):
        return "done"
    if pin.startswith("host_") or pin == "rst_n":
        return "host I/O"
    return "other"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ver", choices=["f0", "f0st", "f2", "f3", "f3st", "i0", "i2", "i3"])
    ap.add_argument("variant")
    ap.add_argument("--json")
    args = ap.parse_args()

    nick = f"fft_{args.ver}"
    res = f"results/sky130hd/{nick}/{args.variant}"
    rows = list(csv.DictReader(open(f"{res}/net_power_data.csv")))
    lengths = mm.def_lengths(f"{res}/6_final.def")
    vcd = f"nmc-study/src/fft/tb/build/gls/{args.variant}/loop.vcd"

    scopes = {DUT} | {f"{DUT}.{r['identity'].split('/')[0]}" for r in rows if "/" in r["identity"]}
    toggles, cycles, ffts, window, loop_cycles = mm.parse_vcd(vcd, scopes)
    if not cycles or not ffts:
        sys.exit(f"{vcd}: no clock cycles or no completed FFTs")
    period = window / cycles

    def act(scope, name):
        k = (scope, name)
        if k not in toggles:
            raise KeyError(f"{scope}.{name} not in VCD")
        return toggles[k] / cycles

    def act_identity(identity):
        if "/" in identity:
            inst, pin = identity.split("/", 1)
            return act(f"{DUT}.{inst}", pin)
        return act(DUT, identity)

    g = defaultdict(lambda: defaultdict(float))
    worst_mismatch = 0.0
    nets_checked = 0
    for r in rows:
        grp = group_of(r["identity"]) if r["identity"] else "other"
        a = act(DUT, r["net"])
        if r["identity"]:
            worst_mismatch = max(worst_mismatch, abs(a - act_identity(r["identity"])))
            nets_checked += 1
        v = float(r["value"])
        if r["kind"] == "net":
            cpin = float(r["pin_cap"])
            length = lengths.get(r["net"], 0.0)
            g[grp]["nets"] += 1
            g[grp]["cap_total"] += v
            g[grp]["cap_pin"] += cpin
            g[grp]["length_um"] += length
            g[grp]["act_len"] += a * length
            g[grp]["sw_wire"] += 0.5 * (v - cpin) * VDD ** 2 * a / period
            g[grp]["sw_pin"] += 0.5 * cpin * VDD ** 2 * a / period
            g[grp]["toggles_per_cycle"] += a
        else:
            g[grp]["cells"] += 1
            g[grp]["internal"] += v * a

    fin = mm.finish_report(f"{res}/top_power_default.rpt")
    blocks = {}
    names = BLOCKS[args.ver] + (["fft_rd_station", "fft_rq_station"] if args.ver == "f0st" and "_n2" in args.variant else [])
    for b in names:
        p = f"logs/sky130hd/{nick}_{b}/{args.variant}/power.log"
        if not os.path.exists(p):
            sys.exit(f"missing block power log {p} (run post.sh)")
        blocks[b] = mm.block_power(p)

    top_data = sum(x["sw_wire"] + x["sw_pin"] + x["internal"] for x in g.values())
    p_blocks = sum(x["total"]["total"] for x in blocks.values())
    p_total = top_data + fin["clock"] + fin["leakage"] + p_blocks
    e = window / ffts  # seconds per FFT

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
        "ver": args.ver, "variant": args.variant,
        "timing": timing,
        "metrics": {"top": finish_metrics(nick),
                    **{b: finish_metrics(f"{nick}_{b}") for b in blocks}},
        "period_ns": period * 1e9, "window_cycles": cycles, "ffts": ffts,
        "cycles_per_fft": cycles / ffts,
        "loop_cycles_per_fft": loop_cycles,
        "groups": {k: dict(v) for k, v in g.items()},
        "top_data_W": top_data, "clock_tree_W": fin["clock"], "leakage_W": fin["leakage"],
        "blocks": blocks, "blocks_W": p_blocks, "sram_W": fin["macro"],
        "total_excl_sram_W": p_total,
        "energy_per_fft_nJ": {
            "top_data": top_data * e * 1e9, "clock_tree": fin["clock"] * e * 1e9,
            "leakage": fin["leakage"] * e * 1e9, "blocks": p_blocks * e * 1e9,
            "total_excl_sram": p_total * e * 1e9, "sram": fin["macro"] * e * 1e9,
            **{f"group_{k}": (x["sw_wire"] + x["sw_pin"] + x["internal"]) * e * 1e9 for k, x in g.items()},
            **{f"block_{b}": x["total"]["total"] * e * 1e9 for b, x in blocks.items()},
        },
        "crosscheck": {"nets_checked": nets_checked, "worst_activity_mismatch": worst_mismatch},
    }

    print(f"{args.variant}: {cycles} cycles of {period * 1e9:.2f} ns, {ffts} FFTs, "
          f"{cycles / ffts:.1f} cycles/FFT in the window, {loop_cycles} in steady state")
    print(f"{'group':14s} {'nets':>5s} {'length':>9s} {'C wire':>8s} {'C pin':>8s} {'a/net':>6s} "
          f"{'sw wire':>9s} {'sw pin':>9s} {'buf int':>9s} {'nJ/FFT':>8s}")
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
        print(f"{name:30s} {val * 1e6:9.1f} uW {val * e * 1e9:8.3f} nJ/FFT")
    for b, x in blocks.items():
        print(f"{'block ' + b:30s} {x['total']['total'] * 1e6:9.1f} uW {x['total']['total'] * e * 1e9:8.3f} nJ/FFT"
              f"   (annotated {x['annotated']}, unannotated {x['unannotated']})")
    print(f"{'TOTAL excl. SRAM':30s} {p_total * 1e6:9.1f} uW {p_total * e * 1e9:8.3f} nJ/FFT")
    print(f"{'SRAM (Liberty, fixed/edge)':30s} {fin['macro'] * 1e6:9.1f} uW {fin['macro'] * e * 1e9:8.3f} nJ/FFT")
    print(f"cross-check: {nets_checked} nets, worst |a_net - a_rtl| = {worst_mismatch:.2e} toggles/cycle")

    if args.json:
        with open(args.json, "w") as fh:
            json.dump(out, fh, indent=1)


if __name__ == "__main__":
    sys.exit(main())
