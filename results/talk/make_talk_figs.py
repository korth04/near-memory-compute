#!/usr/bin/env python3
"""Figures for the 10-minute talk and the results pages.

  slide1_experiment.png   the three placements: Far / Split / Near
  slide2_pipeline.png     measurement pipeline strip
  slide2_layouts.png      routed ibex min/max Far (IA) and Near (IB) layouts at 1000 um, crossing nets coloured
  <set>_distance.png      energy that distance adds, per separation, one line per version
  <set>_saving.png        energy saved by the near-memory versions, excl. and incl. SRAM
  <set>_scale_4mm.png     stacked breakdown at 4 mm, incl. SRAM
  for <set> = minmax_stub, minmax_ibex, fft_stub, fft_ibex. Talking points: TALK_NOTES.md.

Data: results/scan/summary_{minmax,ibex,ibex_sw,fft,fft_ibex}.csv (max op for min/max),
results/runs/*_layout.png.
Run:  PYTHONPATH=~/nmc-pylib python3 results/talk/make_talk_figs.py
"""
import csv
import glob
import json
import os

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch, Rectangle
from matplotlib.lines import Line2D
import matplotlib.image as mpimg

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
OUT = HERE

# Reference palette (dataviz skill, light mode). Colour follows the role, on every page:
# CPU-side baseline = slot 1 blue, fully near memory = slot 2 orange.
C_BASE = "#257de0"
C_NEAR = "#f47230"
INK = "#191919"
INK2 = "#666666"
GRID = "#e7e7e7"
AXIS = "#c2c2c2"
# Stacked components (panel c)
C_BLOCK = "#6a4ce2"
C_WIRE = "#ee7fac"
C_CLK = "#f2a600"
C_SRAM = "#d6d6d6"

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "font.size": 13,
    "axes.edgecolor": AXIS,
    "axes.labelcolor": INK2,
    "xtick.color": INK2,
    "ytick.color": INK2,
    "axes.titlecolor": INK,
    "axes.spines.top": False,
    "axes.spines.right": False,
    "savefig.dpi": 200,
})


# ---------------------------------------------------------------- slide 1
def box(ax, x, y, w, h, text, fc, ec, fs=13, tc=INK, bold=False):
    ax.add_patch(FancyBboxPatch((x, y), w, h, boxstyle="round,pad=0,rounding_size=0.08",
                                fc=fc, ec=ec, lw=1.6))
    ax.text(x + w / 2, y + h / 2, text, ha="center", va="center", fontsize=fs, color=tc,
            weight="bold" if bold else "normal", linespacing=1.3)


def _arrow(ax, x, y0, y1, col, lw):
    ax.add_patch(FancyArrowPatch((x, y0), (x, y1), arrowstyle="-|>", mutation_scale=8 + 3 * lw,
                                 lw=lw, color=col, shrinkA=0, shrinkB=0))


def slide1():
    """Far / Split / Near: the same logic between a fixed SRAM and a fixed CPU-side block.
    Arrow thickness ~ traffic across the separation d. Commentary lives in TALK_NOTES.md."""
    panels = [("Far", C_BASE, "far"), ("Split", C_SPLIT, "split"), ("Near", C_NEAR, "near")]
    fig, axes = plt.subplots(1, 3, figsize=(13.33, 5.2))
    Y_SRAM_BOT, Y_SRAM_TOP, Y_CPU_BOT, Y_CPU_TOP = 0.3, 1.5, 6.1, 7.4
    for ax, (title, col, kind) in zip(axes, panels):
        ax.set_xlim(0, 10)
        ax.set_ylim(0, 8.6)
        ax.axis("off")
        ax.text(5, 8.55, title, ha="center", va="top", fontsize=17, weight="bold", color=col)

        box(ax, 0.4, Y_SRAM_BOT, 9.2, Y_SRAM_TOP - Y_SRAM_BOT, "SRAM", "#efefef", AXIS, fs=13)
        cpu_label = {"far": "CPU + compute engine", "split": "CPU + multiplier", "near": "CPU"}[kind]
        tint = {"far": "#dde9fa", "split": "#d6f3ec", "near": "#ffffff"}[kind]
        box(ax, 0.4, Y_CPU_BOT, 9.2, Y_CPU_TOP - Y_CPU_BOT, cpu_label, tint,
            col if kind != "near" else INK2, fs=13, bold=kind != "near")

        ax.annotate("", xy=(2.3, Y_SRAM_TOP), xytext=(2.3, Y_CPU_BOT),
                    arrowprops=dict(arrowstyle="<|-|>", color=INK2, lw=1.4, shrinkA=0, shrinkB=0,
                                    mutation_scale=12))
        ax.text(2.05, (Y_SRAM_TOP + Y_CPU_BOT) / 2, "d", ha="right", va="center", fontsize=15,
                color=INK2, style="italic")

        if kind == "far":
            for x in (4.0, 5.0, 6.0):
                _arrow(ax, x, Y_SRAM_TOP, Y_CPU_BOT, col, 3.0)
            for x in (7.0, 8.0):
                _arrow(ax, x, Y_CPU_BOT, Y_SRAM_TOP, col, 3.0)
        else:
            nb_bot, nb_h = Y_SRAM_TOP + 0.25, 1.3
            nb_top = nb_bot + nb_h
            box(ax, 3.3, nb_bot, 4.6, nb_h, "core" if kind == "split" else "compute engine",
                "#d6f3ec" if kind == "split" else "#fde6da", col, fs=13, bold=True)
            if kind == "split":
                for x in (4.6, 5.8):
                    _arrow(ax, x, nb_top, Y_CPU_BOT, col, 2.0)
                _arrow(ax, 7.0, Y_CPU_BOT, nb_top, col, 2.0)
            else:
                _arrow(ax, 5.0, nb_top, Y_CPU_BOT, INK2, 1.0)
                _arrow(ax, 6.4, Y_CPU_BOT, nb_top, INK2, 1.0)

    fig.subplots_adjust(left=0.01, right=0.99, top=0.98, bottom=0.02, wspace=0.08)
    fig.savefig(os.path.join(OUT, "slide1_experiment.png"))
    plt.close(fig)


# ---------------------------------------------------------------- slide 2
def slide2_pipeline():
    steps = [("RTL", "Verilator, Icarus"), ("Synthesis", "Yosys"), ("Place & route", "OpenROAD"),
             ("Extraction", "OpenRCX"), ("Gate-level\nsimulation", "Icarus"),
             ("Energy\nper net", "OpenSTA + scripts")]
    fig, ax = plt.subplots(figsize=(13.33, 1.8))
    ax.set_xlim(0, 6 * 2.2)
    ax.set_ylim(0, 1.8)
    ax.axis("off")
    w, gap = 1.85, 0.35
    for i, (head, tool) in enumerate(steps):
        x = i * (w + gap) + 0.05
        ax.add_patch(FancyBboxPatch((x, 0.1), w, 1.6, boxstyle="round,pad=0,rounding_size=0.1",
                                    fc="#f3f3f3", ec=AXIS, lw=1.5))
        ax.text(x + w / 2, 1.05, head, ha="center", va="center", fontsize=14, weight="bold",
                color=INK, linespacing=1.2)
        ax.text(x + w / 2, 0.35, tool, ha="center", va="center", fontsize=11, color=INK2)
        if i < len(steps) - 1:
            ax.add_patch(FancyArrowPatch((x + w + 0.03, 0.9), (x + w + gap - 0.03, 0.9),
                                         arrowstyle="-|>", mutation_scale=14, color=INK2, lw=1.4))
    fig.subplots_adjust(left=0.005, right=0.995, top=0.99, bottom=0.01)
    fig.savefig(os.path.join(OUT, "slide2_pipeline.png"))
    plt.close(fig)


def dim_writes(img):
    """The write nets (pure red in layout_image.tcl) carry no energy in the measured window
    (data is loaded before the scans), so draw them dimmed to keep the eye on the reads."""
    img = img.copy()
    r, g, b = img[..., 0], img[..., 1], img[..., 2]
    red = (r > 0.45) & (g < 0.35) & (b < 0.35)
    img[red, :3] *= 0.45
    return img


def slide2_layouts():
    imgs = [("A", os.path.join(ROOT, "results/runs/ia_s1000_n0_layout.png"), C_BASE,
             "Far"),
            ("B", os.path.join(ROOT, "results/runs/ib_s1000_g20_n0_layout.png"), C_NEAR,
             "Near")]
    fig, axes = plt.subplots(1, 2, figsize=(10, 8.2), facecolor="#0b0b0b")
    for ax, (ver, path, col, title) in zip(axes, imgs):
        ax.imshow(dim_writes(mpimg.imread(path)))
        ax.axis("off")
        ax.set_title(title, color=col, fontsize=17, weight="bold", pad=10)
    handles = [Line2D([], [], color=c, lw=5, label=l) for c, l in [
        ("#00ff00", "read data"),
        ("#ffff00", "read address"),
        ("#00ffff", "command"),
        ("#ff00ff", "result"),
        ("#7a1f1f", "write")]]
    leg = fig.legend(handles=handles, loc="lower center", ncol=5, frameon=False, fontsize=12,
                     labelcolor="#efefef", handlelength=1.6)
    fig.subplots_adjust(left=0.01, right=0.99, top=0.94, bottom=0.08, wspace=0.03)
    fig.savefig(os.path.join(OUT, "slide2_layouts.png"), facecolor=fig.get_facecolor())
    plt.close(fig)


# ---------------------------------------------------------------- results pages (one template)
C_SPLIT = "#00b894"          # partial split (F2 / I2): slot 3
MAX_SEP = 4000
HIGHLIGHT_UM = 1000   # representative separation marked on the saving figures (one SRAM width)
SCAN = os.path.join(ROOT, "results/scan")


def _rows(name):
    return list(csv.DictReader(open(os.path.join(SCAN, name))))


def _rec(r, base_blocks=None, extra_col=None):
    """One layout. 'extra' = block energy of distance-forced pipeline stations (A's read
    capture register, F0's stations): counted as energy that distance adds, not block logic."""
    f = lambda k: float(r.get(k) or 0.0)
    blocks = f("E_blocks_nJ")
    if extra_col:
        extra = f(extra_col)
    elif base_blocks is not None:
        extra = blocks - base_blocks
    else:
        extra = 0.0
    return dict(total=f("E_total_excl_sram_nJ"), wires=f("E_top_data_nJ"), clk=f("E_clock_tree_nJ"),
                leak=f("E_leakage_nJ"), blocks=blocks, extra=extra, sram=f("E_sram_nJ"),
                miss=r["status"] == "NEEDS_STATIONS",
                cycles=float(r.get("cycles_per_scan") or r.get("cycles_per_fft") or 0))


def load_minmax_stub():
    d = {}
    for r in _rows("summary_minmax.csv"):
        if r["op"] != "max" or int(r["sep_um"]) > MAX_SEP:
            continue
        if r["ver"] == "B" and r["gap_um"] != "20":
            continue
        d.setdefault(r["ver"], {})[int(r["sep_um"])] = _rec(r, extra_col="E_block_rd_capture_nJ")
    return d


def load_minmax_ibex():
    d = {}
    for r in _rows("summary_ibex.csv"):
        if r["op"] != "max" or r["gap_sweep"] != "0" or int(r["sep_um"]) > MAX_SEP:
            continue
        d.setdefault(r["ver"], {})[int(r["sep_um"])] = _rec(r)
    return d


def load_fft(name, keep_st):
    d = {}
    rows = _rows(name)
    base = {r["ver"]: float(r["E_blocks_nJ"]) for r in rows if r["ver"] in ("f0", "i0")}
    for r in rows:
        sep = int(r["sep_um"])
        if sep > MAX_SEP or r["ver"] == "f3st":
            continue
        if r["ver"] == "f0st":
            # one F0-with-stations point per separation: the fewest stations that meet timing
            if r["variant"] not in keep_st:
                continue
            d.setdefault("f0st", {})[sep] = _rec(r, base_blocks=base["f0"])
        else:
            d.setdefault(r["ver"], {})[sep] = _rec(r)
    return d


def dist_energy(x):
    return x["wires"] + x["clk"] + x["leak"] + x["extra"]


def _end_labels(ax, items, dx, fs=11, min_gap=None):
    """items: (x, y, text). Nudge apart vertically so they don't collide."""
    if not items:
        return
    lo, hi = ax.get_ylim()
    gap = min_gap or 0.06 * (hi - lo)
    items = sorted(items, key=lambda t: t[1])
    ys = [t[1] for t in items]
    for i in range(1, len(ys)):
        ys[i] = max(ys[i], ys[i - 1] + gap)
    for (x, _, txt), y in zip(items, ys):
        ax.text(x + dx, y, txt, fontsize=fs, color=INK, va="center")


def _plot_series(ax, xs, ys, col, ls="-", hollow=None, ms=6):
    ax.plot(xs, ys, ls, color=col, lw=2, zorder=2)
    for x, y, h in zip(xs, ys, hollow or [False] * len(xs)):
        ax.plot([x], [y], "o", ms=ms, zorder=3,
                mfc="white" if h else col, mec=col, mew=1.8 if h else 0)


def _new(w=6.6, h=4.9):
    fig, ax = plt.subplots(figsize=(w, h))
    ax.grid(axis="y", color=GRID, lw=0.8)
    ax.set_axisbelow(True)
    return fig, ax


def _title(ax, title):
    ax.set_title(title, loc="left", fontsize=14, weight="bold", color=INK, pad=12)


def _save(fig, name, right=0.97):
    fig.subplots_adjust(left=0.12, right=right, top=0.89, bottom=0.13)
    fig.savefig(os.path.join(OUT, name))
    plt.close(fig)


def _name(label):
    return label


def fig_distance(D, prefix, workload, unit, series):
    """Energy that distance adds: top-level wires (incl. repeaters) + clock tree + leakage
    + distance-forced pipeline stations. Hollow marker: CPU-side version misses timing."""
    fig, ax = _new()
    ymax = 0
    for key, label, c, ls in series:
        s = D[key]
        seps = sorted(s)
        xs = [p / 1000 for p in seps]
        ys = [dist_energy(s[p]) for p in seps]
        _plot_series(ax, xs, ys, c, ls, [s[p]["miss"] for p in seps])
        ax.plot([], [], ls, color=c, lw=2, marker="o", ms=6, label=_name(label))
        ymax = max(ymax, max(ys))
    ax.set_xlim(0, 4.2)
    ax.set_ylim(0, ymax * (1.1 + 0.08 * len(series)))
    ax.legend(loc="upper left", frameon=False, fontsize=10.5, handlelength=2.2)
    ax.set_xlabel("separation (mm)")
    ax.set_ylabel(f"energy added by distance (nJ per {unit})")
    _title(ax, f"{workload}: energy added by distance")
    _save(fig, f"{prefix}_distance.png")


def fig_saving(D, prefix, workload, series, base, compares, ylim=None):
    fig, ax = _new()
    col = {k: c for k, _, c, _ in series}
    lab = {k: l for k, l, _, _ in series}
    B = D[base]
    top, lo, handles, hl = 0, 0, [], []
    for key in compares:
        s = D[key]
        seps = sorted(p for p in s if p in B)
        xs = [p / 1000 for p in seps]
        ex = [100 * (1 - s[p]["total"] / B[p]["total"]) for p in seps]
        inc = [100 * (1 - (s[p]["total"] + s[p]["sram"]) / (B[p]["total"] + B[p]["sram"]))
               for p in seps]
        miss = [B[p]["miss"] for p in seps]
        _plot_series(ax, xs, ex, col[key], "-", miss)
        _plot_series(ax, xs, inc, col[key], "--", miss, ms=4.5)
        handles += [Line2D([], [], color=col[key], lw=2, ls="-", marker="o", ms=6,
                           label=f"{lab[key]}, excl. SRAM"),
                    Line2D([], [], color=col[key], lw=2, ls="--", marker="o", ms=4.5,
                           label=f"{lab[key]}, incl. SRAM")]
        top, lo = max(top, max(ex)), min(lo, min(ex + inc))
        if HIGHLIGHT_UM in seps:
            i = seps.index(HIGHLIGHT_UM)
            hl += [(ex[i], col[key], "bold"), (inc[i], col[key], "normal")]
    ax.axhline(0, color=AXIS, lw=1)
    ax.set_xlim(0, 4.2)
    ax.set_ylim(min(lo * 1.3, 0), ylim or max(10, top * (1.2 + 0.08 * len(handles))))
    ax.legend(handles=handles, loc="upper left", frameon=False, fontsize=10.5, handlelength=2.2)
    # highlight one representative separation: a light rule and the values there
    xh = HIGHLIGHT_UM / 1000
    ax.axvline(xh, color=AXIS, lw=1.2, ls=(0, (3, 3)), zorder=1)
    y0, y1 = ax.get_ylim()
    gap = 0.05 * (y1 - y0)
    ys = []
    for v, c, w in sorted(hl):
        y = v if not ys else max(v, ys[-1] + gap)
        ys.append(y)
        ax.text(xh + 0.07, y, f"{v:.0f}%" if abs(v) >= 0.95 else f"{v:.1f}%", fontsize=10.5,
                color=INK, weight=w, va="center", ha="left",
                bbox=dict(boxstyle="square,pad=0.1", fc="white", ec="none", alpha=0.85))
    ax.set_xlabel("separation (mm)")
    ax.set_ylabel(f"energy saved vs {lab[base]} (%)")
    _title(ax, f"{workload}: energy saved")
    _save(fig, f"{prefix}_saving.png")


def fig_scale(D, prefix, workload, unit, series, bars):
    fig, ax = _new(6.6, 4.9)
    lab = {k: l for k, l, _, _ in series}
    # bottom to top: the parts common to every version first (SRAM, block logic), so the
    # parts that change with placement (clock tree/stations, wires) sit on top and stand out
    comps = [("SRAM", C_SRAM, lambda d: d["sram"]),
             ("block logic", C_BLOCK, lambda d: d["blocks"] - d["extra"]),
             ("clock tree + leakage\n+ pipeline stations", C_CLK,
              lambda d: d["clk"] + d["leak"] + d["extra"]),
             ("top-level wires\n+ repeaters", C_WIRE, lambda d: d["wires"])]
    tops = []
    for x, key in enumerate(bars):
        d = D[key][MAX_SEP]
        bottom = 0.0
        for name, c, fn in comps:
            v = fn(d)
            ax.bar(x, v, bottom=bottom, width=0.62, color=c, edgecolor="white", lw=2,
                   label=name if x == 0 else None)
            bottom += v
        tops.append(bottom)
        ax.text(x, bottom * 1.015, f"{bottom:.0f}", ha="center", va="bottom", fontsize=12,
                color=INK, weight="bold")
    ax.set_xticks(range(len(bars)), [lab[k] for k in bars])
    ax.tick_params(axis="x", labelsize=13, colors=INK)
    ax.set_ylim(0, max(tops) * 1.12)
    ax.set_ylabel(f"energy (nJ per {unit})")
    h, l = ax.get_legend_handles_labels()
    ax.legend(h[::-1], l[::-1], loc="center left", bbox_to_anchor=(1.02, 0.5), frameon=False,
              fontsize=10.5, handlelength=1.2, labelspacing=1.0)
    _title(ax, f"{workload}: energy at {MAX_SEP // 1000} mm")
    _save(fig, f"{prefix}_scale_4mm.png", right=0.64)


def figure_set(D, prefix, workload, unit, series, base, compares, bars, ylim=None):
    fig_distance(D, prefix, workload, unit, series)
    fig_saving(D, prefix, workload, series, base, compares, ylim)
    fig_scale(D, prefix, workload, unit, series, bars)


def all_results():
    figure_set(load_minmax_stub(), "minmax_stub", "Min/max, stub CPU", "scan",
               [("A", "Far", C_BASE, "-"), ("B", "Near", C_NEAR, "-")],
               "A", ["B"], ["A", "B"])

    figure_set(load_minmax_ibex(), "minmax_ibex", "Min/max, ibex CPU", "scan",
               [("IA", "Far", C_BASE, "-"), ("IB", "Near", C_NEAR, "-")],
               "IA", ["IB"], ["IA", "IB"])

    D = load_fft("summary_fft.csv", {"f0st_s1000_n1_ds1", "f0st_s1750_n1_ds1", "f0st_s2000_n1_ds1",
                                     "f0st_s3000_n1_ds1", "f0st_s4000_n2_ds1"})
    figure_set(D, "fft_stub", "FFT, stub CPU", "FFT",
               [("f0", "Far", C_BASE, "-"), ("f0st", "Far + stations", C_BASE, ":"),
                ("f2", "Split", C_SPLIT, "-"), ("f3", "Near", C_NEAR, "-")],
               "f0", ["f3", "f2"], ["f0", "f2", "f3"])

    figure_set(load_fft("summary_fft_ibex.csv", set()), "fft_ibex", "FFT, ibex CPU", "FFT",
               [("i0", "Far", C_BASE, "-"), ("i2", "Split", C_SPLIT, "-"),
                ("i3", "Near", C_NEAR, "-")],
               "i0", ["i3", "i2"], ["i0", "i2", "i3"])


# ---------------------------------------------------------------- backup: how energy is computed
RUNS = os.path.join(ROOT, "results/runs")
C_UM_MET4 = 1.48128e-16   # F/um, platform wire capacitance before extraction (setRC.tcl)


def backup_method():
    """Four lanes: inputs -> computation -> result bucket."""
    lanes = [
        ("Top-level wires\n+ repeaters",
         "SPEF: C of each net\nVCD: toggles of each net\nLiberty: repeater energy",
         "Σ ½·C·V²·toggles\n+ Σ E_int·toggles", "per net group"),
        ("Block logic",
         "block netlist + SPEF\nVCD at the block's scope",
         "OpenSTA\nread_vcd + report_power", "per hardened block"),
        ("Clock tree\n+ leakage",
         "top-level netlist + SPEF",
         "OpenSTA report_power\n(clock activity exact)", "top level"),
        ("SRAM",
         "OpenRAM Liberty",
         "fixed energy per\nclock edge × cycles", "reported separately"),
    ]
    fig, ax = plt.subplots(figsize=(13.33, 6.2))
    ax.set_xlim(0, 13.33)
    ax.set_ylim(0, 6.2)
    ax.axis("off")
    cols = [(0.2, 2.5), (3.2, 3.6), (7.3, 3.3), (11.0, 2.15)]   # x, width
    for i, (h, _) in enumerate(zip(["", "inputs", "computation", "result"], cols)):
        if h:
            ax.text(cols[i][0] + cols[i][1] / 2, 5.95, h, ha="center", va="center", fontsize=12,
                    color=INK2)
    for r, (name, inputs, calc, out) in enumerate(lanes):
        y = 4.55 - r * 1.3
        texts = [name, inputs, calc, out]
        for c, ((x, w), t) in enumerate(zip(cols, texts)):
            fc = "#f3f3f3" if c in (1, 3) else "#ffffff"
            ec = INK2 if c == 2 else AXIS
            ax.add_patch(FancyBboxPatch((x, y), w, 1.05, boxstyle="round,pad=0,rounding_size=0.08",
                                        fc=fc, ec=ec, lw=1.4))
            ax.text(x + w / 2, y + 0.525, t, ha="center", va="center", linespacing=1.25,
                    fontsize=13 if c == 0 else 11.5, weight="bold" if c in (0, 2) else "normal",
                    color=INK)
            if c < 3:
                x2 = cols[c + 1][0]
                ax.add_patch(FancyArrowPatch((x + w + 0.03, y + 0.525), (x2 - 0.03, y + 0.525),
                                             arrowstyle="-|>", mutation_scale=13, color=INK2, lw=1.3))
    ax.text(6.67, 0.25, "energy per scan  =  Σ power  ×  cycles per scan  ×  clock period",
            ha="center", va="center", fontsize=14, weight="bold", color=INK)
    fig.subplots_adjust(left=0.005, right=0.995, top=0.99, bottom=0.01)
    fig.savefig(os.path.join(OUT, "backup_energy_method.png"))
    plt.close(fig)


def _run(variant):
    return json.load(open(os.path.join(RUNS, f"{variant}_max.json")))


def backup_example():
    """One layout pair broken into the computed parts (min/max, stub, 1 mm, max)."""
    pairs = [("Far", _run("a_s1000_n0")), ("Near", _run("b_s1000_g20_n0"))]
    parts = [
        ("block logic", C_BLOCK, lambda d, e: d["blocks_W"] * e),
        ("clock tree + leakage", C_CLK, lambda d, e: (d["clock_tree_W"] + d["leakage_W"]) * e),
        ("read data: wire switching", C_WIRE, lambda d, e: d["groups"]["read data"]["sw_wire"] * e),
        ("read data: pin switching", "#f6b3cf", lambda d, e: d["groups"]["read data"]["sw_pin"] * e),
        ("read data: repeaters", "#c2477a", lambda d, e: d["groups"]["read data"]["internal"] * e),
        ("other top-level nets", "#9c9c9c", lambda d, e: sum(
            g["sw_wire"] + g["sw_pin"] + g["internal"] for k, g in d["groups"].items()
            if k != "read data") * e),
    ]
    fig, ax = plt.subplots(figsize=(10, 3.6))
    ax.grid(axis="x", color=GRID, lw=0.8)
    ax.set_axisbelow(True)
    for y, (name, d) in enumerate(reversed(pairs)):
        e = d["period_ns"] * 1e-9 * d["cycles_per_scan"] * 1e9   # W -> nJ per scan
        left = 0.0
        for label, c, fn in parts:
            v = fn(d, e)
            ax.barh(y, v, left=left, height=0.55, color=c, edgecolor="white", lw=1.5,
                    label=label if y == 0 else None)
            left += v
        ax.text(left + 0.15, y, f"{left:.2f}", va="center", fontsize=12, weight="bold", color=INK)
    ax.set_yticks([0, 1], [n for n, _ in reversed(pairs)])
    ax.tick_params(axis="y", labelsize=13, colors=INK)
    ax.set_xlim(0, 19)
    ax.set_xlabel("energy (nJ per scan, excl. SRAM)")
    ax.set_title("Min/max, stub CPU, 1 mm: energy per scan by part", loc="left", fontsize=14,
                 weight="bold", color=INK, pad=12)
    h, l = ax.get_legend_handles_labels()
    ax.legend(h, l, loc="upper left", bbox_to_anchor=(1.01, 1.0), frameon=False, fontsize=10.5,
              handlelength=1.2)
    fig.subplots_adjust(left=0.08, right=0.72, top=0.84, bottom=0.2)
    fig.savefig(os.path.join(OUT, "backup_energy_example.png"))
    plt.close(fig)


def backup_model_check():
    """First-order wire model vs extracted (OpenRCX) wire switching energy, per net group
    and layout (min/max stub runs, max op). Groups with no switching are left out."""
    fig, ax = _new(5.6, 5.2)
    pts = {"Far": [], "Near": []}
    for p in sorted(glob.glob(os.path.join(RUNS, "[ab]_s*_max.json"))):
        d = json.load(open(p))
        role = "Far" if d["ver"] == "a" else "Near"
        per_scan = d["period_ns"] * 1e-9 * d["cycles_per_scan"]
        for gname, g in d["groups"].items():
            if gname not in ("read data", "read request", "command", "result", "write"):
                continue
            tool = g["sw_wire"] * per_scan * 1e9
            model = 0.5 * 1.8 ** 2 * C_UM_MET4 * g["act_len"] / (d["period_ns"] * 1e-9) * per_scan * 1e9
            if tool > 1e-3 and model > 1e-3:
                pts[role].append((model, tool))
    allv = [v for ps in pts.values() for pt in ps for v in pt]
    lo, hi = min(allv) / 1.5, max(allv) * 1.5
    ax.plot([lo, hi], [lo, hi], color=INK2, lw=1, ls=(0, (4, 3)), label="model = extraction")
    for role, c in (("Far", C_BASE), ("Near", C_NEAR)):
        if pts[role]:
            xs, ys = zip(*pts[role])
            ax.scatter(xs, ys, s=36, color=c, edgecolor="white", lw=0.8, label=role, zorder=3)
    ax.set_xscale("log")
    ax.set_yscale("log")
    ax.set_xlim(lo, hi)
    ax.set_ylim(lo, hi)
    ax.grid(axis="x", color=GRID, lw=0.8)
    ax.set_xlabel("first-order model (nJ per scan)")
    ax.set_ylabel("extracted wire C (nJ per scan)")
    ax.legend(loc="upper left", frameon=False, fontsize=10.5)
    _title(ax, "Wire energy: model vs extraction")
    fig.subplots_adjust(left=0.17, right=0.97, top=0.89, bottom=0.13)
    fig.savefig(os.path.join(OUT, "backup_model_check.png"))
    plt.close(fig)
    ratios = sorted(t / m for ps in pts.values() for m, t in ps)
    return ratios



if __name__ == "__main__":
    slide1()
    slide2_pipeline()
    slide2_layouts()
    all_results()
    backup_method()
    backup_example()
    r = backup_model_check()
    print(f"model check: {len(r)} groups, ratio extraction/model median {r[len(r) // 2]:.2f}, "
          f"range {r[0]:.2f}-{r[-1]:.2f}")
