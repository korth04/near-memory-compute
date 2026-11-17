#!/usr/bin/env python3
"""Extra FFT figures (PYTHONPATH=~/nmc-pylib python3 timing_figs.py):
  figures/fft_timing_slack.png    setup slack per crossing path group, F0/F2/F3 at 1000 and 2000 um
  figures/fft_time_per_fft.png    cycles/time per FFT, in-place vs Stockham (RTL loop-mode counts)
  figures/stockham_dataflow.png   N=16 Stockham autosort dataflow and the memory ping-pong
"""
import csv, os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
FIGS = os.path.join(HERE, "figures")
C = {"f0": "#2a78d6", "f2": "#eb6834", "f3": "#1baf7a"}
rows = {r["variant"]: r for r in csv.DictReader(open(os.path.join(HERE, "summary.csv")))}

# ---- 1. slack per path group -------------------------------------------
groups = [("slack_read_data_ns", "read data\n(SRAM->logic)"), ("slack_read_req_ns", "read request"),
          ("slack_write_ns", "write data"), ("slack_eng_write_ns", "engine write\nto SRAM"),
          ("slack_mul_out_ns", "multiplier\nout (F2)"), ("slack_mul_back_ns", "multiplier\nback (F2)"),
          ("slack_command_ns", "command"), ("slack_done_ns", "done"),
          ("slack_cpu_port0_ns", "CPU port 0"), ("slack_cpu_readback_ns", "CPU read-back")]
fig, axs = plt.subplots(2, 1, figsize=(13, 8), sharey=True)
for ax, sep in zip(axs, (1000, 2000)):
    vs = [f"f0_s{sep}", f"f2_s{sep}_g20", f"f3_s{sep}_g20"]
    w = 0.26
    for i, v in enumerate(vs):
        ver = v[:2]
        for k, (col, _) in enumerate(groups):
            s = rows[v][col]
            if s == "":
                continue
            ax.bar(k + (i - 1) * w, float(s), w * 0.92, color=C[ver], label=ver.upper() if k == 0 or not ax.get_legend_handles_labels()[1].count(ver.upper()) else None)
    ax.axhline(0, color="#444", lw=1); ax.set_ylim(0, 2.8)
    ax.set_xticks(range(len(groups)))
    ax.set_xticklabels([g[1] for g in groups], fontsize=8)
    ax.set_ylabel("setup slack (ns)")
    ax.set_title(f"Setup slack of the paths that cross the separation, CPU side {sep} um from the SRAM (4 ns clock)", loc="left", fontsize=10)
    ax.grid(axis="y", color="#ddd"); ax.set_axisbelow(True)
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)
    h, l = ax.get_legend_handles_labels()
    seen = dict(zip(l, h)); ax.legend(seen.values(), seen.keys(), ncol=3, frameon=False, loc="upper right")
fig.text(0.01, 0.005, "Missing bars = path group does not exist in that variant. Bars exclude host_* testbench ports.", fontsize=8)
fig.tight_layout(rect=(0, 0.02, 1, 1))
fig.savefig(os.path.join(FIGS, "fft_timing_slack.png"), dpi=150); plt.close(fig)

# ---- 2. time per FFT ---------------------------------------------------
fig, ax = plt.subplots(figsize=(7, 4.2))
items = [("In-place radix-2 DIF\n1 butterfly/clk, 64-bit word", 1146, "#2a78d6"),
         ("Stockham autosort\n2 butterflies/clk, 128-bit word", 636, "#1baf7a"),
         ("Stockham + ibex control\n(10 ns clock)", 649, "#eda100")]
for i, (n, cyc, col) in enumerate(items):
    clk = 10 if "ibex" in n else 4
    ax.bar(i, cyc * clk / 1000, color=col, width=0.6)
    ax.text(i, cyc * clk / 1000 + 0.1, f"{cyc} cycles\n{cyc*clk/1000:.2f} us", ha="center", fontsize=9)
ax.set_xticks(range(3)); ax.set_xticklabels([n for n, *_ in items], fontsize=8)
ax.set_ylabel("time per 256-point FFT (us)"); ax.set_ylim(0, 8)
ax.set_title("FFT latency (RTL loop mode, cycles x clock period)", loc="left", fontsize=10)
for sp in ("top", "right"):
    ax.spines[sp].set_visible(False)
ax.grid(axis="y", color="#ddd"); ax.set_axisbelow(True)
fig.tight_layout(); fig.savefig(os.path.join(FIGS, "fft_time_per_fft.png"), dpi=150); plt.close(fig)

# ---- 3. Stockham dataflow, N = 16 --------------------------------------
N, T = 16, 4
fig, ax = plt.subplots(figsize=(13, 7.5))
cols = [c * 3.0 for c in range(T + 1)]
cmap = plt.get_cmap("tab10")
def yy(i): return N - 1 - i
for t in range(T):
    s = 1 << t
    for j in range(N // 2):
        p = j >> t
        o0, o1 = j + s * p, j + s * p + s
        col = cmap(j % 10) if False else cmap(p % 10)
        for src in (j, j + N // 2):
            for dst in (o0, o1):
                ax.plot([cols[t] + 0.12, cols[t + 1] - 0.12], [yy(src), yy(dst)], color=col, lw=1.1, alpha=0.55)
for c in range(T + 1):
    for i in range(N):
        ax.add_patch(plt.Rectangle((cols[c] - 0.12, yy(i) - 0.32), 0.24, 0.64, fc="#fff", ec="#333", lw=1))
        ax.text(cols[c], yy(i), str(i), ha="center", va="center", fontsize=7)
    lab = "input (src)" if c == 0 else ("output (natural order)" if c == T else f"after stage {c-1}")
    buf = "" if c == 0 else ("" if c == T else "")
    ax.text(cols[c], N + 0.1, lab, ha="center", fontsize=9, weight="bold")
for t in range(T):
    ax.text((cols[t] + cols[t + 1]) / 2, -1.2, f"stage t={t}: s={1<<t}\n{'reads src' if t==0 else ('reads tmp' if t%2 else 'reads dst')}, writes {'tmp' if t%2==0 else 'dst'}",
            ha="center", fontsize=8)
ax.set_xlim(-0.8, cols[-1] + 0.8); ax.set_ylim(-2, N + 1.1); ax.axis("off")
ax.set_title("Stockham autosort radix-2, N=16: a=x[j], b=x[j+N/2] -> y[j+s*p]=(a+b)/2, y[j+s*p+s]=(a-b)W^e/2, p=j>>t.\n"
             "Every stage reads the two halves and writes to the other buffer: no bit-reversal, and each stage maps to wide sequential SRAM words (the study uses N=256).",
             loc="left", fontsize=10)
fig.tight_layout(); fig.savefig(os.path.join(FIGS, "stockham_dataflow.png"), dpi=150); plt.close(fig)
