#!/usr/bin/env python3
"""Distance scan driver (host side, WSL): build, check, analyze and record the
points of points.csv, with the fail-safe rules of failsafe.py. See
../../SCAN_PLAN.md.

  python3 nmc-study/sky130hd/scan/scan.py list      [--tier N ...]
  python3 nmc-study/sky130hd/scan/scan.py preflight [--tier N ...]
  python3 nmc-study/sky130hd/scan/scan.py run --tier N [...] [--dry-run]
  python3 nmc-study/sky130hd/scan/scan.py status

(from flow/, or anywhere). Run long scans detached:
  setsid nohup python3 -u nmc-study/sky130hd/scan/scan.py run --tier 1 \\
    > nmc-study/results/scan/tier1.out 2>&1 < /dev/null &

State is kept in results/scan/ledger.json: every attempt, its variant name,
outcome and failure class. Finished points are not rebuilt. Every attempt gets
its own FLOW_VARIANT, so nothing is overwritten and failed runs stay on disk
for inspection. Touch results/scan/STOP to stop launching new points.
"""
import argparse
import csv
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import failsafe

# ---- series settings ------------------------------------------------------
TAG = "ds1"          # series name, in every new variant; bump if blocks or gap change
SERIES_GAP = 20      # um, near block / station above the SRAM (as the existing layouts)
# FFT_CPU_ROOM of the in-place-FFT-on-ibex configs (sky130hd/fft_i*/config.mk)
FFT_IBEX_ROOM = {"i0": 1100, "i2": 1000, "i3": 800}
IMAGE_ID = "8fd11bc91927"   # openroad/orfs:latest used by the study
TIMEOUT = {0: "3h", 1: "3h", 2: "5h", 3: "10h", 4: "18h", 5: "5h",     # 5: station series
           6: "6h", 7: "6h"}                                          # 6, 7: in-place FFT on ibex
MIN_FREE_GB = 30     # never launch with less than this free (WSL disk or C:)

HERE = Path(__file__).resolve().parent
STUDY = HERE.parent.parent                 # flow/nmc-study
FLOW = STUDY.parent                        # flow/
OUT = STUDY / "results" / "scan"
LEDGER = OUT / "ledger.json"
STOPFILE = OUT / "STOP"
SUB = {"results", "logs", "reports", "objects"}

# study -> ver -> hardened block -> existing variant it is copied from. Nothing is
# re-hardened: the blocks of a version are byte-identical across its existing
# layouts, and copying them keeps old and new points on one curve. IS uses the
# pre-sleep ibex netlist, which three of its four existing layouts have.
BLOCKS = {
    "minmax": {"a": {"cpu_side_a": "a_s1000_n0", "rd_capture": "a_s2000_n1"},
               "b": {"cpu_stub": "b_s1000_g20_n0", "reduce_engine": "b_s1000_g20_n0"},
               "is": {"cpu_ibex": "is_s250_n0"},
               "ia": {"cpu_side_ia": "ia_s1000_n0"},
               "ib": {"cpu_ibex": "ib_s1000_g20_n0", "reduce_engine": "ib_s1000_g20_n0"}},
    "fft": {"f0": {"fft_cpu_side_f0": "f0_s1000", "fft_p0_station": "f0_s1000"},
            # F0 with pipeline stations: F0's blocks copied (the CPU side only
            # without the read station, which changes it); None = ORFS builds it
            "f0st": {"fft_cpu_side_f0": "f0:f0_s1000", "fft_p0_station": "f0:f0_s1000",
                     "fft_wr_station": None, "fft_rd_station": None, "fft_rq_station": None},
            "f2": {"fft_near_f2": "f2_s1000_g20", "fft_cpu_side_f2": "f2_s1000_g20"},
            "f3": {"fft_near_f3": "f3_s1000_g20", "fft_cpu_stub": "f3_s1000_g20"},
            # F3 with a command station: F3's blocks copied
            "f3st": {"fft_near_f3": "f3:f3_s1000_g20", "fft_cpu_stub": "f3:f3_s1000_g20", "fft_cmd_station": None},
            # in-place FFT on ibex: a new series. Tier 6 (1000 um) hardens the
            # blocks; tier 7 (every other distance) copies them from there.
            "i0": {"fft_cpu_side_i0": "i0_s1000_ds1", "fft_p0_station": "i0_s1000_ds1"},
            "i2": {"fft_near_f2": "i2_s1000_g20_ds1", "fft_cpu_side_i2": "i2_s1000_g20_ds1"},
            "i3": {"fft_near_f3": "i3_s1000_g20_ds1", "fft_cpu_ibex": "i3_s1000_g20_ds1"}},
}
# Block that sits in the gap above the SRAM, and its height (um) from the
# existing layouts. IS / IA have none without the capture register.
GAP_BLOCK = {("minmax", "a"): ("rd_capture", 58.6), ("minmax", "b"): ("reduce_engine", 202.6),
             ("minmax", "ib"): ("reduce_engine", 202.6),
             ("fft", "f0"): ("fft_p0_station", 63.6), ("fft", "f0st"): ("fft_p0_station", 63.6), ("fft", "f2"): ("fft_near_f2", 381.3),
             ("fft", "f3"): ("fft_near_f3", 558.5), ("fft", "f3st"): ("fft_near_f3", 558.5),
             # ibex series: stub block heights until tier 6 has built its own
             ("fft", "i0"): ("fft_p0_station", 63.6), ("fft", "i2"): ("fft_near_f2", 381.3),
             ("fft", "i3"): ("fft_near_f3", 558.5)}
# A reproduction must land this close to the existing layout (relative).
REPRO_TOL = {"total_excl_sram": 0.005, "top_data": 0.03}
# Crossing interfaces (timing.tcl group names). LOOP: used every cycle of the
# measured kernel, must meet timing. HOST: input load / result read-back,
# reported but accepted, as in the existing results.
LOOP_GROUPS = {"minmax": {"read_data", "read_data_cap", "read_req", "command", "result"},
               "fft": {"read_data", "read_data_st", "read_req", "read_req_st", "write", "eng_write", "mul_out", "mul_back", "command", "command_st", "done", "done_st"}}
HOST_GROUPS = {"minmax": {"write"}, "fft": {"cpu_port0", "cpu_readback"}}

DONE = {"OK", "OK_HOSTWARN", "NEEDS_STATIONS"}   # not rebuilt
PASSED = {"OK", "OK_HOSTWARN"}
# Block timing misses accepted by the user (2026-12-04): keep the 10 ns clock and
# report them. In-place FFT on ibex, ibex -> multiplier -> register file path
# (-0.53 ns I0, -0.22 ns I2 when hardened at 1000 um); energy comes from
# zero-delay GLS, so it does not depend on closing timing.
ACCEPTED_BLOCK_MISS = {"fft_cpu_side_i0 setup", "fft_cpu_side_i2 setup"}

ledger_lock = threading.Lock()
launch_lock = threading.Lock()
analyze_lock = threading.Lock()
halt = threading.Event()
stop_new = threading.Event()
fail_classes = Counter()


def log(msg):
    print(f"{time.strftime('%m-%d %H:%M')} {msg}", flush=True)


# ---- points ---------------------------------------------------------------
class Point:
    def __init__(self, r):
        self.tier = int(r["tier"])
        self.study, self.ver = r["study"], r["ver"]
        self.sep = int(r["sep_um"])
        self.sweep_gap = r["gap_um"] != "series"
        self.gap = int(r["gap_um"]) if self.sweep_gap else SERIES_GAP
        self.stations = int(r["stations"])
        self.id = f"{self.study}_{self.ver}_s{self.sep}_g{self.gap}"
        if self.ver == "f0st":                        # 2000 um is built with 1 and with 2
            self.id += f"_n{self.stations}"
        how, _, ref = (r["reuse"] or "").rpartition(":")
        self.repro = ref if how == "repro" else ""
        self.reuse = "" if self.repro else ref
        self.reuse_polling = how == "polling"
        if self.repro:
            self.id += "_repro"

    @property
    def nick(self):
        return f"{self.study}_{self.ver}"

    def die_height(self):
        room = (FFT_IBEX_ROOM.get(self.ver, 700) if self.study == "fft"
                else (800 if self.ver.startswith("i") else 400))
        return 403.035 + self.sep + room

    def scale(self):
        """Die area relative to the version's 2000 um layout."""
        return self.die_height() / (self.die_height() - self.sep + 2000)

    def variant(self, gap, stations, attempt=0, probe=False):
        if self.study == "minmax":
            base = f"{self.ver}_s{self.sep}"
            if self.ver in ("b", "ib"):
                base += f"_g{gap}"
            base += f"_n{stations}"
        else:
            if self.ver in ("f0", "i0"):                 # no near block, no gap
                base = f"{self.ver}_s{self.sep}"
            elif self.ver == "f0st":
                base = f"f0st_s{self.sep}_n{stations}"
            else:
                base = f"{self.ver}_s{self.sep}_g{gap}"
        v = f"{base}_{TAG}"
        if probe:
            v += f"_probe{gap}"
        if attempt:
            v += f"r{attempt}"
        return v


def load_points(tiers=None):
    with open(HERE / "points.csv") as fh:
        rows = list(csv.DictReader(ln for ln in fh if not ln.startswith("#")))
    pts = [Point(r) for r in rows]
    ids = Counter(p.id for p in pts)
    dup = [i for i, n in ids.items() if n > 1]
    if dup:
        sys.exit(f"points.csv: duplicate points {dup}")
    return [p for p in pts if tiers is None or p.tier in tiers]


# ---- ledger ---------------------------------------------------------------
def read_ledger():
    if LEDGER.exists():
        return json.loads(LEDGER.read_text())
    return {"tag": TAG, "series_gap": SERIES_GAP, "points": {}}


def update_ledger(section, key, **fields):
    with ledger_lock:
        d = read_ledger()
        d[section].setdefault(key, {"attempts": []}).update(fields)
        OUT.mkdir(parents=True, exist_ok=True)
        tmp = LEDGER.with_suffix(".tmp")
        tmp.write_text(json.dumps(d, indent=1))
        tmp.replace(LEDGER)


def add_attempt(section, key, rec):
    with ledger_lock:
        d = read_ledger()
        d[section].setdefault(key, {"attempts": []})["attempts"].append(rec)
        OUT.mkdir(parents=True, exist_ok=True)
        tmp = LEDGER.with_suffix(".tmp")
        tmp.write_text(json.dumps(d, indent=1))
        tmp.replace(LEDGER)


def entry(section, key):
    return read_ledger()[section].get(key, {"attempts": []})


def next_attempt(attempts, name, nick):
    """First attempt number whose results directory doesn't exist yet (an
    interrupted run leaves one behind without a ledger record; never reuse it)."""
    n = len(attempts)
    while (FLOW / "results" / "sky130hd" / nick / name(n)).exists():
        n += 1
    return n


# ---- processes ------------------------------------------------------------
def free_gb():
    out = {"wsl": shutil.disk_usage(FLOW).free / 1e9}
    if os.path.isdir("/mnt/c"):
        out["C:"] = shutil.disk_usage("/mnt/c").free / 1e9   # the WSL disk grows into this
    return out


def environment():
    env = dict(os.environ)
    lib = Path.home() / "nmc-pylib"
    if lib.is_dir():
        env["PYTHONPATH"] = f"{lib}:{env.get('PYTHONPATH', '')}".rstrip(":")
    return env


def sh(cmd, outfile, env=None, stagger=False):
    """Run cmd from flow/, output to outfile. With stagger, container starts are
    spaced out (docker_shell instances started together race on the X auth file)."""
    outfile.parent.mkdir(parents=True, exist_ok=True)
    with open(outfile, "w") as fh:
        if stagger:
            with launch_lock:
                p = subprocess.Popen(cmd, cwd=FLOW, env=env or environment(), stdin=subprocess.DEVNULL,
                                     stdout=fh, stderr=subprocess.STDOUT)
                time.sleep(15)
        else:
            p = subprocess.Popen(cmd, cwd=FLOW, env=env or environment(), stdin=subprocess.DEVNULL,
                                 stdout=fh, stderr=subprocess.STDOUT)
        return p.wait()


def orfs(p, variant, gap, stations, target, extra, cores):
    """One ORFS build in a container. Returns (returncode, combined output, minutes)."""
    cmd = ["util/docker_shell", "bash", "/work/nmc-study/sky130hd/scan/run_layout.sh",
           p.study, p.ver, variant, str(p.sep), str(gap), str(stations), TIMEOUT[p.tier], target,
           f"NUM_CORES={cores}", *extra]
    outfile = OUT / "logs" / f"{variant}_{target}.out"
    t0 = time.time()
    rc = sh(cmd, outfile, stagger=True)
    text = outfile.read_text(errors="ignore")
    run = FLOW / "logs" / "sky130hd" / p.nick / variant / f"run_{target}.log"
    if run.exists():
        text += "\n" + run.read_text(errors="ignore")
    return rc, text, (time.time() - t0) / 60


# ---- hardened blocks: copied from existing layouts --------------------------
def block_dirs(study, ver, block, variant):
    return {s: FLOW / s / "sky130hd" / f"{study}_{ver}_{block}" / variant for s in SUB}


def copied_blocks(p, stations):
    """(block, (source version, source variant)) for the blocks this point copies."""
    for b, src in BLOCKS[p.study][p.ver].items():
        if src is None:                                   # new block, ORFS hardens it
            continue
        if (b, stations) == ("rd_capture", 0) or (p.ver, b, stations) == ("f0st", "fft_cpu_side_f0", 2):
            continue                                      # not used / differs with this setting
        ver, _, variant = src.rpartition(":")
        if not ver and variant == p.variant(p.gap, stations):
            continue                                      # the point that hardens them
        yield b, (ver or p.ver, variant)


def missing_blocks(p, stations):
    out = []
    for b, src in copied_blocks(p, stations):
        res = block_dirs(p.study, src[0], b, src[1])["results"]
        need = [f"{b}.lef", f"{b}_typ.lib", "6_final.v", "6_final.gds", "6_final.odb", "6_final.spef"]
        out += [str(res / f) for f in need if not (res / f).exists()]
    return out


def seed_blocks(p, variant, stations):
    """Copy the existing blocks to this variant (ORFS then treats them as built)."""
    for b, (ver, source) in copied_blocks(p, stations):
        src, dst = block_dirs(p.study, ver, b, source), block_dirs(p.study, p.ver, b, variant)
        for s in SUB:
            if src[s].is_dir():
                # copy2 keeps timestamps; block intermediates (1_*..5_*) aren't
                # needed, nor are the old layout's power reports
                skip = {"results": ("[1-5]_*",), "logs": ("power*.log",)}.get(s, ())
                shutil.copytree(src[s], dst[s], dirs_exist_ok=True,
                                ignore=shutil.ignore_patterns(*skip) if skip else None)


# ---- checks on a finished layout ------------------------------------------
def jload(path):
    return json.loads(Path(path).read_text())


def route_drc(p, variant):
    bad = {}
    dirs = [p.nick] + [f"{p.nick}_{b}" for b in BLOCKS[p.study][p.ver]]
    for nick in dirs:
        f = FLOW / "logs" / "sky130hd" / nick / variant / "5_2_route.json"
        if f.exists():
            n = jload(f).get("detailedroute__route__drc_errors")
            if n:
                bad[nick] = n
    return bad


def run_dir(p):
    return OUT / p.study / "runs"


def existing_jsons(study, variant, polling=False):
    if study == "minmax":
        d = STUDY / "results" / ("runs_polling" if polling else "runs")
        return [d / f"{variant}_{op}.json" for op in ("max", "sum")]
    return [STUDY / "results" / "fft" / "runs" / f"{variant}.json"]


def analysis_jsons(p, variant):
    if p.reuse:
        return existing_jsons(p.study, p.reuse, p.reuse_polling)
    if p.study == "minmax":
        return [run_dir(p) / f"{variant}_{op}.json" for op in ("max", "sum")]
    return [run_dir(p) / f"{variant}.json"]


def violating_endpoints(p, variant, stations):
    cmd = ["util/docker_shell", "make", f"DESIGN_CONFIG=/work/nmc-study/sky130hd/{p.nick}/config.mk",
           f"FLOW_VARIANT={variant}", f"MINMAX_STATIONS={stations}",
           *([f"FFT_STATIONS={stations}"] if p.ver == "f0st" else []),
           "RUN_SCRIPT=/work/nmc-study/sky130hd/fft_common/violators.tcl", "RUN_LOG_NAME_STEM=violators", "run"]
    if sh(cmd, OUT / "logs" / f"{variant}_violators.out", stagger=True) != 0:
        return None
    text = (FLOW / "logs" / "sky130hd" / p.nick / variant / "violators.log").read_text(errors="ignore")
    return re.findall(r"^(\S+) \(\S+\).*\(VIOLATED\)", text, re.M)


def check_timing(study, runs):
    """From the analysis JSON(s): (failing loop groups, failing host groups,
    hold problems, block problems, top setup WNS)."""
    d = runs[0]
    loop, host, hold = {}, {}, {}
    for r in d["timing"]:
        s = float(r["slack"])
        if s >= 0:
            continue
        if r["check"] == "min":
            hold[r["group"]] = s
        elif r["group"] in HOST_GROUPS[study]:
            host[r["group"]] = s
        else:                               # loop groups, and anything unknown
            loop[r["group"]] = s
    blocks = {}
    for name, m in d["metrics"].items():
        for chk in ("setup", "hold"):
            ws = m.get(f"timing__{chk}__ws")
            if ws is not None and ws < 0:
                if name == "top":
                    if chk == "hold":
                        hold["top"] = ws
                else:
                    blocks[f"{name} {chk}"] = ws
    return loop, host, hold, blocks, d["metrics"].get("top", {}).get("timing__setup__ws")


def antenna_diodes(p, block, variant):
    d = FLOW / "results" / "sky130hd" / f"{p.nick}_{block}" / variant / "6_final.def"
    if not d.exists():
        return 0
    return len(re.findall(r"^\s*-\s+\S+\s+sky130_fd_sc_hd__diode_", d.read_text(errors="ignore"), re.M))


def qa(p, variant, stations):
    """(status, class, details) of a built and analyzed layout."""
    runs = [jload(f) for f in analysis_jsons(p, variant)]
    if p.repro:
        key = "energy_per_scan_nJ" if p.study == "minmax" else "energy_per_fft_nJ"
        old = jload(existing_jsons(p.study, p.repro)[0])[key]
        diff = {k: runs[0][key][k] / old[k] - 1 for k in REPRO_TOL}
        text = ", ".join(f"{k} {runs[0][key][k]:.3f} vs {old[k]:.3f} ({100 * diff[k]:+.2f}%)" for k in diff)
        log(f"{p.id}: reproduction of {p.repro}: {text}")
        if any(abs(diff[k]) > REPRO_TOL[k] for k in diff):
            return "HALT", "REPRO", f"does not reproduce {p.repro}, old and new points can't be mixed: {text}"
    mism = max(r["crosscheck"]["worst_activity_mismatch"] for r in runs)
    if mism > 1e-12:
        return "HALT", "XCHECK", f"net activity differs from RTL activity ({mism:.2e})"
    npd = FLOW / "results" / "sky130hd" / p.nick / variant / "net_power_data.csv"
    with open(npd) as fh:
        lost = [r["net"] for r in csv.DictReader(fh) if r["kind"] == "net" and not r["identity"]]
    if lost:
        return "REVIEW", "UNTRACED_NETS", f"{len(lost)} top-level nets without an RTL identity, e.g. {lost[:3]}"
    for r in runs:
        for name, b in r["blocks"].items():
            a, u = b.get("annotated"), b.get("unannotated")
            # Antenna diodes (router-inserted, physical only) are not in the
            # simulated netlist, so their pins are never annotated. They have no
            # output and no internal power; their pin cap counts on the net.
            # Checked 2026-12-04: unannotated == diode count in every block.
            d = antenna_diodes(p, name, variant)
            if a is None or u is None or u - d > 0.02 * (a + u):
                return "REVIEW", "ANNOTATION", f"block {name}: annotated {a}, unannotated {u} ({d} antenna diodes)"
    loop, host, hold, blocks, wns = check_timing(p.study, runs)
    if hold:
        return "REVIEW", "TIMING_HOLD", f"hold violations (no clock period fixes these): {hold}"
    accepted = {k: v for k, v in blocks.items() if k in ACCEPTED_BLOCK_MISS}
    blocks = {k: v for k, v in blocks.items() if k not in ACCEPTED_BLOCK_MISS}
    if blocks:
        return "REVIEW", "TIMING_BLOCK", f"a hardened block misses timing: {blocks}"
    status, cls, detail = qa_top(p, variant, stations, loop, host, wns)
    if accepted:
        note = "accepted block miss " + ", ".join(f"{k} {v:.3f}" for k, v in accepted.items())
        detail = f"{detail}; {note}" if detail else note
    return status, cls, detail


def qa_top(p, variant, stations, loop, host, wns):
    if loop:
        return "NEEDS_STATIONS", "TIMING_LOOP", f"setup fails on {loop}; host paths {host or 'ok'}"
    if wns is not None and wns < 0:
        ends = violating_endpoints(p, variant, stations)
        if ends is None:
            return "REVIEW", "VIOLATORS", "could not list the violating endpoints"
        other = [e for e in ends if not e.startswith("host_")]
        if other and not host:
            return "REVIEW", "TIMING_OTHER", f"setup WNS {wns:.3f} on {len(other)} non-host endpoints, e.g. {other[:4]}"
        return "OK_HOSTWARN", "", f"setup WNS {wns:.3f} on host paths only ({len(ends)} endpoints; groups {host or '-'})"
    if host:
        return "OK_HOSTWARN", "", f"host paths: {host}"
    return "OK", "", ""


def record_reused(points):
    """Existing layouts that are taken as results: ledger records, with their
    timing status from the committed JSON (no rebuild)."""
    for p in points:
        if not p.reuse:
            continue
        files = [f for f in analysis_jsons(p, p.reuse) if f.exists()]
        if not files:
            update_ledger("points", p.id, status="REVIEW", variant=p.reuse, detail="existing result JSON missing",
                          gap=p.gap, stations=p.stations, reused=True)
            continue
        loop, host, hold, blocks, wns = check_timing(p.study, [jload(files[0])])
        if hold or blocks:
            status, detail = "REVIEW", f"existing layout: hold {hold}, blocks {blocks}"
        elif loop:
            status, detail = "NEEDS_STATIONS", f"existing layout: setup fails on {loop}"
        elif host or (wns is not None and wns < 0):
            status, detail = "OK_HOSTWARN", f"existing layout: setup WNS {wns}, loop groups met"
        else:
            status, detail = "OK", "existing layout"
        update_ledger("points", p.id, status=status, variant=p.reuse, detail=detail, tier=p.tier,
                      study=p.study, ver=p.ver, sep=p.sep, gap=p.gap, stations=p.stations, reused=True)


def analyze(p, variant):
    out = run_dir(p)
    out.mkdir(parents=True, exist_ok=True)
    env = environment()
    env["NMC_OUT"] = str(out)
    script = f"nmc-study/sky130hd/{p.study}_common/analyze_variant.sh"
    outfile = OUT / "logs" / f"{variant}_analyze.out"
    for attempt in range(2):
        rc = sh(["bash", script, p.ver, variant], outfile, env=env)
        text = outfile.read_text(errors="ignore")
        if rc == 0:
            if p.study == "minmax":      # the loop VCDs are large and regenerable
                for f in (STUDY / "src" / "minmax" / "tb" / "build" / "gls" / variant).glob("*_loop.vcd"):
                    f.unlink()
            return None
        if "gate-level simulation FAILED" in text or "independent FFT check FAILED" in text:
            return "HALT", "FUNCTIONAL", "the routed netlist computes a wrong result; see " + str(outfile)
        time.sleep(60)
    return "REVIEW", "ANALYSIS", "analysis script failed twice; see " + str(outfile)


def prune(p, variant):
    """Drop a passed layout's intermediate databases (about 3/4 of its size).
    Everything the analysis reads (6_final.*) stays."""
    res = FLOW / "results" / "sky130hd" / p.nick / variant
    for pat in ("[1-5]_*.odb", "6_1_fill.odb", "6_1_merged.gds"):
        for f in res.glob(pat):
            f.unlink()


# ---- one point ------------------------------------------------------------
def finish(p, status, cls="", detail="", **more):
    update_ledger("points", p.id, status=status, **{"class": cls, "detail": detail}, **more)
    log(f"{p.id}: {status} {cls} {detail}")
    if status == "HALT":
        halt.set()
    elif status in ("BLOCKED", "NEEDS_GAP", "REVIEW"):
        fail_classes[cls] += 1
        if fail_classes[cls] >= 2:
            log(f"circuit breaker: {cls} seen twice, no new points will start")
            stop_new.set()


def probe_gaps(p, gap, stations, cores):
    """After DPL-0033: which larger gap legalizes? Build only, never part of the series."""
    if (p.study, p.ver) not in GAP_BLOCK or (p.ver == "a" and stations == 0):
        return finish(p, "BLOCKED", "DPL_ILLEGAL", "no block in the gap at this setting; needs a look")
    results = {}
    for inc in failsafe.GAP_PROBES:
        g = gap + inc
        if g + GAP_BLOCK[(p.study, p.ver)][1] + 10 > p.sep or halt.is_set():
            continue
        v = p.variant(g, stations, len(entry("points", p.id)["attempts"]), probe=True)
        seed_blocks(p, v, stations)
        rc, text, mins = orfs(p, v, g, stations, "all", [], cores)
        results[g] = "builds" if rc == 0 else failsafe.classify(rc, text)[0]
        add_attempt("points", p.id, {"variant": v, "gap": g, "probe": True, "outcome": results[g],
                                     "minutes": round(mins, 1)})
        if rc == 0:
            break
    finish(p, "NEEDS_GAP", "DPL_ILLEGAL",
           f"gap {gap} um does not legalize; probes {results}. A gap change applies to the whole series: ask")


def do_point(p, cores, do_prune):
    if halt.is_set() or stop_new.is_set() or STOPFILE.exists():
        return
    low = min(free_gb().values())
    if low < MIN_FREE_GB:
        log(f"HALT: only {low:.0f} GB free")
        halt.set()
        return
    stations = p.stations
    gap = p.gap
    extra = []
    history = []
    while not (halt.is_set() or STOPFILE.exists()):
        attempt = next_attempt(entry("points", p.id)["attempts"],
                               lambda n: p.variant(gap, stations, n), p.nick)
        variant = p.variant(gap, stations, attempt)
        update_ledger("points", p.id, status="RUNNING", variant=variant, tier=p.tier, study=p.study,
                      ver=p.ver, sep=p.sep, gap=gap, stations=stations)
        seed_blocks(p, variant, stations)
        log(f"{p.id}: building {variant} {' '.join(extra)}")
        rc, text, mins = orfs(p, variant, gap, stations, "all", extra, cores)
        built = rc == 0 and (FLOW / "logs" / "sky130hd" / p.nick / variant / "6_report.json").exists()
        rec = {"variant": variant, "gap": gap, "stations": stations, "extra": extra, "minutes": round(mins, 1)}
        if not built:
            cls, meaning, line, stage = failsafe.classify(rc, text)
            add_attempt("points", p.id, dict(rec, **{"class": cls, "stage": stage, "evidence": line}))
            log(f"{p.id}: build failed at {stage or '?'}: {cls} ({meaning}) {line}")
            if cls in failsafe.HALT_ALL:
                return finish(p, "HALT", cls, meaning)
            action, arg = failsafe.next_action(cls, history)
            history.append(cls)
            if action == "retry":
                extra = arg.get("make", extra)
                cores = arg.get("cores", cores)
                time.sleep(30)
                continue
            if action == "probe_gap":
                return probe_gaps(p, gap, stations, cores)
            return finish(p, "BLOCKED", cls, arg)
        add_attempt("points", p.id, rec)
        drc = route_drc(p, variant)
        if drc:
            return finish(p, "REVIEW", "DRC", f"detailed route left violations: {drc}")
        with analyze_lock:
            log(f"{p.id}: analyzing {variant}")
            bad = analyze(p, variant)
            if bad:
                return finish(p, *bad)
            status, cls, detail = qa(p, variant, stations)
        # minmax A: add the capture register if the read hop is what fails
        if status == "NEEDS_STATIONS" and (p.study, p.ver) == ("minmax", "a") and stations == 0 \
                and "'read_data'" in detail:
            log(f"{p.id}: read hop fails without the capture register, retrying with stations=1")
            stations = 1
            history = []
            continue
        finish(p, status, cls, detail, extra=extra)
        if do_prune and status in DONE:
            prune(p, variant)
        return


# ---- commands -------------------------------------------------------------
def pending(points, retry_failed):
    out = []
    for p in points:
        s = entry("points", p.id).get("status")
        if p.reuse or s in DONE:
            continue
        if s in ("BLOCKED", "NEEDS_GAP", "REVIEW", "HALT") and not retry_failed:
            continue
        out.append(p)
    return out


def estimate(points, jobs, do_prune):
    """Rough: hours and GB, scaled from the existing 2000 um layouts."""
    mins = 0.0
    for p in points:
        build, analysis = (13, 7) if p.study == "fft" else ((20, 12) if p.ver.startswith("i") else (13, 6))
        mins += build * p.scale() ** 1.3 / max(1, min(jobs, 2)) + analysis * (0.5 if jobs > 1 else 1) * 1.5
    gb = sum((0.6 if do_prune else 2.0) * p.scale() + (0.5 if p.ver.startswith("i") else 0) for p in points)
    return mins / 60, gb


def same_default_source(path):
    """True if a changed .sv file preprocesses (no defines) to the same code as
    on main, i.e. the change is all inside `ifdef or comments."""
    def code(text):
        with tempfile.NamedTemporaryFile("w", suffix=".sv") as fh:
            fh.write(text)
            fh.flush()
            r = subprocess.run(["verilator", "-E", "-P", fh.name], capture_output=True, text=True)
        if r.returncode:
            return None
        return " ".join(re.sub(r"//[^\n]*|/\*.*?\*/", " ", r.stdout, flags=re.S).split())
    old = subprocess.run(["git", "-C", str(STUDY), "show", f"main:{path}"], capture_output=True, text=True)
    if old.returncode or not (STUDY / path).exists():
        return False
    a = code(old.stdout)
    return a is not None and a == code((STUDY / path).read_text())


def preflight(points, jobs, do_prune):
    errs, warns = [], []
    if shutil.which("docker") is None or subprocess.run(["docker", "info"], capture_output=True).returncode:
        errs.append("Docker is not reachable (is Docker Desktop running?)")
    else:
        r = subprocess.run(["docker", "image", "ls", "-q", "openroad/orfs:latest"], capture_output=True, text=True)
        if not r.stdout.strip().startswith(IMAGE_ID):
            errs.append(f"openroad/orfs:latest is {r.stdout.strip() or 'missing'}, the study uses {IMAGE_ID}")
    for tool in ("iverilog", "vvp", "make"):
        if not shutil.which(tool):
            errs.append(f"{tool} not found")
    if any(p.study == "fft" for p in points):
        if subprocess.run([sys.executable, "-c", "import numpy"], env=environment(), capture_output=True).returncode:
            errs.append("numpy not importable (check_fft.py): pip3 install --target ~/nmc-pylib numpy")
        # ibex versions are checked against the stub version's Icarus log
        # (fft_common/analyze_variant.sh)
        ref = {"i0": "f0", "i2": "f2", "i3": "f3"}
        for v in sorted({ref.get(p.ver, p.ver) for p in points if p.study == "fft"}):
            if not (STUDY / "results" / "fft" / "io" / f"rtl_{v}.log").exists():
                errs.append(f"results/fft/io/rtl_{v}.log missing (make io-log in src/fft/tb)")
    for m in sorted({f for p in points for f in missing_blocks(p, p.stations)}):
        errs.append(f"block source missing: {m}")
    for p in points:
        if (p.study, p.ver) not in GAP_BLOCK or (p.ver == "a" and p.stations == 0):
            continue
        name, h = GAP_BLOCK[(p.study, p.ver)]
        if p.gap + h + 10 > p.sep:
            errs.append(f"{p.id}: {name} ({h:.0f} um) at gap {p.gap} does not fit under the CPU block at {p.sep} um")
    _, gb = estimate(points, jobs, do_prune)
    peak = gb + sum(sorted((2.0 * p.scale() for p in points), reverse=True)[:jobs])
    for disk, free in free_gb().items():
        if free < peak + MIN_FREE_GB:
            (errs if free < MIN_FREE_GB + 10 else warns).append(
                f"disk {disk}: {free:.0f} GB free, these points need about {peak:.0f} GB plus a {MIN_FREE_GB} GB reserve")
    avail = int(re.search(r"MemAvailable:\s+(\d+)", Path("/proc/meminfo").read_text()).group(1)) / 1e6
    need = jobs * max((2.0 * max(1.0, p.scale()) for p in points), default=0)
    if avail < need:
        warns.append(f"memory: {avail:.1f} GB available, rough need {need:.1f} GB with {jobs} jobs")
    changed = subprocess.run(["git", "-C", str(STUDY), "diff", "--name-only", "--diff-filter=a", "main", "--", "src",
                              ":(exclude)src/*/tb/*", ":(glob)sky130hd/*/config.mk",
                              ":(glob)sky130hd/*/*/config.mk", ":(glob)sky130hd/**/macros.tcl",
                              ":(glob)sky130hd/*_common/*.mk", ":(glob)sky130hd/*_common/*.sdc",
                              ":(glob)sky130hd/*_common/*pdn.tcl"], capture_output=True, text=True).stdout.split()
    changed = [f for f in changed if not (f.endswith(".sv") and same_default_source(f))]
    if changed:
        errs.append(f"layout inputs differ from main, new points couldn't join the existing ones: {changed}")
    branch = subprocess.run(["git", "-C", str(STUDY), "branch", "--show-current"],
                            capture_output=True, text=True).stdout.strip()
    if branch != "data_scans":
        warns.append(f"study repo is on branch '{branch}', not data_scans")
    for w in warns:
        print("WARN ", w)
    for e in errs:
        print("ERROR", e)
    print(f"preflight: {len(errs)} errors, {len(warns)} warnings")
    return not errs


def show(points):
    led = read_ledger()["points"]
    print(f"{'point':26s} {'tier':4s} {'die um':>12s} {'status':15s} variant / detail")
    for p in points:
        e = led.get(p.id, {})
        print(f"{p.id:26s} {p.tier:<4d} {'1200x%.0f' % p.die_height():>12s} {e.get('status', '-'):15s} "
              f"{e.get('variant', p.variant(p.gap, p.stations))} {e.get('detail', '')[:90]}")
    print(f"{len(points)} points")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cmd", choices=["list", "preflight", "run", "status"])
    ap.add_argument("--tier", type=int, nargs="+")
    ap.add_argument("--only", nargs="+", help="point ids (see list)")
    ap.add_argument("--jobs", type=int, default=2)
    ap.add_argument("--cores", type=int, default=4)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--no-prune", action="store_true", help="keep every intermediate database")
    ap.add_argument("--retry-failed", action="store_true", help="new attempt for BLOCKED / REVIEW / NEEDS_GAP points")
    ap.add_argument("--skip-gate", action="store_true", help="run later tiers although the pilot hasn't passed")
    ap.add_argument("--allow-unstationed", action="store_true",
                    help="tiers 3-4 without pipeline stations: energy only, timing will fail")
    args = ap.parse_args()
    points = load_points(set(args.tier) if args.tier else None)
    if args.only:
        points = [p for p in points if p.id in args.only]

    if args.cmd == "list":
        return show(points)
    if args.cmd == "status":
        show(points)
        c = Counter(entry("points", p.id).get("status", "-") for p in points)
        print(dict(c))
        return 0
    do_prune = not args.no_prune
    if args.cmd == "preflight":
        return 0 if preflight(pending(points, True), args.jobs, do_prune) else 1

    if not args.tier:
        ap.error("run needs --tier (tiers are reviewed one at a time)")
    if not args.dry_run:
        record_reused(points)
    todo = pending(points, args.retry_failed)
    jobs = args.jobs
    if any(p.tier in (3, 4) for p in todo):
        jobs = 1                                     # large dies: one at a time
    hours, gb = estimate(todo, jobs, do_prune)
    print(f"{len(todo)} points to run (of {len(points)}), {jobs} at a time, {args.cores} cores each; "
          f"rough estimate {hours:.0f} h, {gb:.0f} GB")
    if args.dry_run:
        for p in todo:
            print(f"  {p.id:26s} -> {p.variant(p.gap, p.stations):28s} die 1200 x {p.die_height():.0f} um, "
                  f"limit {TIMEOUT[p.tier]}")
        preflight(todo, jobs, do_prune)
        return 0
    if any(p.tier in (3, 4) for p in todo) and not args.allow_unstationed:
        sys.exit("tiers 3-4 need pipeline stations (not written yet, see SCAN_PLAN.md); "
                 "--allow-unstationed runs them anyway for an energy-only look")
    pilot_in_run = [p for p in todo if p.tier == 0]
    def gate():
        return [p.id for p in load_points({0}) if entry("points", p.id).get("status") not in PASSED]
    if any(p.tier >= 1 for p in todo) and not args.skip_gate:
        pending_ids = {p.id for p in pilot_in_run}
        bad = [i for i in gate() if i not in pending_ids]
        if bad:
            sys.exit(f"pilot gate: tier 0 has not passed ({', '.join(bad)}); run tier 0 too, or --skip-gate")
    if STOPFILE.exists():
        sys.exit(f"{STOPFILE} exists; remove it to run")
    if read_ledger()["tag"] != TAG or read_ledger()["series_gap"] != SERIES_GAP:
        sys.exit("ledger.json belongs to another series (TAG / SERIES_GAP changed): move it aside first")
    if not preflight(todo, jobs, do_prune):
        return 1

    OUT.mkdir(parents=True, exist_ok=True)

    def run_batch(batch):
        with ThreadPoolExecutor(max_workers=jobs) as ex:
            futures = [ex.submit(do_point, p, args.cores, do_prune) for p in batch]
            for f, p in zip(futures, batch):
                try:
                    f.result()
                except Exception as err:             # a bug here must not look like a result
                    finish(p, "REVIEW", "SCRIPT", repr(err))

    run_batch(pilot_in_run)                          # reproductions first
    rest = [p for p in todo if p.tier > 0]
    if rest and not args.skip_gate and gate():
        log(f"pilot gate: tier 0 has not passed ({', '.join(gate())}); nothing else started")
        halt.set()
    elif rest:
        run_batch(rest)
    subprocess.run([sys.executable, str(HERE / "summarize.py")], env=environment())
    c = Counter(entry("points", p.id).get("status", "-") for p in points)
    log(f"done: {dict(c)}" + ("  (HALTED)" if halt.is_set() else "") + ("  (breaker)" if stop_new.is_set() else ""))
    return 1 if halt.is_set() else 0


if __name__ == "__main__":
    sys.exit(main())
