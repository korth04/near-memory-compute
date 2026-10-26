#!/usr/bin/env python3
"""Collect every analyzed layout into one table and draw the study figures.

Input:  runs/<variant>_<op>.json   (analyze_variant.sh, one per layout and op)
Output: summary.csv                one row per layout and op
        figures/*.png              (needs matplotlib)

  python3 nmc-study/results/summarize.py        (from flow/, or anywhere)

Variant names encode the configuration: a_s<sep>_n<stations>,
b_s<sep>_g<gap>_n<stations>.
"""
import csv
import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
VDD = 1.8
# Platform wire capacitance used by ORFS before extraction (setRC.tcl, pF/um).
# The first-order model uses it; the tool numbers come from OpenRCX instead.
C_UM = {"met2": 1.36233e-16, "met3": 2.14962e-16, "met4": 1.48128e-16, "met5": 1.54087e-16}
LINK = ("read data", "read request", "command", "result")


def load():
    runs = []
    for p in sorted(glob.glob(os.path.join(HERE, "runs", "*_max.json")) + glob.glob(os.path.join(HERE, "runs", "*_sum.json"))):
        d = json.load(open(p))
        m = re.match(r"([ab])_s(\d+)(?:_g(\d+))?_n(\d+)", d["variant"])
        d["sep"] = int(m.group(2))
        d["gap"] = int(m.group(3)) if m.group(3) else None
        d["stations"] = int(m.group(4))
        runs.append(d)
    return runs


def timing_row(d, group, check="max"):
    for r in d["timing"]:
        if r["group"] == group and r["check"] == check:
            return r
    return None


def row(d):
    e = d["energy_per_scan_nJ"]
    per_scan = d["period_ns"] * 1e-9 * d["cycles_per_scan"]
    out = {
        "variant": d["variant"], "ver": d["ver"].upper(), "op": d["op"],
        "sep_um": d["sep"], "gap_um": d["gap"] if d["gap"] is not None else "",
        "stations": d["stations"],
        "cycles_per_scan": round(d["cycles_per_scan"], 2),
        "scan_time_ns": round(per_scan * 1e9, 1),
        "E_total_excl_sram_nJ": round(e["total_excl_sram"], 4),
        "E_top_data_nJ": round(e["top_data"], 4),
        "E_clock_tree_nJ": round(e["clock_tree"], 4),
        "E_leakage_nJ": round(e["leakage"], 5),
        "E_blocks_nJ": round(e["blocks"], 4),
        "E_sram_nJ": round(e["sram"], 4),
    }
    for b, x in d["blocks"].items():
        out[f"E_block_{b}_nJ"] = round(x["total"]["total"] * per_scan * 1e9, 4)
    for gname, g in d["groups"].items():
        key = gname.replace(" ", "_").replace("/", "")
        tot = g.get("sw_wire", 0) + g.get("sw_pin", 0) + g.get("internal", 0)
        out[f"E_{key}_nJ"] = round(tot * per_scan * 1e9, 4)
        out[f"len_{key}_mm"] = round(g.get("length_um", 0) / 1e3, 3)
    for grp in ("read_data", "read_data_cap", "read_req", "write", "command", "result"):
        r = timing_row(d, grp)
        if r:
            out[f"slack_{grp}_ns"] = round(float(r["slack"]), 3)
    top = d["metrics"].get("top", {})
    out["wns_setup_ns"] = top.get("timing__setup__ws", "")
    out["wns_hold_ns"] = top.get("timing__hold__ws", "")
    out["repair_buffers"] = top.get("design__instance__count__class:timing_repair_buffer", "")
    out["repair_buffer_area_um2"] = top.get("design__instance__area__class:timing_repair_buffer", "")
    out["xcheck_mismatch"] = d["crosscheck"]["worst_activity_mismatch"]
    return out


def write_csv(runs):
    rows = [row(d) for d in runs]
    keys = []
    for r in rows:
        for k in r:
            if k not in keys:
                keys.append(k)
    with open(os.path.join(HERE, "summary.csv"), "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=keys)
        w.writeheader()
        w.writerows(rows)
    return rows


def figures(runs):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("matplotlib not found: summary.csv written, figures skipped")
        return
    fig_dir = os.path.join(HERE, "figures")
    os.makedirs(fig_dir, exist_ok=True)
    col = {"A": "#c0504d", "B": "#4f81bd"}

    def sel(ver, op, gap=20):
        r = [d for d in runs if d["ver"] == ver and d["op"] == op and (ver == "a" or d["gap"] == gap)]
        return sorted(r, key=lambda d: d["sep"])

    # 1. Total energy per scan (excl. SRAM) vs separation, both ops.
    fig, ax = plt.subplots(figsize=(6, 4))
    for ver in ("a", "b"):
        for op, ls in (("max", "-"), ("sum", "--")):
            r = sel(ver, op)
            if r:
                ax.plot([d["sep"] for d in r], [d["energy_per_scan_nJ"]["total_excl_sram"] for d in r],
                        ls, marker="o", color=col[ver.upper()], label=f"{ver.upper()} {op}")
    ax.set_xlabel("CPU-to-SRAM separation (um)")
    ax.set_ylabel("energy per 256-word scan (nJ), excl. SRAM")
    ax.set_ylim(bottom=0)
    ax.grid(alpha=0.3)
    ax.legend()
    fig.tight_layout()
    fig.savefig(os.path.join(fig_dir, "energy_vs_separation.png"), dpi=150)
    plt.close(fig)

    # 2. Breakdown per configuration (max op).
    parts = [("read data", "#c0504d"), ("read request", "#e6a0a0"), ("command", "#9bbb59"),
             ("result", "#c3d69b"), ("write", "#cccccc"), ("host I/O", "#eeeeee"),
             ("clock tree", "#8064a2"), ("leakage", "#000000")]
    cfgs = [d for d in runs if d["op"] == "max" and (d["ver"] == "a" or d["gap"] == 20)]
    cfgs.sort(key=lambda d: (d["sep"], d["ver"]))
    if cfgs:
        fig, (ax, ax2) = plt.subplots(1, 2, figsize=(max(9, 1.4 * len(cfgs) + 4), 4.8),
                                      gridspec_kw={"width_ratios": [1, 1]})
        x = range(len(cfgs))
        bottom = [0.0] * len(cfgs)
        bottom2 = [0.0] * len(cfgs)
        blocks_seen = []
        for d in cfgs:
            for b in d["blocks"]:
                if b not in blocks_seen:
                    blocks_seen.append(b)
        bcol = {"cpu_side_a": "#f79646", "cpu_stub": "#fac090", "reduce_engine": "#4bacc6",
                "rd_capture": "#b7dde8", "link_station": "#dddddd"}
        series = [(f"block {b}", bcol.get(b, "#999999"),
                   [d["blocks"].get(b, {}).get("total", {}).get("total", 0) * d["period_ns"] * 1e-9
                    * d["cycles_per_scan"] * 1e9 for d in cfgs]) for b in blocks_seen]
        for name, c in parts:
            vals = []
            for d in cfgs:
                per_scan = d["period_ns"] * 1e-9 * d["cycles_per_scan"]
                if name == "clock tree":
                    vals.append(d["clock_tree_W"] * per_scan * 1e9)
                elif name == "leakage":
                    vals.append(d["leakage_W"] * per_scan * 1e9)
                else:
                    g = d["groups"].get(name, {})
                    vals.append((g.get("sw_wire", 0) + g.get("sw_pin", 0) + g.get("internal", 0)) * per_scan * 1e9)
            series.append((f"top: {name}", c, vals))
        for name, c, vals in series:
            if max(vals) <= 1e-3:
                continue
            ax.bar(x, vals, bottom=bottom, color=c, label=name, edgecolor="white", linewidth=0.5)
            bottom = [b + v for b, v in zip(bottom, vals)]
            if name.startswith("top:"):
                ax2.bar(x, vals, bottom=bottom2, color=c, edgecolor="white", linewidth=0.5)
                bottom2 = [b + v for b, v in zip(bottom2, vals)]
        labels = [f"{d['ver'].upper()}\n{d['sep']}um" + ("\n+capture" if d["stations"] else "") for d in cfgs]
        for a_ in (ax, ax2):
            a_.set_xticks(list(x))
            a_.set_xticklabels(labels, fontsize=8)
            a_.grid(axis="y", alpha=0.3)
        ax.set_ylabel("energy per scan (nJ), max op, excl. SRAM")
        ax.set_title("everything (blocks + top level)", fontsize=10)
        ax2.set_title("top level only: what distance changes", fontsize=10)
        fig.legend(fontsize=8, loc="center right")
        fig.tight_layout(rect=(0, 0, 0.83, 1))
        fig.savefig(os.path.join(fig_dir, "energy_breakdown.png"), dpi=150)
        plt.close(fig)

    # 3. Read-data path timing vs separation (setup, worst path of the
    # half-cycle hop out of the SRAM). Layouts with the capture register are a
    # separate series: there the hop ends at the capture block next to the
    # SRAM, and the long wire gets a full cycle (read_data_cap).
    fig, ax = plt.subplots(figsize=(7, 4.2))
    for ver in ("a", "b"):
        for st, mk, lab in ((0, "o", ""), (1, "D", " + capture (hop ends at the SRAM)")):
            r = [d for d in sel(ver, "max") if d["stations"] == st]
            xs, wire, slack = [], [], []
            for d in r:
                t = timing_row(d, "read_data")
                if t:
                    xs.append(d["sep"])
                    wire.append(float(t["wire_delay"]))
                    slack.append(float(t["slack"]))
            if xs:
                ax.plot(xs, wire, "-" + mk, color=col[ver.upper()], label=f"{ver.upper()}{lab}: wire + repeater delay")
                ax.plot(xs, slack, ":" + mk, color=col[ver.upper()], mfc="white", label=f"{ver.upper()}{lab}: setup slack")
    ax.axhline(0, color="k", lw=0.8)
    ax.set_xlabel("CPU-to-SRAM separation (um)")
    ax.set_ylabel("ns (half-cycle read hop, 4 ns clock)")
    ax.set_ylim(bottom=-0.1)
    ax.grid(alpha=0.3)
    ax.legend(fontsize=7, loc="lower right")
    fig.tight_layout()
    fig.savefig(os.path.join(fig_dir, "read_path_timing.png"), dpi=150)
    plt.close(fig)

    # 4. B engine-gap sweep at 1000 um separation, with A as reference.
    gaps = sorted([d for d in runs if d["ver"] == "b" and d["sep"] == 1000 and d["op"] == "max"],
                  key=lambda d: d["gap"])
    a_ref = [d for d in runs if d["ver"] == "a" and d["sep"] == 1000 and d["op"] == "max"]
    if len(gaps) > 1:
        fig, ax = plt.subplots(figsize=(6, 4))
        ax.plot([d["gap"] for d in gaps], [d["energy_per_scan_nJ"]["total_excl_sram"] for d in gaps],
                "-o", color=col["B"], label="B total excl. SRAM")
        ax.plot([d["gap"] for d in gaps], [d["energy_per_scan_nJ"]["top_data"] for d in gaps],
                "--o", color=col["B"], label="B top-level data nets")
        if a_ref:
            ax.axhline(a_ref[0]["energy_per_scan_nJ"]["total_excl_sram"], color=col["A"], label="A total excl. SRAM")
            ax.axhline(a_ref[0]["energy_per_scan_nJ"]["top_data"], color=col["A"], ls="--", label="A top-level data nets")
        ax.set_xlabel("engine distance from SRAM (um), CPU at 1000 um")
        ax.set_ylabel("energy per scan (nJ), max op")
        ax.set_ylim(bottom=0)
        ax.grid(alpha=0.3)
        ax.legend(fontsize=8)
        fig.tight_layout()
        fig.savefig(os.path.join(fig_dir, "engine_gap_sweep.png"), dpi=150)
        plt.close(fig)

    # 5. First-order wire model vs extracted wire capacitance energy.
    fig, ax = plt.subplots(figsize=(5, 5))
    lo = hi = None
    for d in runs:
        if d["op"] != "max":
            continue
        for gname, g in d["groups"].items():
            if gname not in LINK + ("write",) or g.get("length_um", 0) < 1:
                continue
            per_scan = d["period_ns"] * 1e-9 * d["cycles_per_scan"]
            tool = g["sw_wire"] * per_scan * 1e9
            model = 0.5 * VDD ** 2 * C_UM["met4"] * g["act_len"] / (d["period_ns"] * 1e-9) * per_scan * 1e9
            ax.scatter(model, tool, color=col[d["ver"].upper()], s=14)
            lo = min(x for x in (lo, model, tool) if x is not None)
            hi = max(x for x in (hi, model, tool) if x is not None)
    if lo is not None:
        ax.plot([lo, hi], [lo, hi], "k--", lw=0.8, label="model = tool")
        ax.set_xscale("log")
        ax.set_yscale("log")
        ax.set_xlabel("model: 1/2 V^2 x 0.148 fF/um x sum(a x L) (nJ/scan)")
        ax.set_ylabel("tool: 1/2 V^2 x C_wire(OpenRCX) x a (nJ/scan)")
        ax.legend()
        ax.grid(alpha=0.3, which="both")
        fig.tight_layout()
        fig.savefig(os.path.join(fig_dir, "model_vs_tool.png"), dpi=150)
    plt.close(fig)
    # 6. Layouts, A above B per separation, crossing nets highlighted.
    import matplotlib.image as mpimg
    from matplotlib.patches import Patch
    legend = [Patch(color=c, label=n) for n, c in (("read data", "#00ff00"), ("read request", "#ffff00"),
                                                    ("command", "#00ffff"), ("result", "#ff00ff"),
                                                    ("write", "#ff0000"))]
    seps = sorted({d["sep"] for d in runs})
    for sep in seps:
        pair = []
        for ver in ("a", "b"):
            r = [d for d in runs if d["ver"] == ver and d["sep"] == sep and d["op"] == "max"
                 and (ver == "a" or d["gap"] == 20)]
            if r:
                p = os.path.join(HERE, "runs", f"{r[0]['variant']}_layout.png")
                if os.path.exists(p):
                    pair.append((r[0], p))
        if len(pair) != 2:
            continue
        fig, axes = plt.subplots(1, 2, figsize=(9, 7.6), facecolor="black")
        for ax, (d, p) in zip(axes, pair):
            ax.imshow(mpimg.imread(p))
            ax.set_title(f"{d['ver'].upper()}, {sep} um, {d['stations']} station(s)\n"
                         f"{d['energy_per_scan_nJ']['total_excl_sram']:.2f} nJ/scan excl. SRAM",
                         color="white", fontsize=10)
            ax.axis("off")
        fig.legend(handles=legend, loc="lower center", ncol=5, facecolor="black", labelcolor="white",
                   edgecolor="black", fontsize=9)
        fig.tight_layout(rect=(0, 0.05, 1, 0.97))
        fig.savefig(os.path.join(fig_dir, f"layout_s{sep}.png"), dpi=150, facecolor="black")
        plt.close(fig)
    print(f"figures written to {fig_dir}")


def main():
    runs = load()
    if not runs:
        sys.exit("no runs/*.json yet")
    rows = write_csv(runs)
    print(f"summary.csv: {len(rows)} rows")
    figures(runs)


if __name__ == "__main__":
    main()
