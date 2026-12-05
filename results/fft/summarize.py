#!/usr/bin/env python3
"""FFT study summary: summary.csv and figures from runs/<variant>.json.

  PYTHONPATH=<dir with matplotlib> python3 nmc-study/results/fft/summarize.py
  (from flow/; the CSV is written even without matplotlib)

Outputs (next to this script):
  summary.csv                         one row per layout
  figures/fft_energy_vs_separation.png  total and top-level data energy per FFT
  figures/fft_energy_breakdown.png      stacked energy per FFT by part, every layout
  figures/fft_layouts_s<sep>.png        F0 / F2 / F3 layouts side by side

Colors: the dataviz reference palette in its fixed order (variants use the
first three slots, which validate in every pairing; the breakdown uses slots
1-7 in order, validated for adjacent pairs). The layout montage keeps
OpenROAD's own highlight colors so it matches the per-run images.
"""
import csv
import glob
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = os.path.join(HERE, "runs")
FIGS = os.path.join(HERE, "figures")

PALETTE = ["#2a78d6", "#eb6834", "#1baf7a", "#eda100", "#e87ba4", "#008300", "#6250d6", "#e34948"]
VER_COLOR = {"f0": PALETTE[0], "f2": PALETTE[1], "f3": PALETTE[2]}
VER_LABEL = {"f0": "F0: all logic on CPU side (A)",
             "f2": "F2: add/sub near memory, multiplier far",
             "f3": "F3: whole engine near memory (B)"}
CPU_BLOCKS = {"fft_cpu_side_f0", "fft_cpu_side_f2", "fft_cpu_stub",
              "fft_cpu_side_i0", "fft_cpu_side_i2", "fft_cpu_ibex"}
NEAR_BLOCKS = {"fft_p0_station", "fft_near_f2", "fft_near_f3", "fft_wr_station", "fft_rd_station", "fft_rq_station", "fft_cmd_station"}
GROUPS = ["read data", "read request", "write", "multiplier", "command", "done", "cpu port 0", "host I/O", "other"]
INK, MUTED, GRID = "#1f2328", "#59636e", "#d8dee4"


def load():
    runs = []
    for p in sorted(glob.glob(os.path.join(RUNS, "*.json"))):
        if p.endswith("_check.json"):
            continue
        d = json.load(open(p))
        m = re.match(r"(f[023])_s(\d+)(?:_g(\d+))?$", d["variant"])
        if not m:
            continue
        d["sep"] = int(m.group(2))
        d["gap"] = int(m.group(3)) if m.group(3) else None
        runs.append(d)
    return runs


def block_energy(d, which):
    return sum(v for k, v in d["energy_per_fft_nJ"].items()
               if k.startswith("block_") and k[len("block_"):] in which)


def group_energy(d, g):
    return d["energy_per_fft_nJ"].get(f"group_{g}", 0.0)


def timing(d, group, check="max"):
    for r in d["timing"]:
        if r["group"] == group and r["check"] == check:
            return float(r["slack"])
    return None


def row(d):
    e = d["energy_per_fft_nJ"]
    top = d["metrics"].get("top", {})
    r = {
        "variant": d["variant"], "ver": d["ver"], "sep_um": d["sep"], "gap_um": d["gap"],
        "cycles_per_fft": d["loop_cycles_per_fft"], "fft_time_ns": d["loop_cycles_per_fft"] * d["period_ns"],
        "E_total_excl_sram_nJ": round(e["total_excl_sram"], 4),
        "E_top_data_nJ": round(e["top_data"], 4),
        "E_clock_tree_nJ": round(e["clock_tree"], 4),
        "E_leakage_nJ": round(e["leakage"], 4),
        "E_blocks_nJ": round(e["blocks"], 4),
        "E_block_cpu_side_nJ": round(block_energy(d, CPU_BLOCKS), 4),
        "E_block_near_nJ": round(block_energy(d, NEAR_BLOCKS), 4),
        "E_sram_nJ": round(e["sram"], 4),
    }
    for g in GROUPS:
        k = g.replace(" ", "_").replace("/", "")
        r[f"E_{k}_nJ"] = round(group_energy(d, g), 4)
        r[f"len_{k}_mm"] = round(d["groups"].get(g, {}).get("length_um", 0.0) / 1e3, 3)
    for g in ("read_data", "read_data_st", "read_req", "read_req_st", "write", "eng_write", "mul_out", "mul_back", "command", "command_st", "done", "done_st",
              "cpu_port0", "cpu_readback"):
        r[f"slack_{g}_ns"] = timing(d, g)
    r["wns_setup_ns"] = top.get("timing__setup__ws")
    r["wns_hold_ns"] = top.get("timing__hold__ws")
    r["xcheck_mismatch"] = d["crosscheck"]["worst_activity_mismatch"]
    return r


def write_csv(runs):
    rows = [row(d) for d in sorted(runs, key=lambda d: (d["ver"], d["sep"], d["gap"] or 0))]
    if not rows:
        return rows
    with open(os.path.join(HERE, "summary.csv"), "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(rows[0]))
        w.writeheader()
        w.writerows(rows)
    return rows


def style(ax):
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    for s in ("left", "bottom"):
        ax.spines[s].set_color(MUTED)
    ax.tick_params(colors=MUTED, labelcolor=INK, labelsize=9)
    ax.grid(axis="y", color=GRID, lw=0.6)
    ax.set_axisbelow(True)


def figures(runs, plt):
    os.makedirs(FIGS, exist_ok=True)
    seps = sorted({d["sep"] for d in runs})

    def sel(ver):
        return sorted([d for d in runs if d["ver"] == ver and (d["gap"] in (None, 20))], key=lambda d: d["sep"])

    # 1. energy vs separation: total (left) and top-level data (right), shared x.
    fig, axes = plt.subplots(1, 2, figsize=(10, 4.2))
    for ax, key, title in ((axes[0], "total_excl_sram", "Energy per FFT, excl. SRAM"),
                           (axes[1], "top_data", "Top-level wires + repeaters per FFT")):
        style(ax)
        for ver in ("f0", "f2", "f3"):
            pts = sel(ver)
            if not pts:
                continue
            xs = [d["sep"] for d in pts]
            ys = [d["energy_per_fft_nJ"][key] for d in pts]
            ax.plot(xs, ys, "-o", color=VER_COLOR[ver], lw=2, ms=8, mec="white", mew=2,
                    label=VER_LABEL[ver], zorder=3)
            ax.annotate(f"{ys[-1]:.1f}", (xs[-1], ys[-1]), xytext=(8, 0), textcoords="offset points",
                        va="center", fontsize=8, color=INK)
        ax.set_xticks(seps)
        ax.set_xlabel("CPU side to SRAM separation (um)", color=INK, fontsize=9)
        ax.set_ylabel("nJ per FFT", color=INK, fontsize=9)
        ax.set_title(title, color=INK, fontsize=10, loc="left")
        ax.set_ylim(bottom=0)
        ax.margins(x=0.12)
    handles, labels = axes[0].get_legend_handles_labels()
    fig.legend(handles, labels, loc="lower center", ncol=3, frameon=False, fontsize=8.5, labelcolor=INK)
    fig.tight_layout(rect=(0, 0.08, 1, 1))
    fig.savefig(os.path.join(FIGS, "fft_energy_vs_separation.png"), dpi=150)
    plt.close(fig)

    # 2. breakdown: stacked bars, every layout (grouped by separation).
    parts = [("CPU-side block", lambda d: block_energy(d, CPU_BLOCKS)),
             ("near-memory block", lambda d: block_energy(d, NEAR_BLOCKS)),
             ("read data + request", lambda d: group_energy(d, "read data") + group_energy(d, "read request")),
             ("writes", lambda d: group_energy(d, "write")),
             ("multiplier traffic", lambda d: group_energy(d, "multiplier")),
             ("other top-level nets", lambda d: sum(group_energy(d, g) for g in
                                                     ("command", "done", "cpu port 0", "host I/O", "other"))
              + d["energy_per_fft_nJ"]["leakage"]),
             ("top-level clock tree", lambda d: d["energy_per_fft_nJ"]["clock_tree"])]
    cfgs = [d for sep in seps for ver in ("f0", "f2", "f3") for d in sel(ver) if d["sep"] == sep]
    if cfgs:
        fig, ax = plt.subplots(figsize=(max(8, 0.75 * len(cfgs) + 2.5), 4.8))
        style(ax)
        xs, labels, x = [], [], 0.0
        prev_sep = None
        for d in cfgs:
            if prev_sep is not None and d["sep"] != prev_sep:
                x += 0.6
            xs.append(x)
            labels.append(f"{d['ver'].upper()}\n{d['sep']}")
            prev_sep = d["sep"]
            x += 1.0
        bottom = [0.0] * len(cfgs)
        for i, (name, f) in enumerate(parts):
            vals = [f(d) for d in cfgs]
            ax.bar(xs, vals, bottom=bottom, width=0.72, color=PALETTE[i], label=name,
                   edgecolor="white", linewidth=2)
            bottom = [b + v for b, v in zip(bottom, vals)]
        for xx, tot in zip(xs, bottom):
            ax.annotate(f"{tot:.0f}", (xx, tot), xytext=(0, 3), textcoords="offset points",
                        ha="center", fontsize=8, color=INK)
        ax.set_xticks(xs)
        ax.set_xticklabels(labels, fontsize=8)
        ax.set_xlabel("variant / separation (um)", color=INK, fontsize=9)
        ax.set_ylabel("nJ per FFT (excl. SRAM)", color=INK, fontsize=9)
        ax.set_title("Energy per FFT by part", color=INK, fontsize=10, loc="left")
        ax.legend(loc="upper left", bbox_to_anchor=(1.0, 1.0), frameon=False, fontsize=8.5, labelcolor=INK)
        fig.tight_layout()
        fig.savefig(os.path.join(FIGS, "fft_energy_breakdown.png"), dpi=150)
        plt.close(fig)

    # 3. layout montage per separation, OpenROAD highlight colors.
    from matplotlib.patches import Patch
    import matplotlib.image as mpimg
    legend = [Patch(color=c, label=n) for n, c in (
        ("read data", "#00ff00"), ("read request", "#ffff00"), ("command", "#00ffff"), ("done", "#ff00ff"),
        ("writes", "#ff0000"), ("multiplier (F2)", "#008000"), ("CPU port 0", "#800080"))]
    for sep in seps:
        cfg = [d for ver in ("f0", "f2", "f3") for d in sel(ver) if d["sep"] == sep]
        imgs = [(d, os.path.join(RUNS, f"{d['variant']}_layout.png")) for d in cfg]
        imgs = [(d, p) for d, p in imgs if os.path.exists(p)]
        if not imgs:
            continue
        fig, axes = plt.subplots(1, len(imgs), figsize=(4 * len(imgs), 7.4), facecolor="black")
        axes = axes if len(imgs) > 1 else [axes]
        for ax, (d, p) in zip(axes, imgs):
            ax.imshow(mpimg.imread(p))
            ax.set_axis_off()
            ax.set_title(f"{d['ver'].upper()}  {d['energy_per_fft_nJ']['total_excl_sram']:.1f} nJ/FFT",
                         color="white", fontsize=10)
        fig.legend(handles=legend, loc="lower center", ncol=4, facecolor="black", labelcolor="white",
                   edgecolor="black", fontsize=8.5)
        fig.suptitle(f"FFT layouts, CPU side {sep} um from the SRAM", color="white", fontsize=11)
        fig.tight_layout(rect=(0, 0.07, 1, 0.97))
        fig.savefig(os.path.join(FIGS, f"fft_layouts_s{sep}.png"), dpi=150, facecolor="black")
        plt.close(fig)


def main():
    runs = load()
    rows = write_csv(runs)
    print(f"summary.csv: {len(rows)} layouts")
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("matplotlib not found: skipping figures (see the docstring)")
        return 0
    figures(runs, plt)
    print(f"figures in {FIGS}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
