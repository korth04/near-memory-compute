#!/usr/bin/env python3
"""Tables, trend fits and figures of the distance scan.

  PYTHONPATH=~/nmc-pylib python3 nmc-study/sky130hd/scan/summarize.py

Reads results/scan/ledger.json and the per-layout JSONs; writes
results/scan/summary_{minmax,fft}.csv (every analyzed point, with its status),
trends.txt (linear fit of energy vs separation per version) and figures/.
Only points that met their loop timing (OK, OK_HOSTWARN) enter the fits; the
others are listed and drawn hollow. Figures need matplotlib; the rest doesn't.
"""
import csv
import importlib.util
import json
import os
import sys
from pathlib import Path

import scan

STUDY, OUT = scan.STUDY, scan.OUT


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


mm_sum = module("mm_summarize", STUDY / "results" / "summarize.py")
fft_sum = module("fft_summarize", STUDY / "results" / "fft" / "summarize.py")


def load():
    """[(study, row dict)] for every point that has analysis results."""
    out = []
    for p in scan.load_points():
        if p.repro:                      # a check, not a data point
            continue
        e = scan.entry("points", p.id)
        if "variant" not in e:
            continue
        for f in scan.analysis_jsons(p, e["variant"]):
            if not f.exists():
                continue
            d = json.loads(f.read_text())
            d.update(sep=p.sep, gap=e["gap"] if not (p.ver == "a" and e["stations"] == 0) else None,
                     stations=e["stations"])
            r = (mm_sum if p.study == "minmax" else fft_sum).row(d)
            r = {"status": e["status"], "reused": int(bool(p.reuse)), "tier": p.tier, "gap_sweep": int(p.sweep_gap),
                 "die_height_um": round(p.die_height()), "status_detail": e.get("detail", ""), **r}
            group = {"is": "ibex_sw", "ia": "ibex", "ib": "ibex",
                     "i0": "fft_ibex", "i2": "fft_ibex", "i3": "fft_ibex"}.get(p.ver, p.study)
            out.append((group, r))
    return out


def write_csv(path, rows):
    keys = list(dict.fromkeys(k for r in rows for k in r))
    with open(path, "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=keys)
        w.writeheader()
        w.writerows(rows)


def fit(xy):
    n = len(xy)
    mx = sum(x for x, _ in xy) / n
    my = sum(y for _, y in xy) / n
    slope = sum((x - mx) * (y - my) for x, y in xy) / sum((x - mx) ** 2 for x, _ in xy)
    icpt = my - slope * mx
    return slope, icpt, max(abs(y - slope * x - icpt) for x, y in xy)


def series(rows, ver, op=None):
    r = [x for x in rows if x["ver"].lower() == ver and not x["gap_sweep"] and (op is None or x["op"] == op)]
    return sorted(r, key=lambda x: x["sep_um"])


# separate tables and figures: different clocks (stub 4 ns, ibex 10 ns), and the
# software scan is ~20x the energy of the others
VERS = {"minmax": ("a", "b"), "ibex": ("ia", "ib"), "ibex_sw": ("is",), "fft": ("f0", "f2", "f3", "f0st", "f3st"),
        "fft_ibex": ("i0", "i2", "i3")}
KEYS = (("E_total_excl_sram_nJ", "total excl. SRAM"), ("E_top_data_nJ", "top-level wires + repeaters"))


def trends(data):
    lines = ["Linear fit of energy vs separation (met-timing points only, series gap).",
             "A max residual that is large next to slope x range means the trend isn't a straight line.", ""]
    for study, rows in data.items():
        for ver in VERS[study]:
            s = series(rows, ver, None if study.startswith("fft") else "max")
            ok = [r for r in s if r["status"] in scan.PASSED]
            skipped = [f"{r['sep_um']} ({r['status']})" for r in s if r["status"] not in scan.PASSED]
            for key, label in KEYS:
                if len(ok) >= 3:
                    m, b, res = fit([(r["sep_um"] / 1000, r[key]) for r in ok])
                    lines.append(f"{study} {ver.upper():3s} {label:28s} {m:8.3f} nJ/mm  + {b:8.3f} nJ   "
                                 f"max residual {res:.3f}  ({len(ok)} points, "
                                 f"{ok[0]['sep_um']}-{ok[-1]['sep_um']} um)")
            if skipped:
                lines.append(f"{study} {ver.upper():3s} not in the fit: {', '.join(skipped)}")
    return "\n".join(lines) + "\n"


def figures(data, plt):
    figs = OUT / "figures"
    figs.mkdir(exist_ok=True)
    for study, rows in data.items():
        fig, axes = plt.subplots(1, 2, figsize=(10, 4.2))
        for ax, (key, label) in zip(axes, KEYS):
            fft_sum.style(ax)
            for i, ver in enumerate(VERS[study]):
                s = series(rows, ver, None if study.startswith("fft") else "max")
                ok = [r for r in s if r["status"] in scan.PASSED]
                no = [r for r in s if r["status"] not in scan.PASSED]
                c = fft_sum.PALETTE[i]
                ax.plot([r["sep_um"] / 1000 for r in ok], [r[key] for r in ok], "-o", color=c, label=ver.upper())
                ax.plot([r["sep_um"] / 1000 for r in no], [r[key] for r in no], "o", color=c, mfc="white")
            ax.set_title(label, fontsize=10, loc="left")
            ax.set_xlabel("CPU side to SRAM separation (mm)", fontsize=9)
            ax.set_ylabel("nJ per FFT" if study.startswith("fft") else "nJ per scan (max)", fontsize=9)
            ax.set_ylim(bottom=0)
        axes[0].legend(frameon=False, fontsize=9)
        fig.text(0.99, 0.01, "hollow: loop timing not met or under review", ha="right", fontsize=7)
        fig.tight_layout()
        fig.savefig(figs / f"{study}_energy_vs_separation.png", dpi=150)
        plt.close(fig)


def main():
    items = load()
    if not items:
        print("scan summarize: no analyzed points yet")
        return 0
    data = {}
    for study, r in items:
        data.setdefault(study, []).append(r)
    for study, rows in data.items():
        write_csv(OUT / f"summary_{study}.csv", rows)
        print(f"summary_{study}.csv: {len(rows)} rows")
    (OUT / "trends.txt").write_text(trends(data))
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("matplotlib not found: figures skipped")
        return 0
    figures(data, plt)
    return 0


if __name__ == "__main__":
    sys.exit(main())
