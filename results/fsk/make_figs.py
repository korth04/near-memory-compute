"""Stockham FFT power trends from results/fsk/summary.csv -> results/fsk/figures/*.png.

F2/F3 use the 25 um near-gap layouts (the sweep); F0/I0 have no gap. Stub runs at 4 ns, ibex at 10 ns:
different clocks and cell sizing, so they are separate panels and never compared by absolute value.
"""
import csv, os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "figures")
os.makedirs(OUT, exist_ok=True)

# categorical slots 1-3 of the reference palette (validated for all-pairs use), light mode
BLUE, ORANGE, AQUA = "#2a78d6", "#eb6834", "#1baf7a"
INK, INK2, GRID, SURF = "#0b0b0b", "#52514e", "#e4e3df", "#fcfcfb"
plt.rcParams.update({"figure.facecolor": SURF, "axes.facecolor": SURF, "savefig.facecolor": SURF,
                     "text.color": INK, "axes.labelcolor": INK2, "xtick.color": INK2, "ytick.color": INK2,
                     "axes.edgecolor": GRID, "font.size": 10})

rows = [r for r in csv.DictReader(open(os.path.join(HERE, "summary.csv")))]
def get(ver, sep):
    for r in rows:
        if r["ver"] == ver and int(float(r["sep_um"])) == sep and r["gap_um"] in ("", "25"):
            return r
    return None

FAM = {  # panel title, versions (far, split, near), clock label
    "stub": ("Stub CPU, 4 ns clock", ("f0", "f2", "f3")),
    "ibex": ("ibex CPU, 10 ns clock", ("i0", "i2", "i3")),
}
LAB = {"0": "all logic far (F0)", "2": "core near, multiplier far (F2)", "3": "whole engine near (F3)"}
COL = {"0": BLUE, "2": ORANGE, "3": AQUA}

def series(ver, key):
    pts = [(int(float(r["sep_um"])), float(r[key])) for r in rows
           if r["ver"] == ver and r["gap_um"] in ("", "25")]
    return sorted(pts)

def style(ax):
    ax.grid(axis="y", color=GRID, lw=0.8); ax.set_axisbelow(True)
    for s in ("top", "right"): ax.spines[s].set_visible(False)
    ax.set_xticks([250, 500, 750, 1000, 1250, 1500, 2000]); ax.tick_params(axis="x", labelsize=8)

# --- Figure 1: total energy (top) and top-level data movement (bottom) vs separation
fig, axs = plt.subplots(2, 2, figsize=(11, 7.4), sharex=True)
for c, (k, (title, vers)) in enumerate(FAM.items()):
    for r_i, (key, ylab) in enumerate([("total_excl_sram_nJ", "energy per FFT excl. SRAM (nJ)"),
                                       ("top_data_nJ", "top-level data wires + repeaters (nJ/FFT)")]):
        ax = axs[r_i][c]; style(ax)
        for v in vers:
            pts = series(v, key)
            ax.plot(*zip(*pts), marker="o", ms=6, lw=2, color=COL[v[1]], label=LAB[v[1]],
                    markeredgecolor=SURF, markeredgewidth=1.5)
        if r_i == 0: ax.set_title(title, loc="left", color=INK, fontsize=11, fontweight="bold")
        if c == 0: ax.set_ylabel(ylab)
        if r_i == 1: ax.set_xlabel("CPU-to-SRAM separation (um)")
axs[0][0].legend(frameon=False, fontsize=9, loc="upper left")
fig.suptitle("Stockham FFT (N=256, 636 cycles/FFT stub, 649 ibex): energy vs distance, near gap 25 um",
             x=0.01, ha="left", fontsize=12, fontweight="bold")
fig.tight_layout(rect=(0, 0, 1, 0.96))
fig.savefig(os.path.join(OUT, "fsk_energy_vs_separation.png"), dpi=160); plt.close(fig)

# --- Figure 2: where the F0 -> F3 saving comes from (top level vs blocks)
groups = []
for k, (title, (v0, _, v3)) in FAM.items():
    for sep in (1000, 2000):
        a, b = get(v0, sep), get(v3, sep)
        top = (float(a["top_data_nJ"]) + float(a["clock_tree_nJ"])) - (float(b["top_data_nJ"]) + float(b["clock_tree_nJ"]))
        blk = float(a["blocks_nJ"]) - float(b["blocks_nJ"])
        groups.append((f"{'stub' if k=='stub' else 'ibex'}\n{sep} um", top, blk, top + blk,
                       float(a["total_excl_sram_nJ"])))
fig, ax = plt.subplots(figsize=(8.6, 4.8)); style(ax); ax.set_xticks(range(len(groups)))
ax.set_xticklabels([g[0] for g in groups]); ax.tick_params(axis="x", labelsize=10)
w = 0.34
for i, (lab, top, blk, tot, base) in enumerate(groups):
    ax.bar(i - w / 2 - 0.01, top, w, color=BLUE, label="top level: wires, repeaters, clock" if i == 0 else None)
    ax.bar(i + w / 2 + 0.01, blk, w, color=ORANGE, label="blocks (logic inside the hardened blocks)" if i == 0 else None)
    ax.text(i, max(top, blk, 0) + 2, f"net {tot:+.1f} nJ\n({100*tot/base:.1f}% of F0)", ha="center", fontsize=9, color=INK)
ax.axhline(0, color=INK2, lw=1)
ax.set_ylim(-8, 70)
ax.set_ylabel("energy saved per FFT, F0 minus F3 (nJ)")
ax.set_title("Where F3's saving over F0 comes from (positive = F3 uses less)", loc="left", fontsize=11, fontweight="bold")
ax.legend(frameon=False, fontsize=9, loc="upper left")
fig.text(0.01, 0.01, "ibex blocks: i0/i2 were synthesized with ADDER_MAP_FILE empty (set for ibex), i3's engine with the platform "
         "full/half-adder cells,\nso the ibex 'blocks' bars include a synthesis difference, not only distance. The stub bars do not.",
         fontsize=8, color=INK2, va="bottom")
fig.tight_layout(rect=(0, 0.07, 1, 1)); fig.savefig(os.path.join(OUT, "fsk_saving_decomposition.png"), dpi=160); plt.close(fig)
print("ok")
